# Docker Architecture

## 1. Purpose

This document defines the Docker architecture for the RaspRover robot software running on Raspberry Pi 5.

The robot software is split into four independent containers:

| Container | Base Image | Primary Language | Responsibility |
|---|---|---|---|
| `rasprover_core` | `rasprover_ros_base` | C++17 | Hardware communication, safety, odometry, TF2, battery monitoring |
| `rasprover_vision` | `rasprover_ros_base` | C++17 | Camera capture, image processing, JPEG compression, ROS 2 image publication |
| `rasprover_lidar` | `rasprover_ros_base` | C++17 | D500 LiDAR acquisition, scan publication, sensor diagnostics |
| `rasprover_ai_gateway` | `python:3.12-slim` | Python 3.12 | Audio I/O, media transport, AI Server communication |

The architecture prioritizes:

- Clear separation of responsibilities.
- Minimal dependencies per container.
- Reproducible ARM64 builds.
- Independent development and deployment.
- Hardware access through explicit device mappings.
- No AI inference workloads on the Raspberry Pi.

## 2. Target Hardware and Platform

| Component | Specification |
|---|---|
| SBC | Raspberry Pi 5 |
| Architecture | ARM64 / AArch64 |
| Operating System | Ubuntu Server 24.04 |
| ROS 2 Distribution | Jazzy |
| C++ Standard | C++17 |
| Python Version | 3.12 |
| Container Runtime | Docker Engine |
| Main Controller | ESP32 |
| Camera | USB camera |
| LiDAR | D500 (installed) |
| Audio Input | USB or supported microphone |
| Audio Output | Raspberry Pi audio output or supported USB speaker |

All production images must target `linux/arm64`.

Development builds on other architectures are permitted, but production deployment must be validated on ARM64.

## 3. Container Architecture

### 3.1. Shared ROS Base Image

Image name:

`rasprover_ros_base`

Base image:

`ros:jazzy-ros-base`

This image provides the common build environment and shared ROS 2 dependencies used by all C++ ROS containers.

It should contain only dependencies that are genuinely shared.

Expected components:

- ROS 2 Jazzy base installation.
- C++ compiler and build toolchain.
- CMake.
- Ninja (optional).
- colcon build tools.
- ROS 2 C++ development dependencies.
- Common ROS 2 message packages.
- Common TF2 dependencies, if used by multiple packages.
- Common system utilities required by Core, Vision, and LiDAR.

Recommended build tools:

- `build-essential`
- `cmake`
- `ninja-build`
- `git`
- `pkg-config`
- `python3-colcon-common-extensions`
- `python3-rosdep`

Do not install OpenCV in this shared image.

Do not install Python AI frameworks, audio processing frameworks, or inference runtimes in this image.

The shared base image should remain relatively small and stable.

### 3.2. rasprover_core

Image name:

`rasprover_core`

Base image:

`rasprover_ros_base`

Language:

C++17

Main responsibilities:

1. ESP32 UART communication.
2. Hardware command and telemetry handling.
3. Robot safety controller.
4. Motion command validation.
5. Command timeout and watchdog handling.
6. Odometry calculation.
7. TF2 publication.
8. Battery monitoring.
9. Hardware state publication through ROS 2.

Expected dependencies:

- `rclcpp`
- `geometry_msgs`
- `nav_msgs`
- `sensor_msgs`
- `std_msgs`
- `tf2`
- `tf2_ros`
- `tf2_geometry_msgs`
- `diagnostic_msgs`
- `diagnostic_updater`, if required
- Serial communication library or Linux termios API

OpenCV must not be installed in this container unless a future, documented feature explicitly requires it.

The Core container is responsible for enforcing hardware safety independently of the AI system.

AI Server or AI Gateway failures must never disable the local hardware safety mechanisms.

### 3.3. rasprover_vision

Image name:

`rasprover_vision`

Base image:

`rasprover_ros_base`

Language:

C++17

