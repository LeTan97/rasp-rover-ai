# CLAUDE.md — RaspRover Onboard Software

## 1. Scope

This directory contains the onboard software for the Waveshare RaspRover PT Pi 5 robot.

The onboard system is responsible for:

- ESP32 UART communication.
- Motor command execution.
- Wheel encoder and IMU feedback.
- Odometry and TF2.
- Pan-tilt control.
- Battery monitoring.
- Camera acquisition.
- Audio input and output.
- Hardware safety and watchdogs.
- Communication with the external AI server.

This subsystem runs on Raspberry Pi 5 with 4 GB RAM, Ubuntu Server 24.04 LTS ARM64, and ROS 2 Jazzy.

## 2. Hardware Architecture

The robot uses the stock Waveshare General Driver for Robots, based on ESP32.

The stock firmware is the hardware abstraction layer and must remain unmodified unless explicitly approved.

The ESP32 handles:

- High-frequency wheel PID control.
- Motor driver communication.
- Wheel encoder acquisition.
- ICM20948 9-axis IMU.
- INA219 battery monitoring.
- ST3215 bus servos.
- OLED display.
- Hardware-specific control functions.

The Raspberry Pi communicates with the ESP32 through UART JSON messages.

### Current Hardware

- Raspberry Pi 5, 4 GB RAM.
- Waveshare ESP32 general robot controller.
- 4WD chassis.
- Two-DOF ST3215 pan-tilt mechanism.
- 5 MP, 175-degree FOV USB camera.
- Waveshare SSS1629A5 USB audio codec and APA2068 amplifier.
- Onboard dual-track microphone and speaker.
- Chassis LED lighting.
- 3S Li-ion battery system.

### Future Hardware

- Seeed Studio ReSpeaker XVF3800 USB microphone array.
- Direction of Arrival estimation.
- Beamforming and improved voice acquisition.

No external LiDAR or dedicated distance sensor is currently installed.

Do not assume that the robot has reliable obstacle-distance measurements.

## 3. Deployment Architecture

The onboard system uses three Docker Compose services.

| Service | Responsibility |
| --- | --- |
| `rasprover_core` | UART bridge, safety, odometry, TF2, battery monitoring |
| `rasprover_vision` | Camera capture, JPEG compression, image publication |
| `rasprover_ai_gateway` | Audio I/O, ROS 2 integration, gRPC client |

### Container Requirements

- Target architecture: Linux ARM64.
- Use ROS 2 Jazzy-compatible images.
- Use multi-stage Docker builds where beneficial.
- All services use host networking and host IPC.
- Use Cyclone DDS.
- Use `ROS_DOMAIN_ID=42`.
- Use `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`.
- Keep ROS 2 traffic local to the Raspberry Pi.
- Do not expose unnecessary network ports.
- Mount only required devices and configuration files.
- Avoid privileged mode unless a documented hardware requirement makes it unavoidable.

Shared-memory transport is an optimization, not an unconditional guarantee of zero-copy communication. Validate the selected ROS 2 middleware and transport configuration.

## 4. Expected Directory Structure

```text
robot/
├── CLAUDE.md
├── docker-compose.yml
├── config/
│   ├── cyclonedds.xml
│   ├── robot_params.yaml
│   └── ai_gateway.yaml
├── proto/
│   └── robot_ai.proto
├── ros2_ws/
│   ├── Dockerfile
│   └── src/
│       ├── rasprover_msgs/
│       ├── rasprover_bridge/
│       ├── rasprover_safety/
│       ├── rasprover_state/
│       ├── rasprover_vision/
│       └── rasprover_bringup/
└── ai_gateway/
    ├── Dockerfile
    ├── requirements.txt
    └── src/
        ├── main.py
        ├── ros_interface.py
        ├── grpc_client.py
        ├── audio_io.py
        └── doa_tracker.py
```

Preserve this architecture when adding new features unless a change is explicitly justified.

## 5. ROS 2 Conventions

### Required Topics

| Topic | Type | Purpose |
| --- | --- | --- |
| `/cmd_vel` | `geometry_msgs/msg/Twist` | Requested velocity |
| `/cmd_vel_safe` | `geometry_msgs/msg/Twist` | Safety-approved velocity |
| `/gimbal_cmd` | `rasprover_msgs/msg/GimbalCmd` | Requested gimbal motion |
| `/gimbal_cmd_safe` | `rasprover_msgs/msg/GimbalCmd` | Safety-approved gimbal motion |
| `/led_cmd` | `rasprover_msgs/msg/LedCmd` | LED command |
| `/esp32/feedback` | `rasprover_msgs/msg/Esp32Feedback` | Parsed telemetry |
| `/battery_state` | `sensor_msgs/msg/BatteryState` | Battery state |
| `/odom` | `nav_msgs/msg/Odometry` | Robot odometry |
| `/tf` | `tf2_msgs/msg/TFMessage` | Dynamic transforms |
| `/camera/image_raw/compressed` | `sensor_msgs/msg/CompressedImage` | Compressed camera frames |

