# Docker Architecture - RaspRover

## 1. Purpose and Container Inventory

This is the source of truth for robot Docker image responsibilities and dependency boundaries on Raspberry Pi 5 (4 GB), Ubuntu Server 24.04 ARM64, ROS 2 Jazzy and Docker Engine. **Four application containers** are deployed; shared base images are not extra services.

| Container | Base image | Language | Responsibility |
| --- | --- | --- | --- |
| `rasprover_core` | `rasprover_ros_grpc_base` | C++17 | ESP32 UART, safety, odometry, TF2, battery, gRPC adapter |
| `rasprover_vision` | `rasprover_ros_grpc_base` | C++17 | Camera, JPEG, ROS compressed images, gRPC media adapter |
| `rasprover_lidar` | `rasprover_ros_base` | C++17 | D500 scans and diagnostics |
| `rasprover_ai_gateway` | `python:3.12-slim` | Python 3.12 | Audio I/O, media forwarding, local and remote gRPC |

Production images target `linux/arm64`; development builds on other architectures require separate validation. No AI inference workloads run on the Pi.

## 2. Shared Base Images

### 2.1 `rasprover_ros_base`

Inherits `ros:jazzy-ros-base`. Contains only dependencies shared by Core, Vision and LiDAR: ROS 2 Jazzy, C++ build tools, CMake, colcon, common ROS messages and TF2 dependencies when shared, and Cyclone DDS as selected. Suggested build packages include `build-essential`, `cmake`, `ninja-build`, `git`, `pkg-config`, `python3-colcon-common-extensions`, `python3-rosdep`. Do **not** add OpenCV, D500-specific drivers, AI frameworks or audio inference runtimes.

### 2.2 `rasprover_ros_grpc_base` (NEW)

Inherits `rasprover_ros_base`. Shared exclusively by Core and Vision. Adds gRPC C++ and Protocol Buffers build/runtime dependencies, including development headers, protobuf compiler and gRPC C++ code generation plugin for the build stage. Recommended Ubuntu package candidates (verify availability and ABI on the selected ARM64 base): `libgrpc++-dev`, `libprotobuf-dev`, `protobuf-compiler`, `protobuf-compiler-grpc`. Install only required shared libraries in lean runtime stages; do not assume version-specific runtime package names without verification. Pin compatible versions and verify `protoc`, plugin and library compatibility.

This base image provides dependencies, **not** generated application contracts or a running gRPC server. Core and Vision must explicitly compile/link the canonical `robot/proto/` bindings through their CMake build and package the required runtime artifacts. Do not assume a standalone `cmake --build robot/proto` automatically links consumers.

### 2.3 Application Images

- **Core:** inherits `rasprover_ros_grpc_base`; owns ESP32 UART, hardware safety, odometry, TF2 and approved Core gRPC adapter. Needs `rclcpp`, geometry/nav/sensor/standard messages, TF2, diagnostics, and serial/termios support. No OpenCV unless explicitly approved.
- **Vision:** inherits `rasprover_ros_grpc_base`; installs OpenCV, V4L2 and `cv_bridge`/`image_transport` only when needed. Publishes compressed ROS images and offers an approved JPEG gRPC stream. Encode once when practical, use bounded queues and drop stale frames.
- **LiDAR:** inherits `rasprover_ros_base` directly; installs only verified D500 driver/transport dependencies. Publishes `/scan` and diagnostics via ROS 2; no gRPC dependency or motor authority.
- **AI Gateway:** independently inherits `python:3.12-slim`; installs Python `grpcio`, `protobuf`, audio dependencies and optional build-time `grpcio-tools`. No ROS 2 or `rclpy` by default. Owns ALSA audio and acts as local Core/Vision gRPC client and AI Server streaming client.

## 3. Image Dependency Structure