Main responsibilities:

1. USB camera initialization.
2. Camera frame acquisition.
3. Image format conversion.
4. Image resizing when configured.
5. JPEG compression.
6. ROS 2 image publication.
7. Camera health monitoring.

Additional dependencies installed only in this image:

- OpenCV.
- V4L2 development/runtime dependencies, as required.
- `cv_bridge`, if required by the selected ROS image interface.
- `image_transport`, if required by the publication strategy.
- `sensor_msgs`.

OpenCV must be installed in the Vision image, not in `rasprover_ros_base`.

The camera device must be explicitly mapped into this container.

The Vision container must not control motors or directly communicate with the ESP32.

If the camera becomes unavailable, Vision must report its degraded or unavailable state without affecting Core.

### 3.4. rasprover_lidar

Image name:

`rasprover_lidar`

Base image:

`rasprover_ros_base`

Language:

C++17, subject to the verified D500 ROS 2 driver interface.

Main responsibilities:

1. Initialize and communicate with the installed D500 LiDAR.
2. Acquire and publish planar laser scans through ROS 2.
3. Publish sensor health and connection diagnostics.
4. Detect missing, stale or invalid scans.
5. Apply verified sensor configuration, including frame ID, scan rate and angular/range settings.
6. Recover from device disconnection when supported by the driver.

Expected dependencies installed only in this image:

- `rclcpp`
- `sensor_msgs`
- `diagnostic_msgs`
- `diagnostic_updater`, if required
- D500-specific driver and transport dependencies, after verification
- `tf2_ros`, only if required by the selected integration

The installed D500 communicates over UART TTL at an initially specified 230400 bps, but its physical connection to Raspberry Pi 5 is **D500 UART -> Audio Driver Board UART-to-USB interface -> Raspberry Pi USB -> Linux USB serial device -> rasprover_lidar**. The Audio Driver Board is the intermediary, not an ESP32 UART connection. Verify the board USB interface, Linux serial node, driver compatibility, and scan performance on the target before pinning dependencies. Do not assume the USB serial chipset or node name.

The LiDAR container must not control motors, access the ESP32 UART, or bypass Core safety checks. It publishes sensor data; Core remains the authority for motion validation.

The intended scan topic is `/scan`, using `sensor_msgs/msg/LaserScan`. The intended sensor frame is `laser_frame`; the transform from `base_link` to `laser_frame` must match the measured mounting position and orientation.

LiDAR data is available to Core for obstacle-aware safety once the relevant safety logic is implemented and validated. Missing or stale scan data must be reported; motion modes that explicitly depend on LiDAR must fail safely. Do not assume that a healthy Docker container guarantees valid scans.

LiDAR does not automatically enable SLAM, localization, mapping, or autonomous navigation. Those capabilities require separate architecture and validation.

### 3.5. rasprover_ai_gateway

Image name:

`rasprover_ai_gateway`

Base image:

`python:3.12-slim`

Language:

Python 3.12

The AI Gateway is the communication bridge between robot-side media/hardware interfaces and the remote AI Server.

Main responsibilities:

1. Microphone capture.
2. Speaker playback.
3. Audio encoding and decoding.
4. Audio buffering.
5. Receiving image data from the robot-side transport.
6. Forwarding audio and image streams to the AI Server.
7. Receiving AI responses.
8. Forwarding commands and responses through the approved robot interface.
9. Connection management and reconnection.
10. Streaming health monitoring.

Expected Python dependencies:

- `grpcio`
- `grpcio-tools` (build-time, if required)
- `protobuf`
- `numpy`, if required for audio processing
- Audio processing libraries selected by implementation
- Application-specific dependencies

System packages for audio access must be installed explicitly.

Potential packages include:

- `libasound2`
- `alsa-utils`
- `libportaudio2`, if using PortAudio
- Corresponding development packages during build, if required

The final package list must follow the selected audio backend.

Do not install ROS 2 or `rclpy` in this container by default.

