# CLAUDE.md - RaspRover Onboard Software

## 1. Scope and Platform

The onboard subsystem runs on Waveshare RaspRover PT Pi 5, Raspberry Pi 5 (4 GB), Ubuntu Server 24.04 ARM64, ROS 2 Jazzy and C++17. It owns ESP32 UART communication, motors, encoders, IMU, odometry/TF2, pan-tilt, battery, camera, D500 LiDAR, audio interfaces, watchdogs, hardware safety and the AI Server connection. The stock Waveshare ESP32 firmware remains unmodified unless explicitly approved.

## 2. Hardware and Ownership

- Core exclusively owns the ESP32 UART (`/dev/ttyAMA0`, initially 115200 baud, newline-delimited JSON). Only `rasprover_bridge` opens it.
- Vision exclusively owns the 5 MP, 175-degree USB camera (initially `/dev/video0`, 640x480, 20 FPS, MJPG where available, JPEG quality 80).
- LiDAR exclusively owns the installed D500 USB serial endpoint. Physical path: D500 UART TTL -> Audio Driver Board UART-to-USB -> Raspberry Pi USB -> Linux serial interface -> LiDAR container. Initial baud: 230400. The Linux node, driver, firmware, scans and mounting transform are not verified. 
- AI Gateway exclusively owns microphone/speaker audio: Waveshare SSS1629A5 USB audio codec, APA2068 amplifier and onboard microphone/speaker. ReSpeaker XVF3800 is future hardware, not installed or validated.
- ESP32 provides wheel PID, encoder, ICM20948 IMU, INA219 battery telemetry, ST3215 bus servos, OLED and hardware-specific functions. The chassis is 4WD with a 2-DOF pan-tilt and 3S Li-ion battery.
- Never grant another container access to the ESP32 UART or LiDAR serial endpoint. Use minimum necessary device mappings and permissions, not privileged mode by default.

## 3. Deployment and Image Inheritance

Four Docker Compose application services are required:

| Service | Base image | Responsibility |
| --- | --- | --- |
| `rasprover_core` | `rasprover_ros_grpc_base` | UART, safety, odometry, TF2, battery, Core gRPC adapter |
| `rasprover_vision` | `rasprover_ros_grpc_base` | Camera, compressed ROS images, Vision gRPC streaming adapter |
| `rasprover_lidar` | `rasprover_ros_base` | D500 `/scan` and diagnostics |
| `rasprover_ai_gateway` | `python:3.12-slim` | Audio I/O, local gRPC clients, AI Server streaming |

`rasprover_ros_base` inherits `ros:jazzy-ros-base` and contains common ROS 2 dependencies. `rasprover_ros_grpc_base` inherits `rasprover_ros_base` and adds gRPC C++ and Protocol Buffers build/runtime dependencies for Core and Vision. It is a build image, **not** a fifth application container. Keep OpenCV/V4L2 in Vision only and D500 driver/transport dependencies in LiDAR only. AI Gateway does not install ROS 2 or `rclpy` by default.

`robot/docs/DOCKER_BASE_IMAGE.md` is authoritative for image/dependency boundaries; `robot/docs/GRPC_API.md` is the proposed API design; `robot/proto/` contains canonical wire schemas when implemented. Preserve existing repository paths;`robot/docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md` is for build and deployment process.

Use Cyclone DDS and `ROS_DOMAIN_ID=42` for Core, Vision and LiDAR. Initially use host networking for these ROS services when needed for DDS discovery; verify IPC/shared-memory behavior. If AI Gateway is bridge-networked, host-networked service names may not resolve. Configure reachable, access-restricted local gRPC addresses; do not expose listeners to the LAN without authorization.

## 4. ROS 2 and gRPC Communication Architecture

The following is the **target architecture**, not evidence that the endpoints or adapters are implemented:

