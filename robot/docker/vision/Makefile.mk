# robot/docker/vision/Makefile.mk
# Included by robot/docker/Makefile; run make from robot/docker.

VISION_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
VISION_DOCKERFILE ?= $(VISION_MK_DIR)Dockerfile
VISION_BUILD_CONTEXT ?= ../.
VISION_IMAGE_NAME ?= rasprover_vision
VISION_AMD64_TAG ?= infra-amd64
VISION_ARM64_TAG ?= infra-arm64
VISION_PACKAGE ?= rasprover_vision
VISION_BASE_AMD64 ?= rasprover_ros_grpc_base:dev-amd64
VISION_BASE_ARM64 ?= rasprover_ros_grpc_base:jazzy-arm64
VISION_BUILDER ?= default
VISION_BUILD_PROGRESS ?= plain
VISION_DOCKER ?= $(if $(DOCKER),$(DOCKER),docker)

VISION_AMD64_IMAGE := $(VISION_IMAGE_NAME):$(VISION_AMD64_TAG)
VISION_ARM64_IMAGE := $(VISION_IMAGE_NAME):$(VISION_ARM64_TAG)

.PHONY: vision-help vision-check-docker vision-check-dockerfile \
        build-vision-amd64 build-vision-arm64 build-vision-all \
        inspect-vision-amd64 inspect-vision-arm64 inspect-vision-all \
        test-vision-amd64

vision-help:
	@printf '%s\n' \
	  'RaspRover ROS vision targets:' \
	  '  make build-vision-amd64    Build Intel/WSL development image (linux/amd64)' \
	  '  make build-vision-arm64    Build Raspberry Pi image (linux/arm64)' \
	  '  make build-vision-all      Build both architectures sequentially' \
	  '  make inspect-vision-all    Verify both local image architectures' \
	  '  make test-vision-amd64     Smoke-test ROS environment (no camera access)' \
	  '  make create-vision-package   Create vision package in development environment' \
	  '' \
	  'Optional overrides: VISION_BUILDER, VISION_PACKAGE, VISION_BUILD_PROGRESS'

vision-check-docker:
	@command -v $(VISION_DOCKER) >/dev/null 2>&1 || { echo 'ERROR: Docker CLI not found.' >&2; exit 1; }
	@$(VISION_DOCKER) info >/dev/null 2>&1 || { echo 'ERROR: Docker daemon is unavailable.' >&2; exit 1; }
	@$(VISION_DOCKER) buildx version >/dev/null 2>&1 || { echo 'ERROR: Docker Buildx is unavailable.' >&2; exit 1; }
	@$(VISION_DOCKER) buildx inspect "$(VISION_BUILDER)" >/dev/null 2>&1 || { echo 'ERROR: Vision builder not found.' >&2; exit 1; }

vision-check-dockerfile:
	@test -f "$(VISION_DOCKERFILE)" || { echo 'ERROR: missing $(VISION_DOCKERFILE). Run make from robot/docker.' >&2; exit 1; }

build-vision-amd64: vision-check-docker vision-check-dockerfile
	@$(VISION_DOCKER) image inspect "$(VISION_BASE_AMD64)" >/dev/null 2>&1 || { echo 'ERROR: build ROS base AMD64 first: $(VISION_BASE_AMD64)' >&2; exit 1; }
	$(VISION_DOCKER) buildx build --builder "$(VISION_BUILDER)" --platform linux/amd64 --progress "$(VISION_BUILD_PROGRESS)" \
	  --build-arg ROS_BASE_IMAGE="$(VISION_BASE_AMD64)" \
	  --build-arg VISION_PACKAGE="$(VISION_PACKAGE)" \
	  -f "$(VISION_DOCKERFILE)" -t "$(VISION_AMD64_IMAGE)" --load "$(VISION_BUILD_CONTEXT)"
	@actual=$$($(VISION_DOCKER) image inspect "$(VISION_AMD64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(VISION_AMD64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/amd64' || { echo 'ERROR: unexpected AMD64 image architecture.' >&2; exit 1; }

build-vision-arm64: vision-check-docker vision-check-dockerfile
	@$(VISION_DOCKER) image inspect "$(VISION_BASE_ARM64)" >/dev/null 2>&1 || { echo 'ERROR: build ROS base ARM64 first: $(VISION_BASE_ARM64)' >&2; exit 1; }
	$(VISION_DOCKER) buildx build --builder "$(VISION_BUILDER)" --platform linux/arm64 --progress "$(VISION_BUILD_PROGRESS)" \
	  --build-arg ROS_BASE_IMAGE="$(VISION_BASE_ARM64)" \
	  --build-arg VISION_PACKAGE="$(VISION_PACKAGE)" \
	  -f "$(VISION_DOCKERFILE)" -t "$(VISION_ARM64_IMAGE)" --load "$(VISION_BUILD_CONTEXT)"
	@actual=$$($(VISION_DOCKER) image inspect "$(VISION_ARM64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(VISION_ARM64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/arm64' || { echo 'ERROR: unexpected ARM64 image architecture.' >&2; exit 1; }

build-vision-all: build-vision-amd64 build-vision-arm64
	@echo 'Both Vision images built successfully.'

inspect-vision-amd64:
	@actual=$$($(VISION_DOCKER) image inspect "$(VISION_AMD64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(VISION_AMD64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/amd64' || { echo 'ERROR: unexpected AMD64 image architecture.' >&2; exit 1; }

inspect-vision-arm64:
	@actual=$$($(VISION_DOCKER) image inspect "$(VISION_ARM64_IMAGE)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(VISION_ARM64_IMAGE) => $$actual"; \
	  test "$$actual" = 'linux/arm64' || { echo 'ERROR: unexpected ARM64 image architecture.' >&2; exit 1; }

inspect-vision-all: inspect-vision-amd64 inspect-vision-arm64

test-vision-amd64: inspect-vision-amd64
	$(VISION_DOCKER) run --rm --platform linux/amd64 --entrypoint /bin/bash "$(VISION_AMD64_IMAGE)" \
	  -lc 'source /opt/ros/jazzy/setup.bash && test "$$RMW_IMPLEMENTATION" = rmw_cyclonedds_cpp && ros2 --help >/dev/null && echo "Vision ROS environment smoke test passed"'


.PHONY: create-vision-package

create-vision-package:
	@mkdir -p ../ros2_ws/src
	@test ! -e ../ros2_ws/src/rasprover_vision || \
		{ echo "ERROR: rasprover_vision already exists"; exit 1; }
	docker run --rm \
		--platform linux/amd64 \
		--user "$$(id -u):$$(id -g)" \
		-v "$$(realpath ../ros2_ws/src):/workspace/ros2_ws/src" \
		-w /workspace/ros2_ws/src \
		--entrypoint bash \
		rasprover_ros_grpc_base:dev-amd64 \
		-c 'source /opt/ros/jazzy/setup.bash && \
		    ros2 pkg create rasprover_vision \
		      --build-type ament_cmake \
		      --license Apache-2.0 \
		      --dependencies rclcpp sensor_msgs cv_bridge image_transport'