The Gateway should communicate with the ROS 2 environment through a documented transport interface, preferably gRPC.

This keeps the Python environment independent of the ROS 2 binary installation and its Python compatibility requirements.

The Gateway must not access the ESP32 UART directly.

It must not bypass Core safety checks when forwarding motion or hardware commands.

## 4. Image Dependency Structure

The intended image dependency tree is:

```text
ros:jazzy-ros-base
        |
        v
rasprover_ros_base
        |
        +----------------------+----------------------+
        |                      |                      |
        v                      v                      v
rasprover_core          rasprover_vision        rasprover_lidar
                               |                      |
                               +-- OpenCV             +-- D500 driver
                               +-- V4L2               +-- Driver transport
                               +-- cv_bridge (if needed)


python:3.12-slim
        |
        v
rasprover_ai_gateway
        |
        +-- gRPC
        +-- Protobuf
        +-- Audio dependencies
        +-- Gateway application
```

Core, Vision and LiDAR share the ROS base image but have separate application dependencies.

AI Gateway remains independent of the ROS base image.

## 5. Dockerfile Organization

Recommended directory structure:

```text
robot/
├── docker/
│   ├── ros-base/
│   │   └── Dockerfile
│   │
│   ├── core/
│   │   └── Dockerfile
│   │
│   ├── vision/
│   │   └── Dockerfile
│   │
│   ├── lidar/
│   │   └── Dockerfile
│   │
│   └── ai-gateway/
│       └── Dockerfile
│
├── src/
│   ├── rasprover_core/
│   ├── rasprover_vision/
│   └── rasprover_lidar/
│
├── ai_gateway/
│   ├── app/
│   ├── requirements.txt
│   └── pyproject.toml
│
├── docker-compose.yml
└── docs/
    └── DOCKER_ARCHITECTURE.md
```

Each Dockerfile must have one clear purpose.

### 5.1. Build Rules

- Use `ros:jazzy-ros-base` as the ROS base.
- Build `rasprover_ros_base` first.
- Build Core, Vision and LiDAR from the shared ROS base.
- Install the D500 driver and its dependencies only in the LiDAR image.
- Install OpenCV only in Vision.
- Build AI Gateway independently from `python:3.12-slim`.
- Use multi-stage builds when they reduce final image size.
- Keep compilers and build-only dependencies out of runtime images when practical.
- Pin important dependency versions for reproducible builds.
- Avoid installing unnecessary packages.
- Do not use `latest` tags for production image references.

## 6. ROS 2 Runtime Configuration

Core, Vision and LiDAR must run in the same ROS 2 communication environment.

Recommended initial configuration:

```yaml
environment:
  ROS_DISTRO: jazzy
  ROS_DOMAIN_ID: 42
  RMW_IMPLEMENTATION: rmw_cyclonedds_cpp
```

The Cyclone DDS implementation must be installed in the ROS images if selected.

Use the same ROS domain configuration for all ROS containers.

The initial deployment may use Docker host networking to simplify ROS 2 DDS discovery.

Example:

```yaml
network_mode: host
```

Do not assume that container isolation automatically provides ROS 2 discovery.

The final DDS configuration must be validated on the target Raspberry Pi.

AI Gateway does not need to join the ROS 2 DDS domain.

#### 6.1. Gateway-to-Core/Vision gRPC Networking

The proposed Core and Vision gRPC endpoints are ports 50051 and 50052 respectively; the AI Server gRPC endpoint is port 50061. These are configurable design defaults from `robot/docs/GRPC_API.md`, not verified running listeners.

**Important:** Docker Compose service-name DNS resolution must not be assumed when Core/Vision use `network_mode: host` and Gateway runs on a separate bridge network. The documented `CORE_GRPC_HOST=rasprover_core` and `VISION_GRPC_HOST=rasprover_vision` examples apply only when those names are resolvable on a shared Docker network.

