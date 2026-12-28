# robot/docker/ai_gateway/Makefile.mk
# Include from robot/docker/Makefile; run make from robot/docker.

AI_GATEWAY_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
AI_GATEWAY_DOCKERFILE ?= $(AI_GATEWAY_MK_DIR)Dockerfile
AI_GATEWAY_BUILD_CONTEXT ?= ../..
AI_GATEWAY_IMAGE ?= rasprover_ai_gateway
AI_GATEWAY_AMD64_TAG ?= infra-amd64
AI_GATEWAY_ARM64_TAG ?= infra-arm64
AI_GATEWAY_PYTHON_BASE ?= python:3.12-slim
AI_GATEWAY_BUILDER ?= default
AI_GATEWAY_BUILD_PROGRESS ?= plain
AI_GATEWAY_DOCKER ?= docker

.PHONY: ai-gateway-help ai-gateway-check build-ai-gateway-amd64 \
        build-ai-gateway-arm64 build-ai-gateway-all inspect-ai-gateway-amd64 \
        inspect-ai-gateway-arm64 inspect-ai-gateway-all test-ai-gateway-amd64

ai-gateway-help:
	@printf '%s\n' \
	  'RaspRover AI Gateway targets:' \
	  '  make build-ai-gateway-amd64   Build Intel/WSL image (linux/amd64)' \
	  '  make build-ai-gateway-arm64   Build Raspberry Pi image (linux/arm64)' \
	  '  make build-ai-gateway-all     Build both architectures' \
	  '  make inspect-ai-gateway-all   Check both image architectures' \
	  '  make test-ai-gateway-amd64    Test Python/gRPC imports without hardware' \
	  '' \
	  'Optional: AI_GATEWAY_BUILDER, AI_GATEWAY_PYTHON_BASE, AI_GATEWAY_BUILD_PROGRESS'

ai-gateway-check:
	@test -f "$(AI_GATEWAY_DOCKERFILE)" || { echo 'ERROR: missing $(AI_GATEWAY_DOCKERFILE)' >&2; exit 1; }
	@$(AI_GATEWAY_DOCKER) info >/dev/null 2>&1 || { echo 'ERROR: Docker daemon unavailable' >&2; exit 1; }
	@$(AI_GATEWAY_DOCKER) buildx version >/dev/null 2>&1 || { echo 'ERROR: Docker Buildx unavailable' >&2; exit 1; }
	@$(AI_GATEWAY_DOCKER) buildx inspect "$(AI_GATEWAY_BUILDER)" >/dev/null 2>&1 || { echo 'ERROR: Docker builder unavailable: $(AI_GATEWAY_BUILDER)' >&2; exit 1; }

build-ai-gateway-amd64: ai-gateway-check
	$(AI_GATEWAY_DOCKER) buildx build --builder "$(AI_GATEWAY_BUILDER)" --platform linux/amd64 --progress "$(AI_GATEWAY_BUILD_PROGRESS)" \
	  --build-arg PYTHON_BASE_IMAGE="$(AI_GATEWAY_PYTHON_BASE)" \
	  -f "$(AI_GATEWAY_DOCKERFILE)" -t "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG)" \
	  --load "$(AI_GATEWAY_BUILD_CONTEXT)"
	@actual=$$($(AI_GATEWAY_DOCKER) image inspect "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG) => $$actual"; \
	  test "$$actual" = linux/amd64 || { echo 'ERROR: wrong AMD64 architecture' >&2; exit 1; }

build-ai-gateway-arm64: ai-gateway-check
	$(AI_GATEWAY_DOCKER) buildx build --builder "$(AI_GATEWAY_BUILDER)" --platform linux/arm64 --progress "$(AI_GATEWAY_BUILD_PROGRESS)" \
	  --build-arg PYTHON_BASE_IMAGE="$(AI_GATEWAY_PYTHON_BASE)" \
	  -f "$(AI_GATEWAY_DOCKERFILE)" -t "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_ARM64_TAG)" \
	  --load "$(AI_GATEWAY_BUILD_CONTEXT)"
	@actual=$$($(AI_GATEWAY_DOCKER) image inspect "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_ARM64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_ARM64_TAG) => $$actual"; \
	  test "$$actual" = linux/arm64 || { echo 'ERROR: wrong ARM64 architecture' >&2; exit 1; }

build-ai-gateway-all: build-ai-gateway-amd64 build-ai-gateway-arm64
	@echo 'Both AI Gateway images built successfully.'

inspect-ai-gateway-amd64:
	@actual=$$($(AI_GATEWAY_DOCKER) image inspect "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG) => $$actual"; \
	  test "$$actual" = linux/amd64 || { echo 'ERROR: wrong AMD64 architecture' >&2; exit 1; }

inspect-ai-gateway-arm64:
	@actual=$$($(AI_GATEWAY_DOCKER) image inspect "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_ARM64_TAG)" --format '{{.Os}}/{{.Architecture}}') || exit 1; \
	  echo "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_ARM64_TAG) => $$actual"; \
	  test "$$actual" = linux/arm64 || { echo 'ERROR: wrong ARM64 architecture' >&2; exit 1; }

inspect-ai-gateway-all: inspect-ai-gateway-amd64 inspect-ai-gateway-arm64

test-ai-gateway-amd64: inspect-ai-gateway-amd64
	$(AI_GATEWAY_DOCKER) run --rm --platform linux/amd64 --entrypoint python \
	  "$(AI_GATEWAY_IMAGE):$(AI_GATEWAY_AMD64_TAG)" \
	  -c 'import grpc, google.protobuf; from rasprover.v1 import robot_pb2, robot_pb2_grpc, ai_session_pb2_grpc; print("AI Gateway protobuf/gRPC smoke test OK")'
