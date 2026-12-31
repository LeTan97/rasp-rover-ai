include docker/ros-base/Makefile.mk
include docker/ros-grpc-base/Makefile.mk
include docker/core/Makefile.mk
include docker/vision/Makefile.mk
include docker/lidar/Makefile.mk
include docker/ai_gateway/Makefile.mk


# Build Protobuf in a temporary AMD64 container for visual testing.
# Output: robot/build/proto-test-amd64

.PHONY: help test-compile-proto-amd64 clean-compiled-proto-amd64

help: base-help base-grpc-help core-help vision-help lidar-help ai-gateway-help
	@echo ""


PROTO_TEST_OUTPUT := ./build/proto-test-amd64
PROTO_TEST_IMAGE ?= rasprover_ros_base:dev-amd64

test-compile-proto-amd64:
	@echo "Cleaning previous Protobuf build..."
	@mkdir -p ./build
	@rm -rf "$(PROTO_TEST_OUTPUT)"
	@mkdir -p "$(PROTO_TEST_OUTPUT)"
	$(DOCKER) run --rm \
		--platform linux/amd64 \
		--user "$$(id -u):$$(id -g)" \
		-v "$$(realpath ./proto):/workspace/proto:ro" \
		-v "$$(realpath $(PROTO_TEST_OUTPUT)):/workspace/build/proto" \
		--entrypoint bash \
		$(PROTO_TEST_IMAGE) \
		-lc 'cmake -S /workspace/proto \
			-B /workspace/build/proto \
			-DCMAKE_BUILD_TYPE=Release \
			&& cmake --build /workspace/build/proto --parallel'
	@echo "Protobuf build completed: $(PROTO_TEST_OUTPUT)"
	@find "$(PROTO_TEST_OUTPUT)" -type f

clean-compiled-proto-amd64:
	@rm -rf "$(PROTO_TEST_OUTPUT)"
	@echo "Protobuf test build removed."

test-docker-config:
	cd docker && docker compose --profile "*" config
