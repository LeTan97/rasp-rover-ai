# syntax=docker/dockerfile:1
# robot/docker/ros-base/Dockerfile
# Shared ARM64 ROS 2 Jazzy build base for Core, Vision and LiDAR.
# Build from PC with: docker buildx build --platform linux/arm64 ...
FROM ros:jazzy-ros-base

LABEL org.opencontainers.image.title="rasprover_ros_base" \
      org.opencontainers.image.description="Shared ROS 2 Jazzy C++17 build base for RaspRover"

ENV DEBIAN_FRONTEND=noninteractive \
    ROS_DISTRO=jazzy \
    ROS_DOMAIN_ID=42 \
    RMW_IMPLEMENTATION=rmw_cyclonedds_cpp \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

# Only shared toolchains, middleware and ROS interfaces.
# Protobuf/gRPC C++ are shared by Core and Vision; generation happens in
# their own image build stages, not here.
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential \
      cmake \
      ninja-build \
      pkg-config \
      git \
      python3-colcon-common-extensions \
      python3-rosdep \
      protobuf-compiler \
      protobuf-compiler-grpc \
      libprotobuf-dev \
      libgrpc++-dev \
      ros-jazzy-rmw-cyclonedds-cpp \
      ros-jazzy-rclcpp \
      ros-jazzy-geometry-msgs \
      ros-jazzy-nav-msgs \
      ros-jazzy-sensor-msgs \
      ros-jazzy-std-msgs \
      ros-jazzy-diagnostic-msgs \
      ros-jazzy-tf2 \
      ros-jazzy-tf2-ros \
      ros-jazzy-tf2-geometry-msgs \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace

# Inherit the official ROS entrypoint (sources /opt/ros/jazzy/setup.bash).
CMD ["bash"]
