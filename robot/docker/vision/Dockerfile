# syntax=docker/dockerfile:1
# Build context must be repository root.
ARG ROS_BASE_IMAGE=rasprover_ros_grpc_base:jazzy-arm64
FROM ${ROS_BASE_IMAGE} AS builder
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
# Vision-only dependencies; never install OpenCV in shared ROS base.
RUN apt-get update && apt-get install -y --no-install-recommends \
    libopencv-dev libv4l-dev ros-jazzy-cv-bridge \
    ros-jazzy-image-transport ros-jazzy-sensor-msgs \
    && rm -rf /var/lib/apt/lists/*
ARG VISION_PACKAGE=rasprover_vision
WORKDIR /workspace
COPY robot/ros2_ws/src/ /workspace/ros2_ws/src/
RUN source /opt/ros/jazzy/setup.bash \
    && cd /workspace/ros2_ws \
    && colcon list --names-only | grep -Fx "${VISION_PACKAGE}" \
    && colcon build --merge-install --packages-up-to "${VISION_PACKAGE}" \
       --cmake-args -DCMAKE_BUILD_TYPE=Release

FROM ${ROS_BASE_IMAGE} AS runtime
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
# Runtime libraries and ROS dependencies for Vision only.
RUN apt-get update && apt-get install -y --no-install-recommends \
    libopencv-dev libv4l-0 ros-jazzy-cv-bridge \
    ros-jazzy-image-transport ros-jazzy-sensor-msgs \
    && rm -rf /var/lib/apt/lists/*
ENV ROS_DISTRO=jazzy RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
WORKDIR /workspace
COPY --from=builder /workspace/ros2_ws/install/ /workspace/ros2_ws/install/
# Replace with verified launch command after checking package and launch file.
CMD ["bash", "-lc", "source /opt/ros/jazzy/setup.bash && source /workspace/ros2_ws/install/setup.bash && echo 'Vision ready; launch command not configured.'"]