For the initial host-network ROS deployment, select and document one reachable local address for Core and Vision (for example, an explicitly configured host address), ensure Gateway can route to it, and restrict gRPC listener exposure to trusted robot-side clients. Do not blindly bind these endpoints to every LAN interface. Validate connectivity and access controls on the target Pi. A future all-bridge design requires separate DDS discovery validation before replacing host networking.

The AI Gateway-to-AI Server connection uses a configurable LAN address and TLS as described in `robot/docs/GRPC_API.md`; do not assume the PC AI Server is a Docker service.

## 7. Hardware Device Access

Hardware devices must be mapped explicitly.

### 7.1. UART

UART is owned exclusively by `rasprover_core`.

Expected device:

```text
/dev/ttyAMA0
```

Example device mapping:

```yaml
devices:
  - /dev/ttyAMA0:/dev/ttyAMA0
```

The actual device path must be verified on the target Raspberry Pi.

Do not mount UART into Vision or AI Gateway.

### 7.2. Camera

Camera is owned exclusively by `rasprover_vision`.

Expected Linux interface:

```text
/dev/video0
```

Example:

```yaml
devices:
  - /dev/video0:/dev/video0
```

The actual device path may vary.

Camera permissions and the container user must be configured appropriately.

### 7.3. LiDAR

LiDAR is owned exclusively by `rasprover_lidar`.

**Confirmed physical wiring:** D500 UART TTL connects to the Audio Driver Board, which exposes the LiDAR connection to the Raspberry Pi over USB. The Pi-side transport is USB; the LiDAR driver is expected to communicate through the corresponding Linux serial interface if the board exposes one. This does not make LiDAR an ALSA audio device.

**Pending verification:** Check the board's USB descriptors and actual serial node on the Pi. It may appear as `/dev/ttyUSB*` or `/dev/ttyACM*`; neither is guaranteed. Use `/dev/serial/by-id/` if it uniquely identifies the LiDAR interface; otherwise establish a stable, verified mapping. If the board exposes multiple interfaces, identify the LiDAR serial interface specifically and do not map unrelated audio or control interfaces.

Read-only discovery commands on the Pi:

```bash
lsusb
ls -l /dev/serial/by-id/ 2>/dev/null
ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null
```

Illustrative Compose mapping **after** the actual host node is confirmed:

```yaml
services:
  rasprover_lidar:
    devices:
      - ${LIDAR_HOST_DEVICE:?Set verified USB serial device}:/dev/lidar
    environment:
      LIDAR_DEVICE: /dev/lidar
      LIDAR_BAUDRATE: "230400"
      LIDAR_FRAME_ID: laser_frame
      LIDAR_SCAN_TOPIC: /scan
```

`LIDAR_HOST_DEVICE` must resolve to the real character device, not an unverified path. Validate whether Docker Compose/device mapping resolves a `/dev/serial/by-id/` symlink correctly on the deployment host. Configure the selected driver to open `/dev/lidar` if supported. Grant only required serial-device permissions; do not use `privileged: true` by default. The LiDAR container alone owns this serial interface, while Core alone owns ESP32 `/dev/ttyAMA0`. Never mount the ESP32 UART in LiDAR or the LiDAR USB serial device in Core/AI Gateway.

The Audio Driver Board may also provide audio interfaces, but **AI Gateway retains ownership of microphone/speaker audio**. Physical board sharing does not imply shared ownership of the LiDAR serial endpoint. Confirm interface separation and permissions on the actual Pi.

device details:

Scan Angle: 360° omnidirectional (divided into 16 data packets/revolution, 22.5° per packet)
Measurement Range (Scanning Range): 0.08m – 12m (80mm – 12,000mm)
Distance Resolution: 0.25 mm (dist_raw / 4.0)
Sample Rate: ~5,000 points/sec (5 kHz)
Scan Rate: 6.2 Hz (operating range: 5 Hz – 8 Hz, ~800 points/revolution)
Angular Resolution: ~0.45°
Communication Interface: D500 UART TTL through Audio Driver Board UART-to-USB interface to Raspberry Pi USB
Baud Rate: 230400 bps
Output Data: Scan angle (optically compensated), actual distance (mm), and reflected signal intensity (Signal Quality).