### Required Service

- `/estop`: `rasprover_msgs/srv/TriggerEStop`.

### Topic Ownership

- Only the safety node may publish approved motion commands.
- Only the UART bridge may send hardware commands to the ESP32.
- Only one component may publish each TF transform.
- Do not publish duplicate odometry or conflicting TF frames.
- Use ROS 2 parameters for configurable behavior.

Use appropriate QoS profiles for sensor data, control commands, and state updates.

## 6. UART Bridge

### Exclusive Serial Ownership

Only `rasprover_bridge` may open the ESP32 serial port.

Default serial configuration:

- Device: `/dev/ttyAMA0`.
- Baud rate: 115200.
- Data bits: 8.
- Stop bits: 1.
- Parity: None.
- Hardware flow control: Disabled.
- Protocol: Newline-delimited JSON.

Keep the serial device configurable.

### Initialization Commands

```json
{"T":900,"main":1,"module":2}
{"T":131,"cmd":1}
```

Send the initialization commands in the documented order, subject to validation against the installed stock firmware revision.

### Velocity Command

```json
{"T":13,"X":0.0,"Z":0.0}
```

### Gimbal Command

```json
{"T":133,"X":0.0,"Y":0.0,"SPD":0,"ACC":0}
```

### LED Command

```json
{"T":132,"IO4":0,"IO5":0}
```

### Implementation Requirements

- Use C++17 and `rclcpp`.
- Use `nlohmann::json` for serialization and parsing.
- Separate serial RX from ROS callbacks.
- Protect concurrent serial writes.
- Handle malformed, incomplete, and non-JSON frames.
- Enforce bounded receive buffers.
- Handle serial disconnects and reconnects explicitly.
- Avoid blocking the ROS executor.
- Do not log every telemetry frame at INFO level.
- Validate protocol fields and units against the installed firmware.
- Do not invent unsupported UART commands.

Treat ESP32 feedback as hardware input that must be validated.

## 7. Custom ROS 2 Interfaces

### `GimbalCmd.msg`

```text
float32 pan_angle
float32 tilt_angle
uint16 speed
uint8 acceleration
```

Document angle units and coordinate conventions explicitly.

### `LedCmd.msg`

```text
uint16 io4_pwm
uint16 io5_pwm
```

Validate PWM values within the supported range.

### `BatteryState.msg`

Use the standard ROS 2 battery message where possible. Add custom messages only when standard interfaces cannot represent the required telemetry.

### `Esp32Feedback.msg`

Include the required wheel velocity, IMU, battery, and available gimbal feedback fields.

Do not assume that commanded servo positions are measured positions unless confirmed by telemetry.

### `TriggerEStop.srv`

```text
bool engage
string reason
---
bool success
```

## 8. Safety Node

Safety is the highest-priority onboard responsibility.

### Velocity Limits

- Maximum linear speed: 0.65 m/s.
- Configure maximum angular velocity explicitly.
- Clamp all motion commands.
- Reject NaN, infinity, and malformed values.
- Use monotonic time for watchdog calculations.

### Deadman Watchdog

Default timeout: 400 ms.

When a valid velocity command is not refreshed before timeout:

1. Publish zero linear and angular velocity.
2. Prevent stale commands from resuming movement.
3. Require a fresh valid command before motion resumes.

The AI gateway must refresh active motion commands at a documented interval shorter than the watchdog timeout.

### Emergency Stop

When E-Stop is engaged:

- Immediately request zero velocity.
- Block subsequent motion commands.
- Keep E-Stop latched until explicitly cleared.
- Log the reason and timestamp.
- Do not automatically clear E-Stop after reconnecting.

A software E-Stop is not a substitute for a physical power cutoff.

### Network and Process Failures

Fail safely when:

- gRPC disconnects.
- AI gateway crashes.
- Safety node loses its command source.
- UART feedback becomes stale.
- Required telemetry becomes unavailable.
- A command exceeds its authorized duration.

Do not assume that ROS publication alone guarantees that the motor controller has stopped.

## 9. Battery Protection

The robot uses a 3S Li-ion battery system.

Proposed software protection threshold:

- Low voltage: 9.6 V.
- Persistence period: 5 seconds.
- Hard cutoff: Determined by the installed BMS.

The safety node must:

- Monitor battery telemetry.
- Distinguish missing data from valid voltage.
- Trigger an appropriate safe shutdown sequence.
- Stop motion before host shutdown.
- Avoid repeated shutdown requests.
- Log the shutdown reason.

Validate voltage thresholds, load sag, cell chemistry, BMS behavior, and power topology on the actual hardware before deployment.

Do not grant a container unrestricted host shutdown permissions. Use a narrowly scoped and documented shutdown mechanism.

## 10. Odometry and TF2

The robot uses a four-wheel skid-steer chassis.