```text
                        PC AI SERVER 
                              ^
                              | Bidirectional gRPC streaming over LAN/TLS
                              v
RASPBERRY PI 5
+-------------------------------------------------------------+
| rasprover_ai_gateway (Python 3.12; no rclpy)                 |
| Audio capture/playback; session, media, control transport   |
+------------------+--------------------------+---------------+
                   | local gRPC               | local gRPC
                   v                          v
+--------------------------+  +-------------------------------+
| rasprover_core           |  | rasprover_vision              |
| gRPC adapter (:50051)*   |  | gRPC JPEG stream (:50052)*    |
| ROS 2 safety, odom, TF2  |  | ROS 2 compressed images       |
| UART bridge -> ESP32     |  | USB camera                    |
+------------+-------------+  +---------------+---------------+
             ^                                |
             | ROS 2 /scan, diagnostics       | ROS 2 status/metadata
+------------+-------------+                  |
| rasprover_lidar          |<-----------------+
| D500 USB serial -> ROS 2 |
+--------------------------+
ROS 2 Jazzy / Cyclone DDS / ROS_DOMAIN_ID=42 stays on the Pi.
* Ports are proposed configurable defaults, not verified listeners.
```

- Core, Vision and LiDAR exchange onboard data using ROS 2. LiDAR publishes `/scan`; Core consumes scans and health for approved safety modes. Vision may publish camera status/metadata to Core as required.
- AI Gateway obtains selected Core telemetry and Vision JPEG frames through their approved local gRPC adapters, **not** direct ROS subscriptions. It forwards approved high-level requests to Core; Core validates and routes them through onboard safety.
- Core gRPC must not publish directly to `/cmd_vel_safe` or `/gimbal_cmd_safe` or bypass the Safety Node. Only Core's UART bridge issues ESP32 commands.
- The Gateway-to-AI-Server link uses bidirectional gRPC streaming and TLS. Separate bounded media/control queues or streams where necessary; prioritize cancellation, acknowledgments and safety-related status over video. Do not queue stale physical commands for replay after reconnect.
- The exact gRPC server/client roles, service methods, protobuf messages, authentication, cancellation, deadlines and reconnect behavior must be checked against `robot/docs/GRPC_API.md` and `robot/proto/` before implementation. Do not invent wire fields or assume documented ports are running.
- Native AI Server services may use their approved internal APIs; do not introduce ROS 2 on the PC.

## 5. ROS 2 Interfaces and Ownership

| Topic | Type | Purpose |
| --- | --- | --- |
| `/cmd_vel` | `geometry_msgs/msg/Twist` | Requested velocity |
| `/cmd_vel_safe` | `geometry_msgs/msg/Twist` | Safety-approved velocity |
| `/gimbal_cmd` | `rasprover_msgs/msg/GimbalCmd` | Requested gimbal motion |
| `/gimbal_cmd_safe` | `rasprover_msgs/msg/GimbalCmd` | Safety-approved gimbal motion |
| `/led_cmd` | `rasprover_msgs/msg/LedCmd` | Approved LED interface |
| `/esp32/feedback` | `rasprover_msgs/msg/Esp32Feedback` | Validated telemetry |
| `/battery_state` | `sensor_msgs/msg/BatteryState` | Battery state |
| `/odom` | `nav_msgs/msg/Odometry` | Odometry |
| `/tf` | `tf2_msgs/msg/TFMessage` | Dynamic transforms |
| `/camera/image_raw/compressed` | `sensor_msgs/msg/CompressedImage` | JPEG frames |
| `/scan` | `sensor_msgs/msg/LaserScan` | D500 planar scans |

Service: `/estop` (`rasprover_msgs/srv/TriggerEStop`: `bool engage`, `string reason` -> `bool success`). Only the safety node publishes approved motion; only the UART bridge sends ESP32 hardware commands; only LiDAR publishes `/scan`; each TF transform has one publisher. Use appropriate ROS QoS and parameters.

Custom messages: `GimbalCmd` contains `float32 pan_angle`, `float32 tilt_angle`, `uint16 speed`, `uint8 acceleration`; document angle units and conventions. `LedCmd` contains `uint16 io4_pwm`, `uint16 io5_pwm`; validate supported values. `Esp32Feedback` contains available wheel/IMU/battery/gimbal telemetry; never treat commanded servo positions as measured feedback.

## 6. ESP32 UART Bridge

Defaults: `/dev/ttyAMA0`, 115200, 8N1, no hardware flow control, newline-delimited JSON. Firmware-dependent examples (validate against installed revision):