### 7.4. Audio

Microphone and speaker are owned exclusively by `rasprover_ai_gateway`.

Audio device access must be explicitly configured.

Depending on the selected backend, this may require:

- ALSA device access.
- `/dev/snd` mapping.
- Audio group permissions.
- ALSA configuration files.
- Runtime environment variables.

Do not use privileged mode as a default solution for audio access.

Prefer the minimum required device permissions.

## 8. Inter-Container Communication

The containers have clearly separated communication responsibilities.

| Source | Destination | Transport | Purpose |
|---|---|---|---|
| Core | Vision | ROS 2 | Shared robot state and coordination when required |
| Vision | Core | ROS 2 | Camera status and optional image metadata |
| Core | AI Gateway | gRPC or documented local transport | Robot telemetry and approved command interface |
| Vision | AI Gateway | gRPC or documented local transport | Compressed image stream |
| LiDAR | Core | ROS 2 | Laser scans and sensor diagnostics for local safety and future navigation integration |
| AI Gateway | AI Server | gRPC streaming | Audio, image, telemetry and AI responses |

The exact gRPC service definitions must be documented separately in `GRPC_API.md`.

Avoid sending large image payloads through unnecessary intermediate conversions.

Prefer encoding an image once and forwarding the encoded payload.

For local image transport, evaluate latency, memory use and bandwidth before selecting the final implementation.

Use sensor-data QoS for LiDAR scans, subject to compatibility with Core subscribers. Keep scan processing local; do not stream every scan to the AI Server by default.

## 9. Safety and Failure Isolation

Safety is primarily owned by `rasprover_core`.

The following rules are mandatory:

1. Core must operate independently of AI Gateway.
2. Core must enforce motion command timeouts.
3. Core must stop or safely neutralize motion when command validity expires.
4. AI Gateway must not communicate directly with the ESP32.
5. Vision failure must not interrupt motor control.
6. AI Server disconnection must not cause uncontrolled robot movement.
7. Restarting AI Gateway must not automatically replay previous physical commands.
8. Hardware safety checks must remain local to the robot.
9. LiDAR failure or stale scans must be visible to Core. Motion modes requiring LiDAR must reject or safely stop when valid scan data is unavailable.
10. LiDAR must never directly command motors. Obstacle-stop thresholds, scan freshness limits, blind zones and braking behavior must be validated before enabling LiDAR-based motion protection.

Docker health checks are useful for detecting process failures but are not substitutes for hardware watchdogs.

## 10. Resource Management

Raspberry Pi 5 has limited resources compared with the PC AI Server.

The following guidelines apply:

- Avoid running AI inference workloads on the Pi.
- Avoid unnecessary copies of image and audio buffers.
- Keep image resolution and frame rate configurable.
- Use bounded queues for streaming data.
- Apply backpressure when network throughput is insufficient.
- Avoid unlimited buffering.
- Monitor CPU and memory consumption per container.
- Keep logging volume under control.

Initial camera defaults may be:

```yaml
CAMERA_WIDTH: 640
CAMERA_HEIGHT: 480
CAMERA_FPS: 20
IMAGE_FORMAT: jpeg
JPEG_QUALITY: 80
```

These are initial configuration values, not fixed hardware guarantees.

LiDAR acquisition rate, scan filtering and diagnostics must be configurable. Avoid unnecessary scan copies and unbounded queues. Select D500 scan rate and filtering only after verifying the driver and measuring performance on the Pi.

## 11. Configuration and Environment Variables

Configuration must be supplied through environment variables or mounted configuration files.

Avoid hardcoding hardware paths, network addresses, credentials or runtime parameters in application source code.

