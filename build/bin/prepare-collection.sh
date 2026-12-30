#!/bin/bash
# =============================================================================
# prepare-collection.sh
#
# PURPOSE:
#   Prepares the ibm.mas_devops collection source tree for building: injects
#   the version into galaxy.yml and substitutes the MAS catalog placeholders
#   in the playbooks, docs and the ibm_catalogs role. Extracted from
#   build-collection.sh so that the ibm.mas cli image build can apply exactly
#   the same transformation to a fresh branch checkout of this repository --
#   the placeholders MUST be substituted, or the built collection's
#   ibm_catalogs role references a literal @@MAS_LATEST_CATALOG@@ tag.
#
# USAGE:
#   build/bin/prepare-collection.sh <repo-root> <version>
#
# REQUIRES:
#   yq (mikefarah v4) on the PATH
# =============================================================================

set -e

REPO_ROOT=$1
VERSION=$2
if [ -z "$REPO_ROOT" ] || [ -z "$VERSION" ]; then
    echo "Usage: prepare-collection.sh <repo-root> <version>"
    exit 1
fi

COLLECTION_DIR=$REPO_ROOT/ibm/mas_devops

yq -i ".version=\"${VERSION}\"" $COLLECTION_DIR/galaxy.yml

cat $COLLECTION_DIR/galaxy.yml


# Update this when we have new catalog
MAS_PREVIOUS_CATALOG='v9-261105-amd64'
MAS_LATEST_CATALOG='v9-261217-amd64'


# Update all the placeholders in the playbooks
find $COLLECTION_DIR/playbooks -type f -name '*.yml' -exec sed -i \
  -e "s/@@MAS_PREVIOUS_CATALOG@@/$MAS_PREVIOUS_CATALOG/g" \
  -e "s/@@MAS_LATEST_CATALOG@@/$MAS_LATEST_CATALOG/g" \
  {} \;

# Update all the placeholders in the docs
if [ -d "$REPO_ROOT/docs/playbooks" ]; then
  find $REPO_ROOT/docs/playbooks -type f -name '*.md' -exec sed -i \
    -e "s/@@MAS_PREVIOUS_CATALOG@@/$MAS_PREVIOUS_CATALOG/g" \
    -e "s/@@MAS_LATEST_CATALOG@@/$MAS_LATEST_CATALOG/g" \
    {} \;
fi

# Update defaults in ibm_catalog role
find $COLLECTION_DIR/roles/ibm_catalogs/defaults -type f -name 'main.yml' -exec sed -i \
  -e "s/@@MAS_LATEST_CATALOG@@/$MAS_LATEST_CATALOG/g" \
  {} \;
# update ibm_catalog role README
find $COLLECTION_DIR/roles/ibm_catalogs -type f -name 'README.md' -exec sed -i \
  -e "s/@@MAS_LATEST_CATALOG@@/$MAS_LATEST_CATALOG/g" \
  {} \;
