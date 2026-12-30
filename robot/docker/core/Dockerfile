# syntax=docker/dockerfile:1
# Destination: robot/docker/core/Dockerfile
# Build context MUST be the repository root.
# Example: docker buildx build --platform linux/amd64 \
#   --build-arg ROS_BASE_IMAGE=rasprover_ros_base:dev-amd64 \
#   -f robot/docker/core/Dockerfile -t rasprover_core:dev-amd64 --load .

ARG ROS_BASE_IMAGE=rasprover_ros_grpc_base:jazzy-arm64
FROM ${ROS_BASE_IMAGE} AS builder

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
WORKDIR /workspace

# The source tree and proto contract are copied into the build environment.
# The actual ROS package must be present at robot/ros2_ws/src/rasprover_core.
COPY robot/ros2_ws/src/ /workspace/ros2_ws/src/
COPY robot/proto/ /workspace/robot/proto/

# Compile the shared C++ protobuf/gRPC contract. The Core package's CMake
# must link to rasprover::proto (or its installed equivalent) explicitly;
# generating the library here does not automatically link it to Core.
RUN cmake -S /workspace/robot/proto \
      -B /workspace/build/proto -DCMAKE_BUILD_TYPE=Release \
    && cmake --build /workspace/build/proto --parallel 2

# Build only the Core package and its workspace dependencies.
# ROS package names and CMake linkage must match the actual repository.
RUN source /opt/ros/jazzy/setup.bash \
    && cd /workspace/ros2_ws \
    && colcon list --names-only | grep -Fx rasprover_core \
    && colcon build --merge-install --packages-up-to rasprover_core \
         --cmake-args -DCMAKE_BUILD_TYPE=Release

# Initial runtime stage inherits the shared ROS base for ABI compatibility.
# This is not yet a minimal runtime image; optimize only after dependencies
# and actual executable names are verified.
FROM ${ROS_BASE_IMAGE} AS runtime
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV ROS_DISTRO=jazzy \
    RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
WORKDIR /workspace
COPY --from=builder /workspace/ros2_ws/install/ /workspace/ros2_ws/install/

# Do not auto-start physical hardware before verifying actual launch files,
# permissions, safety configuration and authorized hardware-test mode.
# Override this safe default with an approved launch command in Compose.
CMD ["bash", "-lc", "source /opt/ros/jazzy/setup.bash && source /workspace/ros2_ws/install/setup.bash && echo 'Core image ready; configure an approved launch command.'"]
