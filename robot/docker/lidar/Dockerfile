# syntax=docker/dockerfile:1
# Destination: robot/docker/lidar/Dockerfile
# Build context: repository root (from robot/docker use ../..).
# D500 UART TTL -> Audio Driver Board UART-to-USB -> Raspberry Pi USB.
# No hardware access is granted at image build time.

ARG ROS_BASE_IMAGE=rasprover_ros_base:jazzy-arm64
FROM ${ROS_BASE_IMAGE} AS builder

ARG LIDAR_PACKAGE=rasprover_lidar
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
WORKDIR /workspace

# Common ROS dependencies are inherited from rasprover_ros_base.
# Install only LiDAR-specific dependencies when the actual D500 driver
# and transport requirements have been verified on the Raspberry Pi.
COPY robot/ros2_ws/src/ /workspace/ros2_ws/src/

RUN source /opt/ros/jazzy/setup.bash \
    && cd /workspace/ros2_ws \
    && colcon list --names-only | grep -Fx "${LIDAR_PACKAGE}" \
    && colcon build --merge-install --packages-up-to "${LIDAR_PACKAGE}" \
         --cmake-args -DCMAKE_BUILD_TYPE=Release

FROM ${ROS_BASE_IMAGE} AS runtime
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV ROS_DISTRO=jazzy \
    RMW_IMPLEMENTATION=rmw_cyclonedds_cpp \
    LIDAR_DEVICE=/dev/lidar \
    LIDAR_BAUDRATE=230400 \
    LIDAR_FRAME_ID=laser_frame \
    LIDAR_SCAN_TOPIC=/scan \
    LIDAR_HARDWARE_ENABLED=false
WORKDIR /workspace
COPY --from=builder /workspace/ros2_ws/install/ /workspace/ros2_ws/install/

# ROS_DOMAIN_ID is supplied at runtime from robot/docker/.env via Compose.
# Do not auto-start physical LiDAR until driver, permissions and config
# have been validated. This placeholder is NOT a LiDAR health check.
CMD ["bash", "-lc", "source /opt/ros/jazzy/setup.bash && source /workspace/ros2_ws/install/setup.bash && echo 'LiDAR image ready; configure an approved launch command.'"]
