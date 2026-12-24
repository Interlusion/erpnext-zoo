SHELL := /bin/bash

IMAGE ?= ghcr.io/interlusion/erpnext-zoo
TAG = $(shell scripts/bench-hash.sh --tag)
# A local build is for this machine's platform. An arm64 image is for tests
# only and has a tag of its own (ADR-007).
ARCH ?= $(if $(filter aarch64 arm64,$(shell uname -m)),arm64,amd64)
LOCAL = $(IMAGE):$(TAG)$(if $(filter arm64,$(ARCH)),-arm64)

.PHONY: check lint tag updates pin-bases build smoke-test site-test help

## check: what CI's check job runs, except the registry lookup (pins, linters, links, vendored files, the scripts' tests)
check: lint
	scripts/check-pins.sh
	scripts/check-vendored.sh
	tests/scripts.sh

## lint: actionlint, zizmor, shellcheck, hadolint, ruff, a Python 3.14 syntax check, the Markdown links, the specs' IDs and gitleaks (in pinned containers, tools/Dockerfile)
lint:
	scripts/lint.sh

## tag: print the image tag of the current inputs
tag:
	@echo $(TAG)

## updates: list newer upstream releases for every pin
updates:
	scripts/check-updates.sh

## pin-bases: write the Docker Hub digests of BASE_TAG/BUILD_TAG into build.env
pin-bases:
	scripts/pin-bases.sh

## build: build the image locally for this machine, amd64 or arm64 (tag <tag>-arm64, for tests only). Needs ~15 GB free disk; CI builds what is published
build: check
	@docker buildx inspect --bootstrap default 2>/dev/null | grep -q 'linux/$(ARCH)' || \
	  { echo "This host can't build linux/$(ARCH) images (no emulation)."; exit 1; }
	ARCH=$(ARCH) scripts/build.sh $(IMAGE)

## smoke-test: test a locally built image
smoke-test:
	scripts/smoke-test.sh $(LOCAL)

## site-test: run a site on a locally built image (needs docker compose)
site-test:
	scripts/site-test.sh $(LOCAL)

## help: list the targets
help:
	@sed -n 's/^## //p' $(MAKEFILE_LIST)