Suggested configuration:

### Core

```yaml
ROS_DOMAIN_ID: 42
UART_DEVICE: /dev/ttyAMA0
UART_BAUDRATE: 115200
```

### Vision

```yaml
ROS_DOMAIN_ID: 42
CAMERA_DEVICE: /dev/video0
CAMERA_WIDTH: 640
CAMERA_HEIGHT: 480
CAMERA_FPS: 20
JPEG_QUALITY: 80
```

### LiDAR

```yaml
ROS_DOMAIN_ID: 42
LIDAR_DEVICE: /dev/lidar
LIDAR_BAUDRATE: 230400  # initial specified UART setting; verify on hardware
LIDAR_HOST_DEVICE: <VERIFIED_PI_USB_SERIAL_NODE>  # Compose host mapping, not an in-container path
LIDAR_FRAME_ID: laser_frame
LIDAR_SCAN_TOPIC: /scan
LIDAR_SCAN_RATE: <VERIFIED_SCAN_RATE>
```

These are deployment placeholders, not confirmed D500 hardware settings. Configure the measured `base_link` to `laser_frame` transform separately. Use verified range, angle and freshness settings in the driver and Core safety configuration.

### AI Gateway

```yaml
AI_SERVER_HOST: <AI_SERVER_HOST>
AI_SERVER_PORT: <AI_SERVER_PORT>
AUDIO_SAMPLE_RATE: <CONFIGURED_SAMPLE_RATE>
AUDIO_CHANNELS: <CONFIGURED_CHANNELS>
AUDIO_DEVICE: <CONFIGURED_AUDIO_DEVICE>
```

Values shown in angle brackets are deployment configuration placeholders.

Secrets must be provided through an appropriate secrets mechanism or protected environment configuration. Never commit credentials to Git.

## 12. Logging and Health Checks

Each container must expose useful operational logs.

Recommended logging content:

- Startup and shutdown events.
- Dependency initialization results.
- Hardware connection status.
- Network connection status.
- Runtime errors.
- Recovery and reconnection events.
- Health state transitions.

Avoid logging raw audio, private conversations, credentials or unnecessary personal data.

Health checks should verify application-level readiness where possible.

Examples:

- Core: UART connection and ROS node readiness.
- Vision: camera initialization and frame acquisition.
- LiDAR: device connection, valid scan acquisition, scan freshness and diagnostics.
- AI Gateway: audio initialization and AI Server connectivity.

A failed remote AI connection should not cause Core to become unhealthy if the robot's local hardware control remains operational.

## 13. Build and Deployment Workflow

Recommended build order:

1. Build `rasprover_ros_base`.
2. Build `rasprover_core`.
3. Build `rasprover_vision`.
4. Build `rasprover_lidar`.
5. Build `rasprover_ai_gateway`.
6. Start the containers.
7. Verify ROS 2 discovery.
8. Verify UART communication.
9. Verify camera capture.
10. Verify D500 device access, scan publication, scan freshness and frame transform.
11. Verify microphone and speaker access.
12. Verify AI Server connectivity.

Example build commands:

```bash
docker build \
  -t rasprover_ros_base:jazzy \
  -f docker/ros-base/Dockerfile .

docker build \
  -t rasprover_core:dev \
  -f docker/core/Dockerfile .

docker build \
  -t rasprover_vision:dev \
  -f docker/vision/Dockerfile .

docker build \
  -t rasprover_lidar:dev \
  -f docker/lidar/Dockerfile .

docker build \
  -t rasprover_ai_gateway:dev \
  -f docker/ai-gateway/Dockerfile .
```

The Docker build context and `COPY` paths must be consistent with the repository layout.

For production deployment, use versioned image tags rather than development tags.

## 14. Docker Compose

Docker Compose is the primary orchestration mechanism for the robot-side containers.

It must define:

- Four application services.
- Image build configuration.
- Restart policies.
- Hardware device mappings.
- Environment configuration.
- Volumes where required.
- Network configuration.
- Health checks.
- Logging limits.

