#!/bin/bash
set -e

if [ "$DEV_MODE" != "true" ]; then
  source ${GITHUB_WORKSPACE}/build/bin/.env.sh
  source ${GITHUB_WORKSPACE}/build/bin/.functions.sh
  install_yq_farah
fi

# Inject the version and substitute the MAS catalog placeholders; this is
# shared with the ibm.mas cli image build, which applies it to fresh branch
# checkouts of this repository
$GITHUB_WORKSPACE/build/bin/prepare-collection.sh $GITHUB_WORKSPACE ${VERSION}

cd $GITHUB_WORKSPACE/ibm/mas_devops
ansible-galaxy collection build

cd $GITHUB_WORKSPACE
