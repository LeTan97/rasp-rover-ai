# robot/docker/lidar/Makefile.mk
# Include from robot/docker/Makefile; run make from robot/docker.

LIDAR_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
LIDAR_DOCKERFILE ?= $(LIDAR_MK_DIR)Dockerfile
LIDAR_BUILD_CONTEXT ?= ../..
LIDAR_IMAGE ?= rasprover_lidar
LIDAR_AMD64_TAG ?= infra-amd64
LIDAR_ARM64_TAG ?= infra-arm64
LIDAR_BASE_AMD64 ?= rasprover_ros_base:dev-amd64
LIDAR_BASE_ARM64 ?= rasprover_ros_base:jazzy-arm64
LIDAR_PACKAGE ?= rasprover_lidar
LIDAR_BUILD_PROGRESS ?= plain
LIDAR_DOCKER ?= docker
LIDAR_BUILDER ?= default

.PHONY: lidar-help lidar-check build-lidar-amd64 build-lidar-arm64 build-lidar-all \
        inspect-lidar-amd64 inspect-lidar-arm64 inspect-lidar-all \
        test-lidar-amd64 create-lidar-package

lidar-help:
	@printf '%s\n' \
	  'RaspRover LiDAR targets:' \
	  '  make build-lidar-amd64    Build LiDAR for WSL Intel (linux/amd64)' \
	  '  make build-lidar-arm64    Build LiDAR for Raspberry Pi (linux/arm64)' \
	  '  make build-lidar-all      Build both platforms sequentially' \
	  '  make inspect-lidar-all    Verify both image architectures' \
	  '  make test-lidar-amd64     Smoke-test ROS environment (no hardware)' \
	  '  make create-lidar-package Create ROS 2 package once on WSL' \
	  '' \
	  'Optional overrides: LIDAR_BUILDER, LIDAR_PACKAGE, LIDAR_BUILD_PROGRESS'

lidar-check:
	@test -f "$(LIDAR_DOCKERFILE)" || { echo 'ERROR: missing $(LIDAR_DOCKERFILE)' >&2; exit 1; }
	@$(LIDAR_DOCKER) info >/dev/null 2>&1 || { echo 'ERROR: Docker daemon unavailable' >&2; exit 1; }
	@$(LIDAR_DOCKER) buildx version >/dev/null 2>&1 || { echo 'ERROR: Docker Buildx unavailable' >&2; exit 1; }
	@$(LIDAR_DOCKER) buildx inspect "$(LIDAR_BUILDER)" >/dev/null 2>&1 || { echo 'ERROR: Docker builder unavailable: $(LIDAR_BUILDER)' >&2; exit 1; }

build-lidar-amd64: lidar-check
	@$(LIDAR_DOCKER) image inspect "$(LIDAR_BASE_AMD64)" >/dev/null 2>&1 || { echo 'ERROR: build $(LIDAR_BASE_AMD64) first' >&2; exit 1; }
	$(LIDAR_DOCKER) buildx build --builder "$(LIDAR_BUILDER)" --platform linux/amd64 --progress "$(LIDAR_BUILD_PROGRESS)" \
	  --build-arg ROS_BASE_IMAGE="$(LIDAR_BASE_AMD64)" \
	  --build-arg LIDAR_PACKAGE="$(LIDAR_PACKAGE)" \
	  -f "$(LIDAR_DOCKERFILE)" -t "$(LIDAR_IMAGE):$(LIDAR_AMD64_TAG)" \
	  --load "$(LIDAR_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory -f "$(firstword $(MAKEFILE_LIST))" inspect-lidar-amd64

build-lidar-arm64: lidar-check
	@$(LIDAR_DOCKER) image inspect "$(LIDAR_BASE_ARM64)" >/dev/null 2>&1 || { echo 'ERROR: build $(LIDAR_BASE_ARM64) first' >&2; exit 1; }
	$(LIDAR_DOCKER) buildx build --builder "$(LIDAR_BUILDER)" --platform linux/arm64 --progress "$(LIDAR_BUILD_PROGRESS)" \
	  --build-arg ROS_BASE_IMAGE="$(LIDAR_BASE_ARM64)" \
	  --build-arg LIDAR_PACKAGE="$(LIDAR_PACKAGE)" \
	  -f "$(LIDAR_DOCKERFILE)" -t "$(LIDAR_IMAGE):$(LIDAR_ARM64_TAG)" \
	  --load "$(LIDAR_BUILD_CONTEXT)"
	@$(MAKE) --no-print-directory -f "$(firstword $(MAKEFILE_LIST))" inspect-lidar-arm64

build-lidar-all: build-lidar-amd64 build-lidar-arm64
	@echo 'Both LiDAR images built successfully.'

inspect-lidar-amd64:
	@arch=$$($(LIDAR_DOCKER) image inspect "$(LIDAR_IMAGE):$(LIDAR_AMD64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(LIDAR_IMAGE):$(LIDAR_AMD64_TAG) => $$arch"; \
	  test "$$arch" = linux/amd64 || { echo 'ERROR: wrong AMD64 architecture' >&2; exit 1; }

inspect-lidar-arm64:
	@arch=$$($(LIDAR_DOCKER) image inspect "$(LIDAR_IMAGE):$(LIDAR_ARM64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(LIDAR_IMAGE):$(LIDAR_ARM64_TAG) => $$arch"; \
	  test "$$arch" = linux/arm64 || { echo 'ERROR: wrong ARM64 architecture' >&2; exit 1; }

inspect-lidar-all: inspect-lidar-amd64 inspect-lidar-arm64

test-lidar-amd64: inspect-lidar-amd64
	$(LIDAR_DOCKER) run --rm --platform linux/amd64 --entrypoint /bin/bash "$(LIDAR_IMAGE):$(LIDAR_AMD64_TAG)" \
	  -lc 'source /opt/ros/jazzy/setup.bash && test "$$RMW_IMPLEMENTATION" = rmw_cyclonedds_cpp && ros2 --help >/dev/null && echo "LiDAR ROS smoke test OK (no hardware)"'

# Creates source once. No build artifacts are shared between architectures.
create-lidar-package:
	@mkdir -p ../ros2_ws/src
	@test ! -e ../ros2_ws/src/$(LIDAR_PACKAGE) || { echo 'ERROR: $(LIDAR_PACKAGE) already exists' >&2; exit 1; }
	$(LIDAR_DOCKER) run --rm --platform linux/amd64 \
	  --user "$$(id -u):$$(id -g)" \
	  -v "$$(realpath ../ros2_ws/src):/workspace/ros2_ws/src" \
	  -w /workspace/ros2_ws/src --entrypoint bash "$(LIDAR_BASE_AMD64)" \
	  -c 'source /opt/ros/jazzy/setup.bash && ros2 pkg create "$(LIDAR_PACKAGE)" --build-type ament_cmake --license Apache-2.0 --dependencies rclcpp sensor_msgs diagnostic_msgs'
