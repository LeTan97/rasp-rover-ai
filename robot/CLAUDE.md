# CLAUDE.md — RaspRover Onboard Software

## 1. Scope

This directory contains the onboard software for the Waveshare RaspRover PT Pi 5 robot.

The onboard system is responsible for:

- ESP32 UART communication.
- Motor command execution.
- Wheel encoder and IMU feedback.
- Odometry and TF2.
- Pan-tilt control.
- Safe expressive LED and pan-tilt behaviors (planned).
- Battery monitoring.
- Camera acquisition.
- D500 LiDAR acquisition, scan publication, and diagnostics.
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
- Chassis LED lighting (brightness/PWM behavior must be verified against the installed firmware and wiring).
- 3S Li-ion battery system.
- D500 LiDAR (installed).

### Future Hardware

- Seeed Studio ReSpeaker XVF3800 USB microphone array.
- Direction of Arrival estimation.
- Beamforming and improved voice acquisition.
- ReSpeaker DoA/VAD integration is planned, not yet installed or hardware-validated; verify exact XVF3800 board variant, USB firmware, control interface, device permissions, and angle reference before implementation.

The installed D500 LiDAR provides planar range sensing and follows the standard Waveshare RaspRover mounting configuration. **Confirmed connection topology:** D500 UART TTL -> Audio Driver Board UART-to-USB interface -> Raspberry Pi 5 USB -> Linux USB serial interface (if exposed by the board) -> `rasprover_lidar`. The initial UART setting is 230400 bps. The board USB interface, actual Linux device path, driver, firmware compatibility, runtime scans, and mounting transform remain unverified on the robot.


## 3. Deployment Architecture

The onboard system uses four independent Docker Compose services. `DOCKER_BASE_IMAGE.md` is the source of truth for image responsibilities and dependency boundaries. D500 operating specifications and the provisional transform in this file must also be synchronized with that document.

| Service | Responsibility |
| --- | --- |
| `rasprover_core` | UART bridge, safety, odometry, TF2, battery monitoring |
| `rasprover_vision` | Camera capture, JPEG compression, image publication |
| `rasprover_lidar` | D500 acquisition, `/scan` publication, sensor diagnostics |
| `rasprover_ai_gateway` | Audio I/O, media transport, AI Server communication |

### Container Requirements

- Target architecture: Linux ARM64.
- Use `rasprover_ros_base` for Core, Vision, and LiDAR; build it from `ros:jazzy-ros-base`.
- Build AI Gateway independently from `python:3.12-slim`; do not install ROS 2 or `rclpy` there by default.
- Use multi-stage Docker builds where beneficial.
- Use host networking for Core, Vision, and LiDAR initially as required for DDS discovery; validate host IPC and shared-memory transport on the target.
- If AI Gateway uses a separate bridge network, do not assume Compose service names resolve to host-network Core/Vision. Configure reachable, access-restricted gRPC endpoints as described in `robot/docs/GRPC_API.md` and `DOCKER_BASE_IMAGE.md`.
- Use Cyclone DDS.
- Use `ROS_DOMAIN_ID=42`.
- Keep ROS 2 traffic local to the Raspberry Pi.
- Do not expose unnecessary network ports.
- Mount only required devices and configuration files.
- Avoid privileged mode unless a documented hardware requirement makes it unavoidable.

Shared-memory transport is an optimization, not an unconditional guarantee of zero-copy communication. Validate the selected ROS 2 middleware and transport configuration.

## 4. Expected Directory Structure