```text
ros:jazzy-ros-base
        |
        v
rasprover_ros_base
        |
        +-----------------------------------+
        |                                   |
        v                                   v
rasprover_ros_grpc_base              rasprover_lidar
        |                                   |
        |                                   +-- D500 driver
        |                                   +-- Driver transport
        +----------------------------+
        |                            |
        v                            v
rasprover_core                 rasprover_vision
        |                            |
        +-- UART / Safety            +-- OpenCV
        +-- Odometry / TF2           +-- V4L2
        +-- Battery monitoring       +-- cv_bridge (if needed)
        +-- gRPC C++ adapter         +-- gRPC JPEG streaming

python:3.12-slim
        |
        v
rasprover_ai_gateway
        |
        +-- grpcio / Protobuf
        +-- Audio dependencies
        +-- Gateway application
```

Arrows indicate Docker image inheritance, **not runtime communication**.

## 4. Dockerfile Organization and Build Rules

Canonical paths, subject to checking the actual repository tree:

```text
robot/
  docker/
    ros-base/Dockerfile
    ros-grpc-base/Dockerfile       # NEW
    core/Dockerfile
    vision/Dockerfile
    lidar/Dockerfile
    ai-gateway/Dockerfile
    compose.yml
  ros2_ws/src/
    rasprover_core/
    rasprover_vision/
    rasprover_lidar/
  ai-gateway/
  proto/
  docs/DOCKER_BASE_IMAGE.md
```

- Build `rasprover_ros_base` first, then `rasprover_ros_grpc_base`, then Core and Vision from the gRPC base. LiDAR builds from ROS base; AI Gateway builds independently.
- Update Core/Vision Dockerfile `ROS_BASE_IMAGE` defaults to a pinned `rasprover_ros_grpc_base` tag. Keep LiDAR on `rasprover_ros_base`.
- Use consistent repository-root Docker build contexts and `COPY` paths. Use multi-stage builds where beneficial, excluding compilers and code generators from production runtime images when practical.
- Generate/link protobuf/gRPC C++ code using the actual `robot/proto/CMakeLists.txt` and consumer CMake targets; copy installed/generated shared libraries as required. Validate linkage with the built executables.
- Pin important dependency versions; avoid `latest` production tags; do not install dependencies globally on the host.
- Update Compose build references and Makefile build targets for the new base. Keep four runtime services.

## 5. ROS 2 and gRPC Runtime Boundaries

Core, Vision and LiDAR use Cyclone DDS with `ROS_DOMAIN_ID=42`, initially host networking if required for DDS discovery. Verify DDS discovery, IPC and shared-memory behavior on the Pi. AI Gateway is outside the ROS 2 domain and receives selected ROS data through local gRPC adapters.

| Source | Destination | Transport | Purpose |
| --- | --- | --- | --- |
| LiDAR | Core | ROS 2 | `/scan`, diagnostics and freshness |
| Core | Vision | ROS 2 | Robot state/coordination when required |
| Vision | Core | ROS 2 | Camera status/metadata when required |
| Core | AI Gateway | Local gRPC | Telemetry and approved command interface |
| Vision | AI Gateway | Local gRPC | Compressed JPEG stream |
| AI Gateway | AI Server | Bidirectional gRPC/TLS | Audio, image, telemetry, AI responses and high-level intents |
| Core UART bridge | ESP32 | UART JSON | Validated hardware commands and feedback |

Proposed configurable endpoints: Core `:50051`, Vision `:50052`, AI Server `:50061`. These are **design defaults, not verified listeners**. Exact service definitions and authentication belong to `robot/docs/GRPC_API.md` and canonical schemas in `robot/proto/`. Avoid exposing internal listeners to untrusted LAN clients. With host-networked Core/Vision and bridge-networked Gateway, Docker service-name DNS may not resolve; explicitly configure a reachable host route and restrict access. Verify connectivity on the Pi before deployment.

Keep media and control bounded and independently backpressured; prioritize cancellation and safety status. Do not replay stale physical commands after reconnection. Core safety remains authoritative; AI Gateway must never publish directly to protected ROS topics or access ESP32 UART.