Initial physical parameters:

- Tire diameter: 80 mm.
- Track width: Approximately 172 mm.

These are initial values and must be calibrated.

Responsibilities:

- Compute odometry from available wheel feedback.
- Integrate validated IMU measurements.
- Publish `/odom`.
- Broadcast `odom -> base_link`.
- Publish gimbal and camera transforms.

Expected transform hierarchy:

```text
odom
└── base_link
    └── pan_link
        └── tilt_link
            └── camera_link
```

Use URDF and `robot_state_publisher` for robot kinematics where appropriate.

For dynamic gimbal transforms, prefer measured joint states. If measured angles are unavailable, clearly document the estimation method.

Do not integrate absolute IMU yaw without handling initialization, drift, angle wrapping, and timestamp consistency.

Do not claim localization accuracy based solely on wheel odometry and IMU.

## 11. Vision Node

The camera node is implemented in C++17.

Default camera configuration:

- Device: `/dev/video0`.
- Resolution: 640 x 480.
- Frame rate: 20 FPS.
- Pixel format: MJPG when supported.
- JPEG quality: 75.
- Raw image publication: Disabled by default.

Requirements:

- Use V4L2 or OpenCV with `CAP_V4L2`.
- Avoid unnecessary image decoding and re-encoding.
- Publish compressed images.
- Use bounded frame queues.
- Prefer dropping stale frames over increasing latency.
- Keep camera resolution and frame rate configurable.
- Publish accurate timestamps and frame IDs.
- Support camera reconnect where practical.
- Avoid assuming that `/dev/video0` is permanently assigned to the same device.

## 12. AI Gateway

The AI gateway uses Python 3.12, `rclpy`, and `grpcio`.

### Concurrency

- Run the ROS 2 executor in a dedicated thread.
- Run the asyncio event loop in the main thread.
- Use thread-safe communication between ROS and asyncio.
- Do not manipulate asyncio queues directly from ROS threads.
- Use bounded queues and backpressure.
- Do not allow audio or video buffering to grow without limit.
- Implement graceful cancellation and shutdown.

### Responsibilities

- Subscribe to onboard ROS 2 topics.
- Stream selected audio, video, and telemetry to the AI server.
- Receive validated AI server commands.
- Publish high-level commands to ROS 2.
- Never access the ESP32 UART directly.
- Never bypass the safety node.

### Audio

- Use ALSA-compatible USB audio.
- Default uplink audio: 16 kHz, mono, signed 16-bit PCM.
- Make capture and playback device selection configurable.
- Handle audio device disconnects.
- Prevent unbounded playback queues.
- Support future ReSpeaker XVF3800 integration without coupling DOA logic to the audio transport layer.

## 13. Resource Constraints

The Raspberry Pi has only 4 GB RAM.

Optimize for predictable memory consumption and low latency.

- Prefer C++ for high-frequency and performance-sensitive nodes.
- Avoid local LLM, STT, TTS, and heavy face-recognition inference.
- Avoid unnecessary image copies.
- Avoid raw camera streams unless explicitly required.
- Keep Docker images and runtime dependencies minimal.
- Avoid unbounded queues and caches.
- Use compressed media for external communication.
- Profile CPU, RAM, bandwidth, and latency before increasing processing rates.
- Prefer dropping stale media frames to processing outdated information.

## 14. Build and Validation

Typical workspace build:

```bash
source /opt/ros/jazzy/setup.bash
cd /workspace/ros2_ws
colcon build --symlink-install
```

Typical test command:

```bash
colcon test
colcon test-result --verbose
```

Docker validation:

```bash
docker compose config
docker compose build
```

Before reporting a task as complete, distinguish between:

- Code review.
- Compilation.
- Unit testing.
- Integration testing.
- Simulation.
- Physical hardware testing.

Do not claim that motor behavior, battery shutdown, serial timing, or camera performance has been verified unless tested on the actual robot.

## 15. Rules for Claude Code

When working in `robot/`:

- Read this file and the root `CLAUDE.md`.
- Preserve exclusive UART ownership.
- Preserve the safety boundary.
- Do not modify stock ESP32 firmware.
- Do not add direct motor control to the AI gateway.
- Do not add heavy AI inference to the Pi without explicit justification.
- Do not change ROS topic names or message types without updating all consumers.
- Do not change hardware limits without approval.
- Ask before adding new hardware assumptions.
- Prefer testable, modular ROS 2 packages.
- Document firmware-dependent behavior.
- Clearly report hardware-dependent uncertainties.

## Firmware Protocol Reference

The ESP32 firmware protocol is documented in:

`robot/docs/ESP32_FIRMWARE_PROTOCOL.md`

This document is the primary reference for UART communication,
JSON commands, telemetry formats, firmware capabilities,
and hardware-specific behavior.

Always consult this document before implementing or modifying
the hardware abstraction layer, serial communication,
motor control, gimbal control, or telemetry parsing.
