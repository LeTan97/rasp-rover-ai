# syntax=docker/dockerfile:1
# Destination: robot/docker/ros-grpc-base/Dockerfile
# Build context: repository root.
# Build after rasprover_ros_base; Core and Vision inherit this image.

ARG ROS_GRPC_BASE_IMAGE=rasprover_ros_base:jazzy-arm64
FROM ${ROS_GRPC_BASE_IMAGE}

LABEL org.opencontainers.image.title="rasprover_ros_grpc_base" \
      org.opencontainers.image.description="Shared ROS 2 Jazzy and gRPC C++/Protobuf base for RaspRover Core and Vision"

ENV DEBIAN_FRONTEND=noninteractive

# Shared C++ gRPC/Protobuf build dependencies for Core and Vision.
# Runtime libraries are installed transitively by the development packages.
# Downstream multi-stage runtime images may install only the libraries needed
# by their linked executables, after verifying the exact package versions.
RUN apt-get update && apt-get install -y --no-install-recommends \
      libgrpc++-dev \
      libprotobuf-dev \
      protobuf-compiler \
      protobuf-compiler-grpc \
    && rm -rf /var/lib/apt/lists/*

# Verify the C++ code generators are available during image build.
RUN command -v protoc \
    && command -v grpc_cpp_plugin \
    && protoc --version

WORKDIR /workspace

# Inherit ROS environment, entrypoint and default shell command from base.