## 6. Device Mapping and Hardware Isolation

- **Core UART:** expected `/dev/ttyAMA0`, initially 115200 baud. Map only into Core; verify real path and permissions.
- **Vision camera:** expected `/dev/video0`; device numbering may change. Map only into Vision.
- **LiDAR:** confirmed physical path D500 UART TTL -> Audio Driver Board UART-to-USB -> Pi USB. Initial 230400 baud. Determine actual Linux serial node (`/dev/ttyUSB*` or `/dev/ttyACM*` are possibilities, not confirmed). Prefer verified stable `/dev/serial/by-id/` mapping where supported. Use `LIDAR_HOST_DEVICE` host mapping, `LIDAR_DEVICE=/dev/lidar` container path and `LIDAR_BAUDRATE=230400`. Do not map ESP32 UART into LiDAR or LiDAR serial into other services.
- **Audio:** AI Gateway owns microphone/speaker ALSA access. Map only necessary `/dev/snd` interfaces and permissions. Sharing a physical Audio Driver Board does not confer ownership of the LiDAR serial endpoint.

Read-only discovery examples:

```bash
lsusb
ls -l /dev/serial/by-id/ 2>/dev/null
ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null
```

Do not use `privileged: true` by default. Confirm symlink resolution, permissions and interface isolation on the target.

## 7. LiDAR Specifications and Transform

User-supplied expected D500 parameters (not independently verified manufacturer limits): 360-degree scanning; 16 packets/revolution at 22.5 degrees/packet; 0.08-12 m range; 0.25 mm distance resolution (`dist_raw / 4.0`); approximately 5,000 points/s; nominal 6.2 Hz (operating 5-8 Hz); approximately 800 points/revolution; approximately 0.45-degree angular resolution; UART TTL 230400 baud via Audio Driver Board; compensated angle, distance and reflected intensity. Resolution is not accuracy. Validate actual packet format, checksum, driver, scan rate, angle ordering, wraparound, timestamp and signal-quality interpretation.

Provisional development-only transform `base_link -> laser_frame`: x=0, y=0, z=0.15 m; roll=pitch=yaw=0 rad. Not calibrated. Publish the fixed transform from one URDF/robot_state_publisher source; verify mounting origin/orientation and zero-angle direction before safety or navigation use. Only LiDAR publishes `/scan` (`sensor_msgs/msg/LaserScan`), with compatible sensor QoS and diagnostics. Missing/stale scans must be visible to Core. A healthy container does not prove scan validity. Do not enable obstacle-dependent motion without calibrated geometry, scan freshness, blind-zone, latency and braking validation. LiDAR does not itself enable SLAM or autonomous navigation.

## 8. Runtime Configuration and Resource Management

Use environment variables or mounted YAML; never hardcode secrets, hardware paths or deployment IPs. Initial examples:

```yaml
# Core / ROS services
ROS_DOMAIN_ID: 42
RMW_IMPLEMENTATION: rmw_cyclonedds_cpp
UART_DEVICE: /dev/ttyAMA0
UART_BAUDRATE: 115200
# Vision
CAMERA_DEVICE: /dev/video0
CAMERA_WIDTH: 640
CAMERA_HEIGHT: 480
CAMERA_FPS: 20
JPEG_QUALITY: 80
# LiDAR (host mapping configured in Compose)
LIDAR_DEVICE: /dev/lidar
LIDAR_BAUDRATE: 230400
LIDAR_FRAME_ID: laser_frame
LIDAR_SCAN_TOPIC: /scan
# Gateway: configure AI_SERVER_HOST/PORT and ALSA devices separately
```

Use bounded audio/video/scan queues, backpressure, drop stale frames, minimize copies and control logs. Profile CPU, RAM, bandwidth and latency on the 4 GB Pi before increasing rates. Keep ROS base small and stable.

## 9. Safety, Health and Failure Isolation

