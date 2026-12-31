# robot/docker/core/Makefile.mk
# Include from robot/docker/Makefile:
#   include core/Makefile.mk
# Commands are intended to run from robot/docker (WSL PC).

CORE_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
CORE_DOCKERFILE ?= $(CORE_MK_DIR)Dockerfile
CORE_BUILD_CONTEXT ?= ../.
CORE_IMAGE ?= rasprover_core
CORE_AMD64_TAG ?= infra-amd64
CORE_ARM64_TAG ?= infra-arm64
CORE_BASE_AMD64 ?= rasprover_ros_grpc_base:dev-amd64
CORE_BASE_ARM64 ?= rasprover_ros_grpc_base:jazzy-arm64
CORE_BUILD_PROGRESS ?= plain
CORE_DOCKER ?= docker

.PHONY: core-help core-check build-core-amd64 build-core-arm64 build-core-all \
        inspect-core-amd64 inspect-core-arm64 inspect-core-all test-core-amd64

core-help:
	@printf '%s\n' \
	  'RaspRover Core targets:' \
	  '  make build-core-amd64    Build Core infrastructure for WSL Intel' \
	  '  make build-core-arm64    Build Core infrastructure for Raspberry Pi 5' \
	  '  make build-core-all      Build both platforms sequentially' \
	  '  make inspect-core-all    Verify both image architectures' \
	  '  make test-core-amd64     Run ROS CLI smoke test without hardware' \
	  '  make create-core-package   Create initial core package in development environment' \
	  ''


core-check:
	@test -f "$(CORE_DOCKERFILE)" || { echo "Missing $(CORE_DOCKERFILE)" >&2; exit 1; }
	@$(CORE_DOCKER) info >/dev/null 2>&1 || { echo 'Docker daemon unavailable' >&2; exit 1; }
	@$(CORE_DOCKER) buildx version >/dev/null 2>&1 || { echo 'Docker Buildx unavailable' >&2; exit 1; }

build-core-amd64: core-check
	@$(CORE_DOCKER) image inspect "$(CORE_BASE_AMD64)" >/dev/null 2>&1 || { echo "Build base image $(CORE_BASE_AMD64) first" >&2; exit 1; }
	$(CORE_DOCKER) buildx build --platform linux/amd64 --progress $(CORE_BUILD_PROGRESS) \
	  --build-arg ROS_BASE_IMAGE="$(CORE_BASE_AMD64)" \
	  -f "$(CORE_DOCKERFILE)" -t "$(CORE_IMAGE):$(CORE_AMD64_TAG)" \
	  --load "$(CORE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory -f "$(firstword $(MAKEFILE_LIST))" inspect-core-amd64

build-core-arm64: core-check
	@$(CORE_DOCKER) image inspect "$(CORE_BASE_ARM64)" >/dev/null 2>&1 || { echo "Build base image $(CORE_BASE_ARM64) first" >&2; exit 1; }
	$(CORE_DOCKER) buildx build --platform linux/arm64 --progress $(CORE_BUILD_PROGRESS) \
	  --build-arg ROS_BASE_IMAGE="$(CORE_BASE_ARM64)" \
	  -f "$(CORE_DOCKERFILE)" -t "$(CORE_IMAGE):$(CORE_ARM64_TAG)" \
	  --load "$(CORE_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory -f "$(firstword $(MAKEFILE_LIST))" inspect-core-arm64

build-core-all: build-core-amd64 build-core-arm64

inspect-core-amd64:
	@arch=$$($(CORE_DOCKER) image inspect "$(CORE_IMAGE):$(CORE_AMD64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(CORE_IMAGE):$(CORE_AMD64_TAG) => $$arch"; \
	  test "$$arch" = linux/amd64 || { echo 'Wrong architecture' >&2; exit 1; }

inspect-core-arm64:
	@arch=$$($(CORE_DOCKER) image inspect "$(CORE_IMAGE):$(CORE_ARM64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(CORE_IMAGE):$(CORE_ARM64_TAG) => $$arch"; \
	  test "$$arch" = linux/arm64 || { echo 'Wrong architecture' >&2; exit 1; }

inspect-core-all: inspect-core-amd64 inspect-core-arm64

test-core-amd64: inspect-core-amd64
	$(CORE_DOCKER) run --rm --platform linux/amd64 --entrypoint bash \
	  "$(CORE_IMAGE):$(CORE_AMD64_TAG)" \
	  -lc 'source /opt/ros/jazzy/setup.bash && ros2 --help >/dev/null && test "$$RMW_IMPLEMENTATION" = rmw_cyclonedds_cpp && echo "Core infrastructure smoke test OK"'


.PHONY: create-core-package

create-core-package:
	@mkdir -p ./ros2_ws/src
	@test ! -e ./ros2_ws/src/rasprover_core || \
		{ echo "ERROR: rasprover_core already exists"; exit 1; }
	docker run --rm \
		--platform linux/amd64 \
		--user "$$(id -u):$$(id -g)" \
		-v "$$(realpath ./ros2_ws/src):/workspace/ros2_ws/src" \
		-w /workspace/ros2_ws/src \
		--entrypoint bash \
		rasprover_ros_grpc_base:dev-amd64 \
		-c 'source /opt/ros/jazzy/setup.bash && \
		    ros2 pkg create rasprover_core \
		      --build-type ament_cmake \
		      --license Apache-2.0 \
		      --dependencies rclcpp'