```text
robot
├── CLAUDE.md
├── Note.md
├── ai-gateway
│   ├── app
│   └── pyproject.toml
├── config
│   ├── ai_gateway.yaml
│   ├── cyclonedds.xml
│   └── robot_params.yaml
├── docker
│   ├── Docker-Compose.yml
│   ├── Makefile
│   ├── ai_gateway
│   │   ├── Dockerfile
│   │   └── Makefile.mk
│   ├── core
│   │   ├── Dockerfile
│   │   └── Makefile.mk
│   ├── lidar
│   │   ├── Dockerfile
│   │   └── Makefile.mk
│   ├── ros-base
│   │   ├── Dockerfile
│   │   └── Makefile.mk
│   └── vision
│       ├── Dockerfile
│       └── Makefile.mk
├── docs
│   ├── DOCKER_BASE_IMAGE.md
│   ├── ESP32_FIRMWARE_PROTOCOL.md
│   ├── GRPC_API.md
│   └── REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md
├── proto
│   ├── CMakeLists.txt
│   ├── README.md
│   └── rasprover
│       └── v1
│           ├── ai_session.proto
│           ├── audio_perception.proto
│           ├── common.proto
│           ├── expression.proto
│           ├── media.proto
│           └── robot.proto
└── ros2_ws
    └── src
        ├── rasprover_core
        │   ├── CMakeLists.txt
        │   ├── LICENSE
        │   ├── include
        │   │   └── rasprover_core
        │   ├── package.xml
        │   └── src
        ├── rasprover_lidar
        │   ├── CMakeLists.txt
        │   ├── LICENSE
        │   ├── include
        │   │   └── rasprover_lidar
        │   ├── package.xml
        │   └── src
        └── rasprover_vision
            ├── CMakeLists.txt
            ├── LICENSE
            ├── include
            │   └── rasprover_vision
            ├── package.xml
            └── src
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
| `/scan` | `sensor_msgs/msg/LaserScan` | D500 planar laser scans |

### Required Service

- `/estop`: `rasprover_msgs/srv/TriggerEStop`.

### Topic Ownership

- Only the safety node may publish approved motion commands.
- Expressive pan-tilt commands must pass through the existing gimbal safety path; the expressive controller must never publish directly to `/gimbal_cmd_safe` or write ESP32 UART.
- LED patterns must use the approved Core LED interface; no AI-side direct PWM commands.
- Only the UART bridge in Core may send hardware commands to the ESP32.
- Only the LiDAR driver may publish `/scan`; use sensor-data QoS compatible with Core subscribers.
- LiDAR publishes measurements and diagnostics only; Core owns motion validation and safety decisions.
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
- Provide the fixed `base_link -> laser_frame` mounting transform through URDF and `robot_state_publisher`; calibrate it against the actual installation before enabling LiDAR-dependent motion protection.

Expected transform hierarchy:

```text
odom
└── base_link
    ├── laser_frame
    └── pan_link
        └── tilt_link
            └── camera_link
```

Use URDF and `robot_state_publisher` for robot kinematics where appropriate. The fixed LiDAR transform must have exactly one TF publisher.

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
- JPEG quality: 80.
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

## 12. LiDAR Node

The dedicated `rasprover_lidar` container owns the installed D500 LiDAR and uses C++17, subject to verification of the selected ROS 2 driver.

### Intended ROS Interface

- Scan topic: `/scan`.
- Message type: `sensor_msgs/msg/LaserScan`.
- Sensor frame: `laser_frame`.
- Transform: `base_link -> laser_frame`, using the provisional mounting configuration below until measured and calibrated.
- Publish connection, valid-scan, stale-scan, and error diagnostics.
- Use compatible sensor-data QoS and accurate timestamps.
- Keep scan processing local; do not stream every scan to the AI Server by default.

### D500 Operating Specifications

The following values were supplied by the user for the installed D500. Treat them as configured or expected operating specifications, not independently verified manufacturer limits or measured performance.

| Parameter | Value |
| --- | --- |
| Scan angle | 360 degrees omnidirectional |
| Data packets per revolution | 16 (22.5 degrees per packet) |
| Measurement range | 0.08–12.0 m |
| Distance resolution | 0.25 mm (`dist_raw / 4.0`) |
| Sample rate | Approximately 5,000 points/s (5 kHz) |
| Nominal scan rate | 6.2 Hz |
| Operating scan-rate range | 5–8 Hz |
| Points per revolution | Approximately 800 |
| Angular resolution | Approximately 0.45 degrees |
| Communication interface | UART (Serial TTL) |
| Baud rate | 230400 bps |
| Output data | Optically compensated angle, distance in mm, reflected signal intensity (signal quality) |

Keep configured values, manufacturer specifications, and measured runtime values separate. Do not assume that distance resolution implies measurement accuracy. Do not hardcode the scan rate or angular increment when the driver can report actual values. Use timestamps and angular metadata from the validated driver.

### Provisional Mounting Transform

The D500 is installed according to the standard Waveshare RaspRover mounting configuration. The exact sensor origin relative to `base_link` and its orientation have not been measured.

The following is a development-only initial estimate, not a verified Waveshare dimension:

```yaml
lidar_transform:
  parent_frame: base_link
  child_frame: laser_frame
  x: 0.0
  y: 0.0
  z: 0.15
  roll: 0.0
  pitch: 0.0
  yaw: 0.0
  calibration_required: true
