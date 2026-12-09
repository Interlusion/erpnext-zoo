SHELL := /bin/bash

IMAGE ?= ghcr.io/interlusion/erpnext-zoo
TAG := $(shell scripts/bench-hash.sh --tag)

.PHONY: check lint tag updates pin-bases build smoke-test help

## check: what CI's check job runs, except the registry lookup (pins, linters, links)
check: lint
	scripts/check-pins.sh

## lint: actionlint, shellcheck, a Python 3.14 syntax check and the Markdown links (in containers)
lint:
	docker run --rm -v "$(CURDIR)":/repo:ro -w /repo rhysd/actionlint:1.7.12 -color
	docker run --rm -v "$(CURDIR)":/w:ro -w /w koalaman/shellcheck:v0.12.0 scripts/*.sh resources/*.sh
	docker run --rm -v "$(CURDIR)":/w:ro -w /w python:3.14.11-slim scripts/compile-py.sh
	scripts/check-links.sh

## tag: print the image tag of the current inputs
tag:
	@echo $(TAG)

## updates: list newer upstream releases for every pin
updates:
	scripts/check-updates.sh

## pin-bases: write the Docker Hub digests of BASE_TAG/BUILD_TAG into build.env
pin-bases:
	scripts/pin-bases.sh

## build: build the image locally. Needs an amd64 host (or amd64 emulation) and ~15 GB free disk; CI is the normal path
build: check
	@[ "$$(uname -m)" = x86_64 ] || docker buildx inspect --bootstrap 2>/dev/null | grep -q 'linux/amd64' || \
	  { echo "This host can't build linux/amd64 images (no emulation). Use CI."; exit 1; }
	scripts/build.sh $(IMAGE)

## smoke-test: test a locally built image
smoke-test:
	scripts/smoke-test.sh $(IMAGE):$(TAG)

## help: list the targets
help:
	@sed -n 's/^## //p' $(MAKEFILE_LIST)
