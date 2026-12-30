# RaspRover root Makefile: shared ROS 2 Jazzy base images
# Run from the repository root on the development PC (WSL Red Hat).

SHELL := /bin/sh
.DEFAULT_GOAL := help

DOCKER ?= docker
BUILDX ?= $(DOCKER) buildx
ROS_GRPC_BASE_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
ROS_GRPC_BASE_DOCKERFILE ?= $(ROS_GRPC_BASE_MK_DIR)Dockerfile
ROS_GRPC_BASE_BUILD_CONTEXT ?= ../.
ROS_GRPC_BASE_NAME ?= rasprover_ros_grpc_base
ROS_GRPC_BASE_AMD64_TAG ?= dev-amd64
ROS_GRPC_BASE_ARM64_TAG ?= jazzy-arm64
ROS_GRPC_BASE_AMD64 ?= rasprover_ros_base:dev-amd64
ROS_GRPC_BASE_ARM64 ?= rasprover_ros_base:jazzy-arm64
BUILD_PROGRESS ?= auto

AMD64_IMAGE := $(ROS_GRPC_BASE_NAME):$(ROS_GRPC_BASE_AMD64_TAG)
ARM64_IMAGE := $(ROS_GRPC_BASE_NAME):$(ROS_GRPC_BASE_ARM64_TAG)

.PHONY: base-grpc-help ros-grpc-check-docker ros-grpc-check-dockerfile build-ros-grpc-base-amd64 build-ros-grpc-base-arm64 build-ros-grpc-base-all inspect-ros-grpc-base-amd64 inspect-ros-grpc-base-arm64 inspect-ros-grpc-base-all test-ros-grpc-base-amd64

base-grpc-help:
	@printf '%s\n' \
	  'RaspRover ROS base targets:' \
	  '  make build-ros-grpc-base-amd64   Build Intel/WSL development image (linux/amd64)' \
	  '  make build-ros-grpc-base-arm64   Build Raspberry Pi image (linux/arm64)' \
	  '  make build-ros-grpc-base-all     Build both architectures sequentially' \
	  '  make inspect-ros-grpc-base-all  Print OS/architecture for both local images' \
	  '  make test-ros-grpc-base-amd64   Smoke-test ROS and Cyclone DDS on WSL' \
	  '' \
	  'Optional overrides: DOCKER, ROS_GRPC_BASE_DOCKERFILE, BUILD_CONTEXT, BUILD_PROGRESS'

ros-grpc-check-docker:
	@command -v $(DOCKER) >/dev/null 2>&1 || { echo 'ERROR: Docker CLI not found.' >&2; exit 1; }
	@$(DOCKER) info >/dev/null 2>&1 || { echo 'ERROR: Docker daemon is unavailable.' >&2; exit 1; }
	@$(BUILDX) version >/dev/null 2>&1 || { echo 'ERROR: Docker Buildx is unavailable.' >&2; exit 1; }

ros-grpc-check-dockerfile:
	@test -f "$(ROS_GRPC_BASE_DOCKERFILE)" || { echo 'ERROR: missing $(ROS_GRPC_BASE_DOCKERFILE). Run make from repository root.' >&2; exit 1; }

build-ros-grpc-base-amd64: ros-grpc-check-docker ros-grpc-check-dockerfile
	$(BUILDX) build --platform linux/amd64 --progress $(BUILD_PROGRESS) \
	  --build-arg ROS_GRPC_BASE_IMAGE="$(ROS_GRPC_BASE_AMD64)" \
	  -f "$(ROS_GRPC_BASE_DOCKERFILE)" -t "$(AMD64_IMAGE)" --load "$(ROS_GRPC_BASE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory inspect-ros-grpc-base-amd64

build-ros-grpc-base-arm64: ros-grpc-check-docker ros-grpc-check-dockerfile
	$(BUILDX) build --platform linux/arm64 --progress $(BUILD_PROGRESS) \
	  --build-arg ROS_GRPC_BASE_IMAGE="$(ROS_GRPC_BASE_ARM64)" \
	  -f "$(ROS_GRPC_BASE_DOCKERFILE)" -t "$(ARM64_IMAGE)" --load "$(ROS_GRPC_BASE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory inspect-ros-grpc-base-arm64

build-ros-grpc-base-all: build-ros-grpc-base-amd64 build-ros-grpc-base-arm64
	@echo 'Both ROS base images built successfully.'

inspect-ros-grpc-base-amd64:
	@actual=$$($(DOCKER) image inspect "$(AMD64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AMD64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/amd64' || { echo 'ERROR: unexpected AMD64 image architecture.' >&2; exit 1; }

inspect-ros-grpc-base-arm64:
	@actual=$$($(DOCKER) image inspect "$(ARM64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(ARM64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/arm64' || { echo 'ERROR: unexpected ARM64 image architecture.' >&2; exit 1; }

inspect-ros-grpc-base-all: inspect-ros-grpc-base-amd64 inspect-ros-grpc-base-arm64

test-ros-grpc-base-amd64: inspect-ros-grpc-base-amd64
	$(DOCKER) run --rm --platform linux/amd64 --entrypoint /bin/bash "$(AMD64_IMAGE)" \
	  -lc 'source /opt/ros/jazzy/setup.bash && test "$$RMW_IMPLEMENTATION" = rmw_cyclonedds_cpp && ros2 --help >/dev/null && echo "ROS Jazzy / Cyclone DDS smoke test passed"'