```json
{"T":900,"main":1,"module":2}
{"T":131,"cmd":1}
{"T":13,"X":0.0,"Z":0.0}
{"T":133,"X":0.0,"Y":0.0,"SPD":0,"ACC":0}
{"T":132,"IO4":0,"IO5":0}
```

Use C++17, `rclcpp`, `nlohmann::json`, bounded RX buffers, validated fields, explicit reconnect handling and synchronized writes. Separate serial RX from ROS callbacks, avoid blocking the executor and avoid INFO logging every frame. Do not invent unsupported commands. Consult `robot/docs/ESP32_FIRMWARE_PROTOCOL.md` before changing the hardware abstraction.

## 7. Safety and Battery

Physical safety overrides conversation, latency and autonomy. Initial maximum linear speed: 0.65 m/s; angular maximum must be configured and calibrated. Reject malformed, NaN, infinite, stale, unauthorized and expired commands. Use monotonic watchdog timing; default deadman timeout is 400 ms. On timeout, issue zero velocity, prevent stale command resumption and require a fresh valid command. Gateway command refresh must be shorter than the watchdog period.

E-Stop requests immediate zero velocity, blocks further motion and stays latched until explicitly cleared; record reason/time. Software E-Stop is not a physical cutoff. Handle gateway/server/network failures, stale UART feedback, missing telemetry and expired authorizations safely. ROS publication alone does not prove motors stopped.

3S battery initial low-voltage proposal: 9.6 V sustained for 5 seconds; actual BMS hard cutoff is unknown. Validate voltage sag, chemistry, topology and thresholds on hardware. Stop motion before host shutdown; use narrowly scoped shutdown permissions and avoid repeated requests.

## 8. Odometry, TF2 and Vision


- All transforms in `robot/config/robot_geometry.yaml` are relative to
  their declared parent_frame.
- Never interpret component coordinates as absolute
  coordinates in base_link unless explicitly specified.
- Generate the URDF joint origin directly from the
  component's relative position and orientation.
- Use robot_state_publisher as the single source of
  URDF-based transforms.
- Do not publish duplicate static transforms.
- Compute odometry from validated wheel/IMU feedback; publish `/odom` and `odom -> base_link`. Expected hierarchy: `odom -> base_link -> {laser_frame, pan_link -> tilt_link -> camera_link}`. Publish fixed `base_link -> laser_frame` from one URDF/robot_state_publisher source. Prefer measured gimbal joint states; label estimates. Handle IMU yaw initialization, drift, wrapping and timestamps. Do not claim localization accuracy from wheel odometry alone.

Vision uses C++17 and V4L2/OpenCV CAP_V4L2. Default 640x480, 20 FPS, MJPG if supported, JPEG quality 80, no raw publication by default. Avoid unnecessary re-encoding, use bounded queues, accurate timestamps/frame IDs, drop stale frames, handle camera reconnect and device path changes. Vision's gRPC adapter forwards compressed JPEG without involving Core in bulk image transport.

## 9. D500 LiDAR

D500 user-supplied expected specifications, not independently verified manufacturer limits: 360-degree scan; 16 packets/revolution (22.5 degrees each); 0.08-12.0 m range; 0.25 mm raw distance resolution (`dist_raw / 4.0`); approximately 5,000 points/s; nominal 6.2 Hz (5-8 Hz); approximately 800 points/revolution; approximately 0.45-degree angular resolution; UART TTL at initially 230400 baud; optically compensated angle, distance and intensity. Resolution does not imply accuracy.

Provisional development-only `base_link -> laser_frame`. Calibration is required. Verify actual sensor origin, orientation, zero-angle direction and driver packet/checksum behavior before LiDAR-based motion protection. Use `LIDAR_DEVICE` for the verified host serial device, `LIDAR_DEVICE=/dev/lidar` in the container, and initial `LIDAR_BAUDRATE=230400`. 

LiDAR publishes valid `/scan` messages and connection/validity/staleness/error diagnostics only. Core owns all safety decisions. Reject or safely stop motion modes dependent on unavailable valid scans. Validate blind zones, thresholds, scan age, braking latency and transform before enabling obstacle protection. Installation does not imply SLAM or autonomous navigation.

## 10. AI Gateway and Audio

