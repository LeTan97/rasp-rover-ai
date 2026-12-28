# syntax=docker/dockerfile:1
# Destination: robot/docker/ai_gateway/Dockerfile
# Build context: repository root (robot/docker -> ../..).
# AI Gateway is Python-only: NO ROS 2, rclpy or direct ESP32 UART access.

ARG PYTHON_BASE_IMAGE=python:3.12-slim
FROM ${PYTHON_BASE_IMAGE} AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1
WORKDIR /build

# Generate Python protobuf/gRPC bindings from the canonical API v1 schemas.
# The generated bindings are architecture-independent Python source;
# grpcio/protobuf runtime wheels are selected for the target platform.
RUN python -m pip wheel --wheel-dir /wheels grpcio-tools
RUN python -m pip install --no-cache-dir --no-index --find-links=/wheels grpcio-tools
COPY robot/proto/ /build/proto/
RUN mkdir -p /build/generated \
    && python -m grpc_tools.protoc -I /build/proto \
       --python_out=/build/generated \
       /build/proto/rasprover/v1/common.proto \
       /build/proto/rasprover/v1/media.proto \
       /build/proto/rasprover/v1/robot.proto \
       /build/proto/rasprover/v1/expression.proto \
       /build/proto/rasprover/v1/audio_perception.proto \
       /build/proto/rasprover/v1/ai_session.proto \
    && python -m grpc_tools.protoc -I /build/proto \
       --grpc_python_out=/build/generated \
       /build/proto/rasprover/v1/media.proto \
       /build/proto/rasprover/v1/robot.proto \
       /build/proto/rasprover/v1/ai_session.proto

FROM ${PYTHON_BASE_IMAGE} AS runtime
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/opt/rasprover/generated \
    GATEWAY_HARDWARE_ENABLED=false
WORKDIR /opt/rasprover

# grpcio-tools is build-only. Runtime installs just grpcio and protobuf
# from the exact wheel set resolved in the builder stage.
COPY --from=builder /wheels/ /tmp/wheels/
RUN python -m pip install --no-cache-dir --no-index --find-links=/tmp/wheels grpcio protobuf \
    && rm -rf /tmp/wheels
COPY --from=builder /build/generated/ /opt/rasprover/generated/
RUN python -c 'from rasprover.v1 import common_pb2, media_pb2, robot_pb2, expression_pb2, audio_perception_pb2, ai_session_pb2; from rasprover.v1 import media_pb2_grpc, robot_pb2_grpc, ai_session_pb2_grpc; print("Gateway protobuf imports OK")'

# Do not install an audio backend or launch a service before implementation.
# Add ALSA/PortAudio packages only after the actual device/backend is selected.
USER 10001:10001
CMD ["python", "-c", "print('AI Gateway infrastructure ready; application not implemented')"]
