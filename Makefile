#!/bin/bash

.PHONY: build install clean all

.DEFAULT_GOAL := all

all: build install
build:
	ansible-galaxy collection build --output-path . ibm/mas_devops --force
install:
	ansible-galaxy collection install ibm-mas_devops-100.0.0.tar.gz --force
clean:
	rm -f ibm-mas_devops-100.0.0.tar.gz
	rm -f ibm/mas_devops/ibm-mas_devops-100.0.0.tar.gz
	rm -f ibm/mas_devops/ibm-mas_devops.tar.gz
	rm -rf target
	rm -rf context


# Linting
# -----------------------------------------------------------------------------
# One-command linting of the collection: YAML (yamllint), Python (ruff) and
# Ansible content (ansible-lint). 'dev-deps' installs the toolchain and
# 'lint-collection-deps' installs the collection plus its dependencies into a
# scratch path so that ansible-lint can resolve module references.
#
# Linting is deliberately NOT part of the default 'all' target so that
# packaging is never blocked by it; it is enforced in CI instead
# (.github/workflows/lint.yml).

# Linting is fully contained within the repo: all ansible state (collection
# install, galaxy cache, ansible-lint cache) lives under tmp/lint, which is
# gitignored (see '/tmp' in .gitignore). ANSIBLE_HOME is redirected so that
# ~/.ansible is neither read nor written -- in particular a stale
# ibm.mas_devops install there must not leak into module resolution, and
# ansible-lint must not auto-install anything into the default path.
LINT_HOME ?= tmp/lint
LINT_COLLECTIONS_PATH ?= $(LINT_HOME)/collections
LINT_DEPS ?= lint-deps

.PHONY: dev-deps lint lint-python lint-yaml lint-ansible lint-collection-deps lint-deps-update

dev-deps:
	pip install -r requirements-lint.txt

lint: lint-yaml lint-python lint-ansible

lint-yaml:
	yamllint -c yamllint.yaml ibm/mas_devops

lint-python:
	ruff check ibm/mas_devops

lint-collection-deps:
	mkdir -p $(LINT_HOME)/home $(LINT_COLLECTIONS_PATH)
	# ansible-lint lints the source tree directly; this build + install only
	# exists so that module FQCNs (this collection's own modules and its
	# galaxy.yml dependencies) can be resolved during args/syntax-check
	# validation. It is rebuilt from source on every run, so the installed
	# copy can never go stale.
	ansible-galaxy collection build --output-path $(LINT_HOME) ibm/mas_devops --force
	# The galaxy.yml dependencies are vendored as tarballs under lint-deps/
	# (see lint-deps/README.md) and installed with --no-deps, so that lint
	# never contacts galaxy.ansible.com: the site has availability issues,
	# and its open-ended version ranges could otherwise break lint overnight
	# when a new dependency release lands. Vendored versions must satisfy
	# the ranges in ibm/mas_devops/galaxy.yml; refresh them deliberately
	# with 'make lint-deps-update'.
	# ibm.cloudcollection (<1.52) declares requires_ansible <2.11 while this
	# collection itself requires ansible >= 2.20, so the version-mismatch check
	# is metadata-only noise here and is deliberately ignored for the lint install
	ANSIBLE_HOME=$(CURDIR)/$(LINT_HOME)/home \
	ANSIBLE_COLLECTIONS_PATH=$(CURDIR)/$(LINT_COLLECTIONS_PATH) ANSIBLE_COLLECTIONS_ON_ANSIBLE_VERSION_MISMATCH=ignore \
		ansible-galaxy collection install $(LINT_HOME)/ibm-mas_devops-*.tar.gz $(LINT_DEPS)/*.tar.gz -p $(LINT_COLLECTIONS_PATH) --force --no-deps

# Refresh the vendored dependency tarballs under lint-deps/ from
# galaxy.ansible.com (galaxy must be up for this). The version ranges are
# read directly from ibm/mas_devops/galaxy.yml and resolved to the newest
# satisfying versions, so the ranges are never duplicated here. Review the
# version changes in the resulting tarball filenames before committing:
# lint runs against exactly what is vendored, not the ranges.
# To refresh from a trusted container image instead (no galaxy access
# needed), see scripts/update-lint-deps-from-image.sh.
lint-deps-update:
	mkdir -p $(LINT_HOME)
	python3 -c "import yaml; d = yaml.safe_load(open('ibm/mas_devops/galaxy.yml'))['dependencies']; print(yaml.dump({'collections': [{'name': k, 'version': v} for k, v in d.items()]}))" > $(LINT_HOME)/lint-deps-requirements.yml
	rm -f $(LINT_DEPS)/*.tar.gz $(LINT_DEPS)/MANIFEST.json
	ansible-galaxy collection download -r $(LINT_HOME)/lint-deps-requirements.yml -p $(LINT_DEPS)
	rm -f $(LINT_DEPS)/MANIFEST.json

lint-ansible: lint-collection-deps
	ANSIBLE_HOME=$(CURDIR)/$(LINT_HOME)/home XDG_CACHE_HOME=$(CURDIR)/$(LINT_HOME)/cache \
	ANSIBLE_COLLECTIONS_PATH=$(CURDIR)/$(LINT_COLLECTIONS_PATH) \
		ansible-lint -c .config/ansible-lint.yml ibm/mas_devops/roles ibm/mas_devops/playbooks


# Python Package Documentation
# -----------------------------------------------------------------------------
.venv-docs:
	uv venv .venv-docs
	uv pip install --python .venv-docs/bin/python -q mkdocs properdocs mkdocs-carbon mkdocs-glightbox mkdocs-redirects mkdocs-gen-files

.PHONY: mkdocs-serve
mkdocs-serve: .venv-docs
	.venv-docs/bin/mkdocs serve --livereload --dev-addr localhost:9011