```

Translation is in meters and rotation is in radians. `z` is relative to the `base_link` origin, not the floor. Replace these values with measured offsets and verified orientation, including the actual zero-angle direction, before using the transform for obstacle-stop decisions, navigation, or sensor fusion. Do not publish this transform as calibrated. Maintain a single source of truth in the robot URDF.

### Driver and Device Requirements

- Verify the exact D500 driver package, packet format, checksum handling, and firmware compatibility before pinning dependencies.
- **Physical connection is established:** D500 UART TTL connects to the Audio Driver Board, which connects by USB to Raspberry Pi 5. Do not describe the D500 as directly wired to the Pi UART or ESP32 UART. Initial D500 serial baud rate: **230400 bps**; validate operation on hardware.
- Determine which Linux USB interface the Audio Driver Board exposes for D500. A serial node may be `/dev/ttyUSB*` or `/dev/ttyACM*`; neither name is confirmed. Prefer a uniquely verified `/dev/serial/by-id/...` path when available, and check its mapping to the real character device before Docker Compose deployment.
- Map only the verified D500 USB serial endpoint into `rasprover_lidar` as `/dev/lidar` when supported by the driver. Use configurable `LIDAR_HOST_DEVICE` (host mapping), `LIDAR_DEVICE=/dev/lidar` (container path), and `LIDAR_BAUDRATE=230400` (initial setting). Never hardcode `/dev/ttyUSB0` as an established fact.
- The Audio Driver Board may expose audio interfaces separately. AI Gateway continues to own microphone/speaker audio; it must not open the LiDAR serial endpoint. Confirm interface separation and least-privilege permissions on the actual Pi.
- Keep the D500 serial device separate from the ESP32 UART; never allow both services to open the same serial device.
- Validate packet integrity, angle ordering and wraparound, distance conversion, signal-quality interpretation, and complete-revolution assembly.
- Publish only valid scans; represent invalid or out-of-range measurements according to the selected ROS driver convention and document it. Do not treat missing returns as guaranteed free space.
- Install D500-specific driver and transport dependencies only in the LiDAR image.
- Use explicit device mappings and minimum required permissions; do not use privileged mode by default.
- Never mount or access the ESP32 UART from the LiDAR container.
- Handle disconnection, reconnection, invalid scans, and stale data explicitly.

### Safety Boundary

LiDAR publishes sensor data; Core remains the authority for motion validation. LiDAR must never directly command motors or bypass the safety node.

- Core must receive scan health and freshness information.
- Motion modes that explicitly depend on LiDAR must reject or safely stop when valid scan data is unavailable.
- Validate obstacle-stop thresholds, scan freshness limits, blind zones, calibrated mounting geometry, and braking behavior before enabling LiDAR-based motion protection.
- A healthy container does not prove that valid scans are available.
- LiDAR installation alone does not enable SLAM, mapping, localization, or autonomous navigation. A 6.2 Hz nominal scan rate is not sufficient evidence of stopping performance; measure end-to-end latency and braking distance before enabling motion.

## 13. AI Gateway

The AI Gateway uses Python 3.12, `grpcio`, and `protobuf`, independently of the ROS base image. Do not install ROS 2 or `rclpy` by default. Use the documented local gRPC or other approved transport to communicate with Core and Vision.

### Concurrency

- Run the asyncio event loop with bounded queues and backpressure.
- Keep transport callbacks non-blocking and handle graceful cancellation.
- Do not allow audio or video buffering to grow without limit.
- If a ROS bridge is later explicitly approved, isolate its executor and use thread-safe communication.

### Responsibilities

- Subscribe to onboard ROS 2 topics.
- Stream selected audio, video, and telemetry to the AI server.
- Receive validated AI server commands.
- Forward high-level commands through the approved Core interface.
- Never access the ESP32 UART directly.
- Never bypass the safety node.

### Audio

- Use ALSA-compatible USB audio.
- Default uplink audio: 16 kHz, mono, signed 16-bit PCM.
- Make capture and playback device selection configurable.
- Handle audio device disconnects.
- Prevent unbounded playback queues.
- Support future ReSpeaker XVF3800 integration without coupling DOA logic to the audio transport layer.

## 13A. Expressive Behavior and ReSpeaker Integration (Planned)

These are **target requirements**, not implemented or hardware-verified features. Preserve the four existing containers: Core owns hardware-facing behavior, AI Gateway owns audio and ReSpeaker access, and only the UART bridge communicates with ESP32. Do not create another container by default.

### 13A.1 Expressive Behavior Controller

- Implement a lightweight, event-driven state machine in `rasprover_core` with an **Expressive Behavior Controller** and **Behavior Arbiter**. Do not run a second LLM or emotion-recognition model onboard.
- Accept only structured, allowlisted *intents* from AI Server via the approved AI Gateway-to-Core interface, for example `acknowledge`, `listen`, `think`, `speak`, `idle`, `look_at_speaker`, `nod`, `return_neutral`. The AI Server must not specify raw servo angles, PWM, UART JSON, or arbitrary animation scripts.
- Keep the wire format and transport of expression intents **provisional** until the existing `robot/proto/` and local Core interfaces are inspected. If a gRPC/protobuf or ROS message change is needed, update producers, consumers, generated bindings, docs, and tests together. Do not invent or silently publish new ROS topics.
- State transitions must be deterministic and cancellable. Use bounded queues, monotonic timing, rate limits, and a safe neutral/hold behavior on stale commands, disconnects, process restarts, and unavailable hardware.
- Suggested states: `IDLE`, `LISTENING`, `THINKING`, `SPEAKING`, `ATTENDING`, `ERROR`. State names and event mappings are configurable, not firmware commands.
- Support a global expression enable/disable setting and independent LED, gimbal, and voice-direction feature flags. Default all unvalidated physical movement features to disabled.

### 13A.2 LED Expression Engine

- Reuse `/led_cmd` (`rasprover_msgs/msg/LedCmd`) and the existing Core-to-ESP32 path. Only Core may translate validated brightness patterns into UART messages.
- Candidate patterns: `steady`, `blink`, `double_blink`, `breathing`, `pulse`, and `fade`. A single light can *suggest* an eye blink through brightness change; do not assume separate eyelids or multiple independently addressable LEDs.
- Run pattern timing locally on the Pi, not as per-frame gRPC commands from the AI Server. Clamp duty/brightness and update frequency to measured firmware and electrical limits; avoid high-frequency UART spam, blocking timers, and visual flicker hazards.
- Establish baseline brightness, cancellation, and restoration semantics. Manual LED control and safety/fault indications take precedence over decorative expressions.
- Verify whether `T:132`, `IO4`, and `IO5` support actual dimming on the installed stock firmware. If only on/off is supported, use on/off patterns only; never invent undocumented PWM commands or modify firmware without approval.

### 13A.3 Pan-Tilt Gesture Engine

- Reuse the existing `/gimbal_cmd` -> gimbal safety validation -> `/gimbal_cmd_safe` -> UART bridge path. Never send raw `T:133` from the Agent or AI Gateway.
- Start with `nod`, `look_at_speaker`, `hold`, and `return_neutral` gesture templates. A nod is a small, bounded **relative tilt** trajectory around a verified current/reference position, not a hardcoded absolute angle.
- Validate pan/tilt units, mechanical range, mounting orientation, servo speed/acceleration, collision clearance, and availability of measured position feedback on the actual robot before enabling gestures. Commanded position must not be treated as measured position.
- Use smooth, bounded motion profiles with cancellation and timeout. Do not mix simultaneous tracking, nodding, and manual control; the arbiter grants exclusive gimbal ownership to one behavior at a time.
- Safety/E-Stop and authorized manual control always override expressive gestures. If feedback is stale, calibration is missing, or a limit cannot be enforced, do not start the gesture.

### 13A.4 ReSpeaker XVF3800 Adapter and Voice Direction

- The Seeed Studio ReSpeaker XVF3800 is **future hardware**. Its DoA/VAD capability is not proof that this robot can already read direction data. Confirm the exact board, installed firmware mode, USB host-control interface, audio routing, and permissions on Raspberry Pi before integration.
- Prefer a ReSpeaker adapter in `rasprover_ai_gateway`, the existing audio-device owner. Keep USB audio capture separate from USB vendor control/DoA access; use a single device owner and narrowly scoped device mapping/permissions, not privileged containers by default.
- Publish a structured, timestamped *voice direction event* to Core through an approved local interface, with DoA angle, speech-active flag, freshness, and validity. Do not require raw audio to drive the gimbal.
- Calibrate microphone 0-degree direction, handedness, mounting offset, and mapping into `base_link`/gimbal coordinates. DoA is an **azimuth cue**, not a 3D person position, speaker identity, or reliable range estimate.
- Apply temporal filtering, speech gating, deadband/hysteresis, minimum stable duration, motion rate limits, and stale-event rejection. Avoid tracking the robot's own TTS playback; ignore ambiguous/multiple speakers and uncertain direction rather than oscillating.
- Use a configured pan-only target initially; tilt should not be inferred from a horizontal DoA angle. Limit tracking to calibrated safe ranges and disable tracking when the user opts out or manual control is active.
- If ReSpeaker is absent or disconnects, preserve existing ALSA audio functionality where possible and disable only DoA-driven behavior. Do not assume fixed `/dev/snd` numbering.

### 13A.5 Behavior Arbitration and Priorities

Apply priorities in this order: (1) safety/E-Stop and hardware protection, (2) authorized manual control, (3) task-critical camera/gimbal use, (4) speaker orientation, (5) nod and other expressive gestures, (6) idle animation. Safety states cannot be overridden by AI intents.

- Enforce mutual exclusion for gimbal trajectories, bounded duration, cancellation on higher-priority events, and explicit completion/failure status.
- Keep LED patterns independent of gimbal movement where safe, but allow fault/safety LED indications to preempt decorative patterns.
- Default to no physical movement when intent, hardware state, DoA, or authorization is ambiguous. The onboard safety layer remains authoritative even if AI Server is unavailable.

### 13A.6 Configuration, Documentation, and Verification

- Put behavior toggles, patterns, brightness caps, timing, gimbal motion limits, DoA filtering/calibration, and priority policy in validated robot YAML configuration; no hardcoded hardware-specific constants.
- Document the protocol, device ownership, mounting calibration, event schema, and tests before implementation. Keep `robot/docs/ESP32_FIRMWARE_PROTOCOL.md`, `DOCKER_BASE_IMAGE.md`, `robot/proto/`, and any affected ROS interfaces consistent.
- Unit-test state transitions, arbitration, priority preemption, cancellation, stale input handling, and clamping without hardware. Integration-test AI Gateway-to-Core event delivery and device disconnects.
- Test LED patterns and pan-tilt gestures on physical hardware **only after explicit Hardware Test Mode approval**, initially at conservative limits. Record measured servo limits, LED capabilities, DoA orientation/accuracy, and end-to-end latency; do not claim these are validated from documentation alone.

## 14. Resource Constraints

The Raspberry Pi has only 4 GB RAM.

Optimize for predictable memory consumption and low latency.

- Prefer C++ for high-frequency and performance-sensitive nodes.
- Avoid local LLM, STT, TTS, and heavy face-recognition inference.
- Avoid unnecessary image and LiDAR scan copies.
- Avoid raw camera streams unless explicitly required.
- Keep Docker images and runtime dependencies minimal; keep the D500 driver out of the shared ROS base.
- Avoid unbounded queues and caches.
- Use compressed media for external communication.
- Profile CPU, RAM, bandwidth, and latency before increasing processing rates.
- Use low-cost state machines for expressive behaviors; do not add onboard AI inference for LED, gimbal gestures, or DoA control.
- Prefer dropping stale media frames to processing outdated information.
- Keep LiDAR scan queues bounded and monitor scan freshness.

## 15. Build and Validation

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

Build the shared ROS base first, then Core, Vision, LiDAR, and AI Gateway. Keep the D500 driver and transport dependencies in the LiDAR image only.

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

Do not claim that motor behavior, battery shutdown, serial timing, camera performance, LiDAR scan performance, or mounting calibration has been verified unless tested on the actual robot.

## 16. Rules for Claude Code

When working in `robot/`:

- Read this file and the root `CLAUDE.md`.
- Preserve exclusive **ESP32 UART** ownership by Core and exclusive **D500 USB serial interface** ownership by LiDAR, even though D500 uses UART TTL internally through the Audio Driver Board.
- Preserve the dedicated `rasprover_lidar` container and shared `rasprover_ros_base` dependency boundary.
- Preserve the documented D500 operating specifications; do not invent its driver, firmware, device path, or unmeasured performance.
- Do not add motor control to LiDAR or treat scan publication as proof of obstacle safety.
- Update the Docker architecture, ROS interfaces, and affected consumers together when changing LiDAR integration.
- Preserve the safety boundary.
- Do not modify stock ESP32 firmware.
- Do not add direct motor control to the AI gateway.
- Keep expressive LED and gimbal control in Core behind existing validation; keep ReSpeaker audio/DoA access in AI Gateway.
- Do not activate gestures or assume PWM dimming/DoA calibration until hardware capabilities are verified and hardware-test approval is obtained.
- Do not add heavy AI inference to the Pi without explicit justification.
- Do not change ROS topic names or message types without updating all consumers.
- Do not change hardware limits without approval.
- Do not invent USB chipset, device node, or driver: the D500-to-Audio-Driver-Board-to-USB physical path and initial 230400 bps setting are specified, while Linux enumeration, runtime configuration, scan behavior, and calibrated mounting transform remain unverified.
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


## Operations & Developer CLI (`Makefile`)

To simplify daily operation, debugging, and hardware testing over SSH, Claude Code MUST generate a root `Makefile` exposing intuitive target commands. All targets should wrap `docker compose` and ROS 2 CLI utilities cleanly.


## Remote Deployment and Hardware Testing

Before performing any remote deployment or hardware testing, read `docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md`.

Two operating modes are supported:

- **Development Mode (default):** Automatically build ARM64 Docker images, deploy over the configured SSH connection, manage containers, and perform non-invasive software diagnostics.
- **Hardware Test Mode:** Prepare and diagnose hardware tests automatically, but obtain explicit user approval before every physical hardware operation.

Never interpret permission to build, deploy, debug, or inspect software as permission to activate physical hardware.

Approval must be enforced by the execution layer or hardware-test tools, not merely by prompt instructions.

Emergency stop is always permitted.
