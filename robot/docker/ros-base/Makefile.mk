# RaspRover root Makefile: shared ROS 2 Jazzy base images
# Run from the repository root on the development PC (WSL Red Hat).

SHELL := /bin/sh
.DEFAULT_GOAL := help

DOCKER ?= docker
BUILDX ?= $(DOCKER) buildx
ROS_BASE_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
ROS_BASE_DOCKERFILE ?= $(ROS_BASE_MK_DIR)Dockerfile
ROS_BASE_BUILD_CONTEXT ?= ../..
ROS_BASE_NAME ?= rasprover_ros_base
ROS_BASE_AMD64_TAG ?= dev-amd64
ROS_BASE_ARM64_TAG ?= jazzy-arm64
BUILD_PROGRESS ?= auto

AMD64_IMAGE := $(ROS_BASE_NAME):$(ROS_BASE_AMD64_TAG)
ARM64_IMAGE := $(ROS_BASE_NAME):$(ROS_BASE_ARM64_TAG)

.PHONY: base-help check-docker check-dockerfile build-ros-base-amd64 build-ros-base-arm64 build-ros-base-all inspect-ros-base-amd64 inspect-ros-base-arm64 inspect-ros-base-all test-ros-base-amd64

base-help:
	@printf '%s\n' \
	  'RaspRover ROS base targets:' \
	  '  make build-ros-base-amd64   Build Intel/WSL development image (linux/amd64)' \
	  '  make build-ros-base-arm64   Build Raspberry Pi image (linux/arm64)' \
	  '  make build-ros-base-all     Build both architectures sequentially' \
	  '  make inspect-ros-base-all  Print OS/architecture for both local images' \
	  '  make test-ros-base-amd64   Smoke-test ROS and Cyclone DDS on WSL' \
	  '' \
	  'Optional overrides: DOCKER, ROS_BASE_DOCKERFILE, BUILD_CONTEXT, BUILD_PROGRESS'

check-docker:
	@command -v $(DOCKER) >/dev/null 2>&1 || { echo 'ERROR: Docker CLI not found.' >&2; exit 1; }
	@$(DOCKER) info >/dev/null 2>&1 || { echo 'ERROR: Docker daemon is unavailable.' >&2; exit 1; }
	@$(BUILDX) version >/dev/null 2>&1 || { echo 'ERROR: Docker Buildx is unavailable.' >&2; exit 1; }

check-dockerfile:
	@test -f "$(ROS_BASE_DOCKERFILE)" || { echo 'ERROR: missing $(ROS_BASE_DOCKERFILE). Run make from repository root.' >&2; exit 1; }

build-ros-base-amd64: check-docker check-dockerfile
	$(BUILDX) build --platform linux/amd64 --progress $(BUILD_PROGRESS) \
	  -f "$(ROS_BASE_DOCKERFILE)" -t "$(AMD64_IMAGE)" --load "$(ROS_BASE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory inspect-ros-base-amd64

build-ros-base-arm64: check-docker check-dockerfile
	$(BUILDX) build --platform linux/arm64 --progress $(BUILD_PROGRESS) \
	  -f "$(ROS_BASE_DOCKERFILE)" -t "$(ARM64_IMAGE)" --load "$(ROS_BASE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory inspect-ros-base-arm64

build-ros-base-all: build-ros-base-amd64 build-ros-base-arm64
	@echo 'Both ROS base images built successfully.'

inspect-ros-base-amd64:
	@actual=$$($(DOCKER) image inspect "$(AMD64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AMD64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/amd64' || { echo 'ERROR: unexpected AMD64 image architecture.' >&2; exit 1; }

inspect-ros-base-arm64:
	@actual=$$($(DOCKER) image inspect "$(ARM64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(ARM64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/arm64' || { echo 'ERROR: unexpected ARM64 image architecture.' >&2; exit 1; }

inspect-ros-base-all: inspect-ros-base-amd64 inspect-ros-base-arm64

test-ros-base-amd64: inspect-ros-base-amd64
	$(DOCKER) run --rm --platform linux/amd64 --entrypoint /bin/bash "$(AMD64_IMAGE)" \
	  -lc 'source /opt/ros/jazzy/setup.bash && test "$$RMW_IMPLEMENTATION" = rmw_cyclonedds_cpp && ros2 --help >/dev/null && echo "ROS Jazzy / Cyclone DDS smoke test passed"'



