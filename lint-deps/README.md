# Vendored lint dependencies

The `galaxy.yml` dependencies of `ibm.mas_devops` are vendored here as galaxy-format tarballs and installed by the `lint-collection-deps` Makefile target with `--no-deps`. This keeps `make lint` fully self-contained: it never contacts galaxy.ansible.com, and it lints against pinned versions instead of open-ended ranges (`community.general: ">=10.3.0"` etc.) that a new upstream release could satisfy differently — and break lint — overnight.

The vendored versions must satisfy the ranges declared in `ibm/mas_devops/galaxy.yml`:

| Collection | Vendored | galaxy.yml range |
|---|---|---|
| amazon.aws | 12.2.0 | >=11.1.0 |
| ansible.utils | 6.0.2 | >=5.1.2 |
| community.general | 12.6.0 | >=10.3.0 |
| ibm.cloudcollection | 1.51.0 | >=1.37.1,<=1.51.0 |
| kubernetes.core | 7.0.0 | >=6.6.0 |

These collections are needed at lint time because ansible-lint's syntax-check and args rules must resolve every module FQCN used by the collection's roles and playbooks (see the `lint-collection-deps` target in the Makefile). Only lint consumes them; normal installs of `ibm.mas_devops` still resolve dependencies from galaxy as usual.

## Where the versions in the ibm.mas cli images come from

The `quay.io/ibmmas/cli` images assemble their Ansible collections from two sources, and understanding that explains why an image can contain both newer and older versions than this directory:

1. **The `ansible` pip package.** The cli-base image installs the Ansible community distribution via pip (pinned in cli-base's `install/requirements.txt`). That package bundles fixed versions of ~100 collections, chosen when that ansible release was cut — for `ansible==13.0.0` that is kubernetes.core 6.2.0, community.general 12.0.1 and ansible.utils 6.0.0. These versions are frozen at the ansible release date and never move unless the pin in cli-base is deliberately bumped, so they lag individual collection releases by however long it takes for both the ansible community release cycle and the cli-base pin to catch up.

2. **Galaxy resolution of `ibm.mas_devops`.** On top of the bundle, the cli image installs `ibm.mas_devops` (from artifactory or galaxy). Dependency resolution only upgrades a bundled collection when the bundle version fails mas_devops's `galaxy.yml` ranges — anything already in range is left exactly as the pip package shipped it. This is why collections fall into two classes inside the images, visible as `.info` files next to the collection directories (galaxy installs write them, the pip bundle does not): `amazon.aws` and `ibm.cloudcollection` are galaxy-resolved, while `kubernetes.core`, `community.general` and `ansible.utils` sit at their ansible-bundle versions in images that bundle an older mas_devops.

The practical consequence: a cli image is *not* a uniformly-fresh collection set. `cli:latest` (built 2026-12-18) carries mas_devops 38.1.0, whose `kubernetes.core >=6.6.0` minimum forced galaxy to upgrade it to 7.0.0 (and amazon.aws to 12.2.0), but its community.general (12.0.1) and ansible.utils (6.0.0) are still the ansible 13.0.0 bundle versions — older than what is vendored here. Meanwhile `cli:23.21.0` (built 2026-11-06) bundles mas_devops 37.26.0, whose older minimums left kubernetes.core at the bundle's 6.2.0, which is out of range for this collection. Treat the image as a trusted pre-compromise source of specific versions, and pick from it deliberately via the script's dry-run report, not as a blanket "newer set".

## Provenance

- amazon.aws 12.2.0 and kubernetes.core 7.0.0 were extracted from `quay.io/ibmmas/cli:latest` (image built 2026-12-18), where galaxy had resolved them as dependencies of ibm.mas_devops at image build time. These are the same versions CI was resolving from galaxy before it went dark, so lint checks against the same dependency set CI last used.
- ansible.utils 6.0.2, community.general 12.6.0 and ibm.cloudcollection 1.51.0 were repacked from a trusted local workstation install (pre-dating the December 2026 galaxy compromise).

## Refreshing

Preferred: `./scripts/update-lint-deps-from-image.sh` extracts the dependencies from a trusted container image (default `quay.io/ibmmas/cli:23.21.0`, override with `--image`). Run it without `--apply` for a report of vendored vs image versions; with `--apply` it repacks in-range collections into tarballs here (refusing out-of-range versions unless `--force`). Image versions are not necessarily newer than what is vendored here — see "Where the versions in the ibm.mas cli images come from" above — so always review the dry-run report first.

`make lint-deps-update` refreshes from galaxy.ansible.com instead; only use it once galaxy is trusted again.