Python 3.12 with `grpcio` and `protobuf`; no ROS 2/`rclpy` by default. Asyncio with bounded media queues, backpressure, cancellation, reconnect and device-disconnect handling. Default uplink audio: 16 kHz, mono, signed 16-bit PCM. Configurable ALSA capture/playback. Gateway never opens ESP32 UART or LiDAR serial and never bypasses Core safety.

## 11. Planned Expressive Behavior and ReSpeaker

These features are not implemented or hardware validated. Core owns Expressive Behavior Controller, Behavior Arbiter, LED patterns and pan-tilt execution. AI Server proposes allowlisted high-level intents only (`idle`, `listen`, `think`, `speak`, `acknowledge`, `nod`, `look_at_speaker`, `return_neutral`); it must never send raw servo angles, PWM or UART commands. Intents need validated source, identity/session, expiration, cancellation and bounded intensity after contract review.

Use deterministic cancellable states (`IDLE`, `LISTENING`, `THINKING`, `SPEAKING`, `ATTENDING`, `ERROR` as provisional names), monotonic timing, bounded queues, rate limits and safe neutral/hold fallback. Keep all unvalidated physical expression disabled by default.

LED patterns may include steady, blink, double blink, breathing, pulse and fade, but verify stock `T:132` IO4/IO5 dimming and electrical limits. Use `/led_cmd` and Core UART path. Gimbal gestures use `/gimbal_cmd` -> safety -> `/gimbal_cmd_safe` -> UART; require calibrated ranges, measured/reference position, smooth bounded trajectories, cancellation and timeouts. Do not mix manual control, tracking and gestures.

ReSpeaker XVF3800 is future hardware. AI Gateway owns audio/DoA/VAD acquisition when installed. DoA is an uncertain azimuth cue, not identity, range or elevation. Validate firmware, USB control interface, mounting orientation, zero angle, handedness, freshness, speech gating and TTS echo exclusion. Start with calibrated pan-only orientation; never infer tilt. Ignore ambiguous or stale cues.

Arbitration priority: (1) safety/E-Stop/hardware protection, (2) authorized manual control, (3) task-critical camera/gimbal use, (4) speaker orientation, (5) gestures, (6) idle animation. Safety or manual control preempts expressions. Configure limits, priorities, timing and feature flags in validated YAML. Unit-test state transitions, cancellation, clamping, stale inputs and priority; hardware tests require explicit approval.

## 12. Resources, Build and Validation

Pi has 4 GB RAM. Avoid onboard LLM/STT/TTS/face inference, unnecessary copies, unbounded queues and raw camera streams. Keep D500 dependencies out of shared bases, OpenCV only in Vision and gRPC C++/Protobuf in `rasprover_ros_grpc_base`. Measure CPU, RAM, bandwidth and latency before raising rates.

Build order: `rasprover_ros_base` -> `rasprover_ros_grpc_base` -> Core/Vision; LiDAR branches from `rasprover_ros_base`; AI Gateway branches from `python:3.12-slim`. Then validate Compose, ARM64 build, DDS, gRPC reachability, device isolation and health. Build/test commands refer to `robot/docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md`. Command is now in `robot/Makefile`, us this as base, can modify or improve makefile files in development progress.

Do not report hardware verification without actual approved hardware tests. Distinguish review, compilation, unit/integration testing, simulation and physical testing.

## 13. Claude Code Workflow and Operations

Read root `CLAUDE.md`, this file, `robot/docs/DOCKER_BASE_IMAGE.md`, and relevant protocol/hardware docs before implementation. Audit cross-document consistency and inspect existing code/contracts. If requirements or hardware behavior are ambiguous, ask targeted questions with proposed defaults; after confirmation update specifications before code. Do not silently change ROS topics, protobuf contracts, hardware limits, firmware or container boundaries. Keep source, config, generated bindings and documentation synchronized.

Maintain root/robot Makefile targets for Docker Compose and ROS 2 CLI operations, including the new gRPC base image build. Read `robot/docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md` before remote operations. Development Mode may build/deploy and perform non-invasive diagnostics. Hardware Test Mode requires explicit approval **before each physical hardware operation**, enforced by execution tooling. No destructive commands, firmware flashing, host shutdown, privileged access or motor activation without explicit authorization. Emergency stop is always permitted. Keep technical documentation, code, comments and commit messages in English.
