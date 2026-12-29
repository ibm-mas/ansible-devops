#!/usr/bin/env bash
# =============================================================================
# update-lint-deps-from-image.sh
#
# PURPOSE:
#   Refreshes the vendored lint dependency tarballs under lint-deps/ by
#   extracting the installed Ansible collections from a trusted container
#   image (by default quay.io/ibmmas/cli), instead of downloading them from
#   galaxy.ansible.com. This is the preferred refresh path whenever galaxy
#   is unavailable or its contents cannot be trusted (for example following
#   a compromise of the galaxy infrastructure).
#
# WHAT IT DOES:
#   1. Reads the dependency list (collection names + version ranges) from
#      ibm/mas_devops/galaxy.yml
#   2. Locates the ansible_collections path inside the container image
#      (ANSIBLE_COLLECTIONS_PATH if set in the image, otherwise a filesystem
#      search for a directory named ansible_collections)
#   3. Reports, per dependency: the version found in the image, the version
#      currently vendored in lint-deps/, the galaxy.yml range, and whether
#      the image version is newer/older/same and in/out of range
#   4. With --apply, repacks each in-range collection found in the image
#      into a galaxy-format tarball (<ns>-<name>-<version>.tar.gz) under
#      lint-deps/, replacing the tarball it supersedes. Image versions that
#      fall outside the galaxy.yml range are refused unless --force is
#      given, because linting against an out-of-range dependency validates
#      module usage this collection does not support.
#
# USAGE:
#   # Dry-run report (default) -- no files are modified:
#   ./scripts/update-lint-deps-from-image.sh
#
#   # Refresh lint-deps/ from the default image:
#   ./scripts/update-lint-deps-from-image.sh --apply
#
#   # Use a different image, or a different container engine:
#   ./scripts/update-lint-deps-from-image.sh --apply --image quay.io/ibmmas/cli:24.0.0
#   CONTAINER_ENGINE=podman ./scripts/update-lint-deps-from-image.sh --apply
#
#   # Apply only specific collections (repeatable):
#   ./scripts/update-lint-deps-from-image.sh --apply --only amazon.aws
#
# REQUIREMENTS:
#   - docker or podman, with permission to run containers
#   - python3 with PyYAML on the host (ships with any Ansible installation)
#   - GNU tar on the host (to sanity-check the produced tarballs)
# =============================================================================

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
GALAXY_YML="$REPO_ROOT/ibm/mas_devops/galaxy.yml"
LINT_DEPS="$REPO_ROOT/lint-deps"

IMAGE="quay.io/ibmmas/cli:23.21.0"
ENGINE="${CONTAINER_ENGINE:-}"
APPLY=0
FORCE=0
ONLY=""

die() {
	echo "ERROR: $*" >&2
	exit 1
}

usage() {
	sed -n 's/^#   //p' "$0"
	exit "${1:-0}"
}

while [ $# -gt 0 ]; do
	case "$1" in
	--apply)
		APPLY=1
		;;
	--force)
		FORCE=1
		;;
	--image)
		[ $# -ge 2 ] || die "--image requires an argument"
		IMAGE=$2
		shift
		;;
	--only)
		[ $# -ge 2 ] || die "--only requires a collection name (e.g. amazon.aws)"
		ONLY="$ONLY $2"
		shift
		;;
	-h | --help)
		usage 0
		;;
	*)
		echo "ERROR: unknown argument: $1" >&2
		usage 1
		;;
	esac
	shift
done

# --- Container engine --------------------------------------------------------
if [ -z "$ENGINE" ]; then
	for candidate in docker podman; do
		if command -v "$candidate" >/dev/null 2>&1; then
			ENGINE=$candidate
			break
		fi
	done
fi
[ -n "$ENGINE" ] || die "no container engine found; install docker or podman, or set CONTAINER_ENGINE"

if ! "$ENGINE" image inspect "$IMAGE" >/dev/null 2>&1; then
	echo "Image $IMAGE not present locally, pulling..."
	"$ENGINE" pull "$IMAGE" || die "failed to pull $IMAGE"
fi