Use host networking for Core, Vision and LiDAR initially if required by DDS discovery.

Do not use `privileged: true` unless a specific hardware requirement has been demonstrated and documented.

The final Compose configuration must be validated on the target hardware.

## 15. Development and Production Separation

Development and production configurations must be distinguishable.

Development may include:

- Source code mounts.
- Debug tools.
- Development logging.
- Build tools.
- Interactive shells.

Production should:

- Run prebuilt images.
- Use non-root users where practical.
- Exclude unnecessary build tools.
- Use explicit image versions.
- Limit device access.
- Use bounded logging.
- Avoid source-code mounts.
- Restart services according to their recovery policy.

## 16. Future Extensions

The architecture should allow future addition of:

- Depth camera support.
- Additional LiDAR processing or navigation capabilities, such as SLAM and localization.
- Additional sensors.
- Alternative audio devices.
- Hardware acceleration.
- Additional ROS 2 nodes.
- Additional AI transport services.

New dependencies must be installed in the narrowest appropriate image.

Do not expand the shared ROS base image with a dependency used by only one application.

## 17. Architecture Decision Summary

| Decision | Selected Approach |
|---|---|
| ROS base | `ros:jazzy-ros-base` |
| Shared ROS image | `rasprover_ros_base` |
| Shared ROS language | C++17 |
| Core base | `rasprover_ros_base` |
| Vision base | `rasprover_ros_base` |
| LiDAR base | `rasprover_ros_base` |
| LiDAR hardware | D500, installed |
| LiDAR ownership | LiDAR container only |
| LiDAR output | `/scan` (`sensor_msgs/msg/LaserScan`) |
| LiDAR frame | `laser_frame`, measured transform required |
| LiDAR driver | To be verified and pinned |
| LiDAR safety consumer | Core, after validation |
| OpenCV | Vision image only |
| AI Gateway base | `python:3.12-slim` |
| AI Gateway language | Python 3.12 |
| ROS middleware | Cyclone DDS, subject to validation |
| ROS domain | `42` |
| UART ownership | Core only |
| Camera ownership | Vision only |
| Audio ownership | AI Gateway only |
| AI inference | Remote PC or Cloud |
| Container orchestration | Docker Compose |
| Production architecture | ARM64 |

This document is the source of truth for Docker image responsibilities and dependency boundaries.

Changes to the container architecture must be reflected here before implementation.

### 18. Cross-Document Consistency and Implementation Gates

- Repository-wide architecture: root `CLAUDE.md`; onboard ownership and hardware safety: `robot/CLAUDE.md`; AI host processes: `ai-agent/CLAUDE.md`; proposed gRPC design: `robot/docs/GRPC_API.md`; canonical wire schemas when implemented: `robot/proto/`.
- This document is the Docker image/dependency-boundary source of truth only. It must not override the Core safety authority or invent unimplemented gRPC endpoints, protobuf bindings, or ROS topics.
- The PC AI Server runs its AI applications natively; only PostgreSQL/pgvector is Docker-managed there. This document describes **robot-side** containers, not AI Server application containers.
- Before creating Dockerfiles or Compose: verify the actual repository paths, the chosen Gateway-to-host network route, Core/Vision gRPC listener bindings, selected D500 driver and serial mapping, ROS middleware configuration, and hardware permissions. Do not infer that a documented design is already implemented.
- Validate Compose syntax, ARM64 builds, gRPC reachability, DDS discovery, device isolation, and service-level health independently. A successful image build or container health check does not establish physical safety.
- No privileged containers or broad device access by default. Physical hardware tests require explicit approval under the robot's hardware-testing policy.
- Documentation consistency follow-up: references to `DOCKER_BASE_IMAGE_updated.md` in `robot/CLAUDE.md` should be changed to the actual canonical path of this document. This edit does not silently modify that separate file.