Core remains safe without AI Gateway or AI Server. Core enforces motion validity, watchdogs, E-Stop, battery and UART safety. Vision failure must not interrupt motor safety. LiDAR never commands motors; LiDAR-dependent modes fail safely without fresh valid scans. Network disconnects must not cause continued motion or stale command replay. Docker health checks are not hardware watchdogs.

Health checks should distinguish process readiness from hardware functionality: Core UART/ROS readiness; Vision camera/frame acquisition; LiDAR valid scan freshness; Gateway audio and AI Server connectivity. Log startup/shutdown, connection and recovery events, not private audio/video, secrets or excessive telemetry.

## 10. Build, Deployment and Validation

Build order:

1. `rasprover_ros_base`.
2. `rasprover_ros_grpc_base`.
3. `rasprover_core` and `rasprover_vision`.
4. `rasprover_lidar` from ROS base.
5. `rasprover_ai_gateway` from Python slim.
6. Validate Compose configuration and start the four application services only after the approved deployment checks.
7. Verify ROS discovery, gRPC reachability, device isolation, UART, camera, LiDAR scan freshness/TF, audio and AI Server connectivity according to test authorization.

Illustrative repository-root build commands (adjust tags/platform and actual paths consistently):

```bash
docker build -t rasprover_ros_base:jazzy-arm64 -f robot/docker/ros-base/Dockerfile .
docker build --build-arg ROS_BASE_IMAGE=rasprover_ros_base:jazzy-arm64 -t rasprover_ros_grpc_base:jazzy-arm64 -f robot/docker/ros-grpc-base/Dockerfile .
docker build --build-arg ROS_BASE_IMAGE=rasprover_ros_grpc_base:jazzy-arm64 -t rasprover_core:dev -f robot/docker/core/Dockerfile .
docker build --build-arg ROS_BASE_IMAGE=rasprover_ros_grpc_base:jazzy-arm64 -t rasprover_vision:dev -f robot/docker/vision/Dockerfile .
docker build --build-arg ROS_BASE_IMAGE=rasprover_ros_base:jazzy-arm64 -t rasprover_lidar:dev -f robot/docker/lidar/Dockerfile .
docker build -t rasprover_ai_gateway:dev -f robot/docker/ai-gateway/Dockerfile .
```

Run `docker compose config` and relevant build/tests. Do not claim these commands or physical hardware were validated without executing approved tests. Development may use source mounts and debugging; production should use pinned prebuilt images, non-root users where practical, bounded logs, minimal permissions and no source mounts.

## 11. Architecture Decisions and Implementation Gates

| Decision | Selected approach |
| --- | --- |
| ROS upstream | `ros:jazzy-ros-base` |
| Common ROS base | `rasprover_ros_base` |
| Shared Core/Vision gRPC base | `rasprover_ros_grpc_base` (new) |
| Core/Vision base | `rasprover_ros_grpc_base` |
| LiDAR base | `rasprover_ros_base` |
| AI Gateway base | `python:3.12-slim` |
| ROS middleware/domain | Cyclone DDS / `42` |
| ROS 2 scope | Pi-local Core, Vision, LiDAR |
| Local Core/Vision interface | gRPC adapters, subject to proto verification |
| AI Server interface | gRPC streaming over TLS |
| UART / camera / LiDAR / audio owners | Core / Vision / LiDAR / AI Gateway |
| AI Server deployment | Native AI services; only PostgreSQL/pgvector in Docker |
| Runtime application containers | Four |
| Production architecture | ARM64 |

Before implementing Dockerfiles, Compose or gRPC adapters: inspect actual paths, `robot/proto/`, consumer CMake files, `robot/docs/GRPC_API.md`, network routes, permissions and verified driver details. If specifications conflict or leave ambiguous behavior, request targeted clarification and update the relevant specification before code. Synchronize root and subsystem CLAUDE files, generated bindings, tests and deployment documentation. No privileged containers or physical hardware tests without explicit approval under `robot/docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md`.