# --- Locate the collections directory inside the image -------------------------
# The resolved path always points at the directory that contains the namespace
# directories (e.g. .../ansible_collections/kubernetes/core). Images differ in
# layout: ANSIBLE_COLLECTIONS_PATH may be the parent of an ansible_collections
# dir (ansible-galaxy layout) or the collections dir itself (pip layout, as in
# the ibm.mas cli images), and the filesystem search must skip ansible-test's
# scaffolding copy of the same directory name.
COLLECTIONS_PATH=$("$ENGINE" run --rm "$IMAGE" sh -c '
	p="${ANSIBLE_COLLECTIONS_PATH:-}"
	if [ -n "$p" ] && [ -d "$p/ansible_collections" ]; then
		echo "$p/ansible_collections"
		exit 0
	fi
	if [ -n "$p" ] && [ -d "$p" ]; then
		for manifest in "$p"/*/*/MANIFEST.json; do
			if [ -f "$manifest" ]; then
				echo "$p"
				exit 0
			fi
		done
	fi
	find / -type d -name ansible_collections -not -path "*ansible_test*" 2>/dev/null | head -1
')
[ -n "$COLLECTIONS_PATH" ] || die "could not locate an ansible_collections directory inside $IMAGE"
echo "Using collections path in image: $COLLECTIONS_PATH"
echo

# --- Dependency list from galaxy.yml ------------------------------------------
# Prints one "<name>\t<version spec>" line per dependency.
read_deps() {
	python3 - "$GALAXY_YML" <<'PYEOF'
import sys
import yaml

deps = yaml.safe_load(open(sys.argv[1]))["dependencies"]
for name, spec in sorted(deps.items()):
    print(f"{name}\t{spec}")
PYEOF
}

# --- Version helpers -----------------------------------------------------------
# Compares loose dotted versions; prints "<in_range:yes|no> <cmp:-1|0|1>" where
# cmp compares the vendored version (arg 1) against the image version (arg 2).
compare_versions() {
	python3 - "$1" "$2" "$3" <<'PYEOF'
import operator
import re
import sys

OPS = {">=": operator.ge, "<=": operator.le, ">": operator.gt, "<": operator.lt,
       "==": operator.eq, "=": operator.eq, "!=": operator.ne}


def vtuple(v):
    return tuple(int(p) if p.isdigit() else 0 for p in str(v).split("."))


def in_range(spec, version):
    if not spec or spec == "*":
        return True
    for clause in str(spec).split(","):
        m = re.match(r"^(>=|<=|==|!=|>|<|=)\s*(.+)$", clause.strip())
        if not m or not OPS[m.group(1)](vtuple(version), vtuple(m.group(2))):
            return False
    return True


spec, vendored, image = sys.argv[1], sys.argv[2], sys.argv[3]
print("yes" if in_range(spec, image) else "no",
      (vtuple(vendored) > vtuple(image)) - (vtuple(vendored) < vtuple(image)))
PYEOF
}

# Version of a collection installed inside the image (empty if not installed)
image_version() {
	local ns=$1 coll=$2
	"$ENGINE" run --rm "$IMAGE" sh -c \
		"grep -m1 -o '\"version\": \"[^\"]*\"' '$COLLECTIONS_PATH/$ns/$coll/MANIFEST.json' 2>/dev/null | cut -d'\"' -f4"
}

# Version currently vendored in lint-deps/ (empty if not vendored)
vendored_version() {
	local ns=$1 coll=$2 tarball
	for tarball in "$LINT_DEPS/$ns-$coll-"*.tar.gz; do
		if [ -e "$tarball" ]; then
			basename "$tarball" .tar.gz | sed "s/^$ns-$coll-//"
			return
		fi
	done
}

# --- Report (and apply) --------------------------------------------------------
printf "%-22s %-12s %-12s %-28s %s\n" "COLLECTION" "VENDORED" "IMAGE" "GALAXY.YML RANGE" "STATUS"
printf "%-22s %-12s %-12s %-28s %s\n" "----------" "--------" "-----" "----------------" "------"

FAILURES=0
UPDATED=0
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

while IFS=$'\t' read -r name spec; do
	ns=${name%%.*}
	coll=${name#*.}

	# --only filter (space-separated fqcn list)
	if [ -n "$(echo "$ONLY" | xargs)" ]; then
		case " $ONLY " in
		*" $name "*) ;;
		*) continue ;;
		esac
	fi

	vendored=$(vendored_version "$ns" "$coll")
	image=$(image_version "$ns" "$coll")

	if [ -z "$image" ]; then
		printf "%-22s %-12s %-12s %-28s %s\n" "$name" "${vendored:--}" "absent" "$spec" "NOT IN IMAGE"
		continue
	fi

	read -r in_range cmp < <(compare_versions "$spec" "${vendored:-0.0.0}" "$image")
	case $cmp in
	-1) relation="newer in image" ;;
	0) relation="same" ;;
	1) relation="older in image" ;;
	esac
	if [ "$in_range" = no ]; then
		status="OUT OF RANGE ($relation)"
	elif [ -z "$vendored" ]; then
		status="NEW ($relation)"
	else
		status=$relation
	fi
	printf "%-22s %-12s %-12s %-28s %s\n" "$name" "${vendored:--}" "$image" "$spec" "$status"

	if [ "$APPLY" -eq 0 ]; then
		continue
	fi

	if [ "$in_range" = no ] && [ "$FORCE" -eq 0 ]; then
		echo "  -> skipped: $name $image does not satisfy '$spec' (use --force to override)" >&2
		FAILURES=1
		continue
	fi
	if [ "$in_range" = no ]; then
		echo "  -> WARNING: applying $name $image despite it being out of range '$spec'" >&2
	fi

	"$ENGINE" run --rm --user "$(id -u):$(id -g)" -v "$tmpdir:/out" "$IMAGE" \
		tar -czf "/out/$ns-$coll-$image.tar.gz" \
		--exclude='__pycache__' --exclude='*.pyc' \
		--transform 's|^\./||' \
		-C "$COLLECTIONS_PATH/$ns/$coll" . ||
		die "failed to pack $name from $IMAGE"

	# The tarball must be a valid galaxy-format artifact (ansible-galaxy
	# validates it against FILES.json at install time). List the member
	# directly rather than piping into grep -q: under pipefail the early
	# grep exit would SIGPIPE tar and fail the pipeline on success.
	tar -tzf "$tmpdir/$ns-$coll-$image.tar.gz" MANIFEST.json >/dev/null 2>&1 ||
		die "packed tarball for $name does not look like a galaxy-format collection"

	rm -f "$LINT_DEPS/$ns-$coll-"*.tar.gz
	mv "$tmpdir/$ns-$coll-$image.tar.gz" "$LINT_DEPS/"
	echo "  -> lint-deps/$ns-$coll-$image.tar.gz written"
	UPDATED=1
done < <(read_deps)

echo
if [ "$APPLY" -eq 0 ]; then
	echo "Dry run only; re-run with --apply to update lint-deps/ from $IMAGE"
else
	if [ "$UPDATED" -eq 1 ]; then
		echo "lint-deps/ updated. Commit the resulting tarballs (and review versions)."
	fi
fi
exit "$FAILURES"
