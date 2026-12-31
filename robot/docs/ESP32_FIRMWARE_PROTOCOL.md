# ESP32 Firmware Protocol and Hardware Reference
## 1. Firmware Baseline

### 1.1. Installed Firmware Identification

The currently installed ESP32 firmware reports the following build information:

```text
arduino-lib-builder
21:30:11
Oct 22 2024
v5.1.4-972-g632e0c2a9f-dirty
```

This is the firmware identification reported by the physical robot.

Important:

- Treat this installed firmware as the hardware compatibility baseline.
- Do not assume that the current Waveshare GitHub `main` branch exactly matches the installed firmware.
- The `-dirty` suffix indicates a potentially modified source build.
- The reported build string must not be treated as proof of an exact clean Git release.
- Verify command behavior against the installed firmware before making hardware assumptions.

### 1.2. Reference Source Code

Primary ESP32 firmware repository:

https://github.com/waveshareteam/ugv_base_ros/tree/main/ROS_Driver

Manufacturer Raspberry Pi reference:

https://github.com/waveshareteam/ugv_rpi

The Raspberry Pi repository is reference material only. The production robot software is independently implemented using C++17 and ROS2 Jazzy.

### 1.3. Confirmed Hardware Information

| Component | Confirmed information |
|---|---|
| Low-level controller | ESP32 |
| Firmware build identifier | `v5.1.4-972-g632e0c2a9f-dirty` |
| UART baud rate | 115200 |
| IMU reference model | ICM-20948 |
| LED control command | `T=132` |
| LED output channel | IO5 |
| Gimbal pan reference range | -180° to +180° |
| Gimbal tilt reference range | -30° to +90° |
| Wheel feedback | Left and right encoder fields |
| Battery feedback | Voltage field `v` |
| Encoder counts per revolution | 2100 pulse |
| Wheel diameter | 0.0800 m |

- IMU use Adafruit ICM-20948 sensor:
    Sensor	Variables	Measurement unit	Description
    Accelerometer	ax, ay, az	m/s²	Linear acceleration along X, Y, Z axes
    Gyroscope	gx, gy, gz	rad/s	Angular velocity around X, Y, Z axes
    Magnetometer	mx, my, mz	µT	Magnetic field along X, Y, Z axes
    Temperature	temp	°C	Sensor temperature
    Roll	icm_roll	Degree (°)	Rotation around X-axis
    Pitch	icm_pitch	Degree (°)	Rotation around Y-axis
    Yaw	icm_yaw	Degree (°)	Rotation around Z-axis

- Heartbeat max time is 3000 ms. If heartbeat doesn't receive, it will automatically stop wheels.
- Firmware feedback frequency is set by command ID `CMD_FEEDBACK_FLOW_INTERVAL	142`

The IO5 output is physically connected to a robot light.

The manufacturer Raspberry Pi reference implementation identifies IO5 as `head_light_status` and IO4 as `base_light_status`.

- Actual Gimbal Mechanical Limits:
  Axis |	Minimum angle |	Maximum angle |	Total angular range
  PAN	|-180° |	+180° |	360°
  TILT |	-30° |	+90° |	120°

Do not assume that these software labels fully describe the physical LED placement without hardware verification.

### 1.4. Unverified Hardware Parameters

Keep uncertain hardware parameters configurable until verified.
## 1. Overview

This document describes the ESP32 firmware, UART communication protocol, command formats, telemetry structures, and hardware interfaces used by the RaspRover AI Companion project.

The project uses the Waveshare RaspRover platform with the manufacturer's ESP32 firmware.

The Raspberry Pi 5 acts as the upper-level computer, while the ESP32 acts as the lower-level hardware controller.

The custom robot software is implemented using ROS2 Jazzy and C++17.

The manufacturer-provided Raspberry Pi software is used only as a technical reference and is not part of the production runtime architecture.

## 2. Reference Repositories

### ESP32 Firmware

Repository:

https://github.com/waveshareteam/ugv_base_ros/tree/main/ROS_Driver

The ESP32 firmware is the primary reference for:

- UART communication.
- JSON command definitions.
- Motor control.
- Encoder feedback.
- IMU data acquisition.
- Battery monitoring.
- Pan-tilt gimbal control.
- LED control.
- Emergency stop behavior.
- Hardware-level safety mechanisms.

Important firmware files:

| File | Responsibility |
|---|---|
| `ROS_Driver.ino` | Firmware initialization and main execution loop |
| `json_cmd.h` | JSON command and feedback definitions |
| `uart_ctrl.h` | UART command parsing and dispatch |
| `movtion_module.h` | Motor control and motion processing |
| `gimbal_module.h` | Pan-tilt gimbal control |
| `IMU_ctrl.h` | IMU acquisition and processing |
| `battery_ctrl.h` | Battery voltage monitoring |
| `ugv_config.h` | Robot and module configuration |
| `ugv_led_ctrl.h` | LED control |
| `ugv_advance.h` | Additional robot control functions |

### Manufacturer Raspberry Pi Software

Repository:

https://github.com/waveshareteam/ugv_rpi

This repository is a secondary reference only.

Important files:

| File | Reference purpose |
|---|---|
| `base_ctrl.py` | UART communication, command construction, and feedback parsing |
| `audio_ctrl.py` | Manufacturer audio capture and playback implementation |
| `asound.conf` | ALSA audio device configuration reference |

Do not reuse the manufacturer's Python hardware controller as the production Robot Core.

Do not assume manufacturer audio configuration is directly compatible with Ubuntu Server 24.04.

## 3. Hardware Architecture


The ESP32 remains responsible for direct hardware interaction:

| Component | Responsibility |
|---|---|
| Raspberry Pi 5 | ROS2 execution and upper-level robot control |
| ESP32 | Low-level hardware control |
| Motor driver | Motor actuation |
| Wheel encoders | Wheel motion feedback |
| IMU | Inertial measurements |
| Battery monitoring circuit | Battery voltage acquisition |
| Pan-tilt servos | Camera orientation control |


The Raspberry Pi must communicate with the ESP32 through the documented serial protocol. It remains responsible for following hardware interactions:
| USB camera | Visual perception |
| Microphone | Audio capture |
| Speaker | Audio playback |

## 4. UART Communication

### 4.1. Serial Configuration

| Parameter | Value |
|---|---|
| Interface | UART |
| Raspberry Pi device | `/dev/ttyAMA0` |
| Baud rate | 115200 |
| Data bits | 8 |
| Parity | None |
| Stop bits | 1 |
| Encoding | UTF-8 |
| Protocol | JSON |
| Message delimiter | Newline (`\n`) |

The serial device must be configurable through ROS2 parameters.

Do not hardcode serial device paths throughout the implementation.

Only the Robot Core hardware abstraction layer may access the UART device.

### 4.2. Message Framing

Each command is a JSON object terminated by a newline character.

Example:

```json
{"T":130}
```

The actual transmitted message is:

```text
{"T":130}\n
```

Each JSON object represents one protocol message.

Do not assume that one serial read operation always contains exactly one complete message.

The UART implementation must support:

- Partial messages.
- Multiple messages in a single read.
- Empty lines.
- Malformed JSON.
- Unexpected message types.
- Serial disconnection.
- Serial reconnection.
- Bounded receive buffers.

Use a single serial writer to prevent interleaved commands.

### 4.3. Command Identifier

The `T` field identifies the command or feedback message type.

Field names are case-sensitive.

Do not rename firmware fields when serializing commands.

For example:

- `T` is different from `t`.
- `X` is different from `x`.
- `L` is different from `l`.

## 5. Motor Control Protocol

### 5.1. ROS Velocity Control

Command ID: `13`

Purpose:

Controls the robot using linear and angular velocity.

```json
{"T":13,"X":0.1,"Z":0.3}
```

| Field | Description | Unit |
|---|---|---|
| `T` | Command identifier | — |
| `X` | Linear velocity | m/s |
| `Z` | Angular velocity | rad/s |

Example stop command:

```json
{"T":13,"X":0.0,"Z":0.0}
```

Use this command as the primary interface for ROS2 velocity control.

The Robot Core converts validated ROS2 velocity commands into this firmware command.

### 5.2. Independent Wheel Speed Control

Command ID: `1`

Purpose:

Controls the left and right wheel groups independently.

```json
{"T":1,"L":0.5,"R":0.5}
```

| Field | Description |
|---|---|
| `L` | Left wheel group target speed |
| `R` | Right wheel group target speed |

The Robot Core must validate speed units and limits against the active firmware implementation.

### 5.3. Direct PWM Control

Command ID: `11`

```json
{"T":11,"L":164,"R":164}
```

This command directly controls motor PWM.

The documented PWM input range is approximately -255 to 255.

Direct PWM control must be restricted to controlled diagnostics and hardware testing.

Do not expose unrestricted PWM control to AI agents.

## 6. Emergency Stop and Motion Safety

### 6.1. Emergency Stop

Command ID: `0`

```json
{"T":0}
```

Purpose:

Triggers the firmware emergency stop mechanism.

The Robot Core must provide an independent emergency stop interface.

Emergency stop commands must have higher priority than normal movement commands.

### 6.2. Emergency Stop Reset

Command ID: `999`

```json
{"T":999}
```

This command resets the firmware emergency state.

Do not automatically reset emergency stop conditions.

Reset operations must require an explicit and validated recovery procedure.

### 6.3. Motion Watchdog

Implement an independent Robot Core command watchdog.

Default project requirement:

- Watchdog timeout: 400 ms.
- Stop movement when valid velocity commands become stale.
- Reject movement while safety conditions are active.
- Do not automatically resume previous movement after recovery.

The Robot Core watchdog is a project-level safety mechanism.

Do not assume the manufacturer firmware heartbeat has identical timing or behavior.

## 7. Pan-Tilt Gimbal Protocol

### 7.1. Position Control

Command ID: `133`

```json
{"T":133,"X":45,"Y":45,"SPD":0,"ACC":0}
```

| Field | Description |
|---|---|
| `X` | Pan target position |
| `Y` | Tilt target position |
| `SPD` | Servo movement speed |
| `ACC` | Servo acceleration parameter |

Example neutral position:

```json
{"T":133,"X":0,"Y":0,"SPD":10,"ACC":0}
```

The manufacturer Raspberry Pi implementation documents the following operational angle ranges:

| Axis | Reference range |
|---|---|
| Pan (`X`) | -180° to 180° |
| Tilt (`Y`) | -30° to 90° |

Validate physical limits against the installed hardware before enabling autonomous control.

Do not assume that commanded gimbal positions are measured positions.

If reliable position feedback is unavailable, represent gimbal state as estimated or commanded state.

### 7.2. Gimbal Stop

Command ID: `135`

```json
{"T":135}
```

Stops gimbal movement.

### 7.3. Gimbal Stabilization

Command ID: `137`

Enable:

```json
{"T":137,"s":1,"y":0}
```

Disable:

```json
{"T":137,"s":0,"y":0}
```

Gimbal stabilization must remain configurable and disabled by default until validated.

## 8. LED Control Protocol

Command ID: `132`

```json
{"T":132,"IO4":255,"IO5":255}
```

| Field | Description |
|---|---|
| `IO4` | First LED PWM channel |
| `IO5` | Second LED PWM channel |

PWM range:

- Minimum: `0`
- Maximum: `255`

Turn off both channels:

```json
{"T":132,"IO4":0,"IO5":0}
```

The Robot Core should expose semantic LED controls instead of requiring upper-level services to construct raw firmware commands.

## 9. Telemetry and Feedback Protocol

### 9.1. Request Base Feedback

Command ID: `130`

```json
{"T":130}
```

Requests a single base telemetry message.

### 9.2. Continuous Base Feedback

Command ID: `131`

Enable:

```json
{"T":131,"cmd":1}
```

Disable:

```json
{"T":131,"cmd":0}
```

The Robot Core may enable continuous feedback during initialization.

Feedback frequency must be configurable and verified against actual serial bandwidth and firmware behavior.

### 9.3. Base Telemetry Structure

Feedback type: `1001`

Example:

```json
{
  "T": 1001,
  "L": 0.0,
  "R": 0.0,
  "gx": 0,
  "gy": 0,
  "gz": 0,
  "ax": 0,
  "ay": 0,
  "az": 0,
  "mx": 0,
  "my": 0,
  "mz": 0,
  "odl": 0,
  "odr": 0,
  "v": 11.0
}
```

| Field | Description |
|---|---|
| `T` | Feedback type |
| `L` | Left wheel group speed |
| `R` | Right wheel group speed |
| `gx`, `gy`, `gz` | Gyroscope measurements |
| `ax`, `ay`, `az` | Accelerometer measurements |
| `mx`, `my`, `mz` | Magnetometer measurements |
| `odl` | Left encoder odometry value |
| `odr` | Right encoder odometry value |
| `v` | Battery voltage |

The exact encoder units, scaling factors, IMU units, coordinate conventions, and update frequencies must be verified against the firmware implementation and physical hardware.

Do not assume raw IMU measurements are already in ROS2 SI units.

### 9.4. IMU Feedback

Feedback type: `1002`

```json
{
  "T": 1002,
  "gx": 0,
  "gy": 0,
  "gz": 0,
  "ax": 0,
  "ay": 0,
  "az": 0,
  "mx": 0,
  "my": 0,
  "mz": 0
}
```

Convert and validate firmware measurements before publishing ROS2 IMU messages.

## 10. Battery Monitoring

Battery voltage is received through the `v` field in base telemetry.

The Robot Core is responsible for:

- Battery voltage monitoring.
- Low-voltage detection.
- Telemetry freshness validation.
- Battery warning publication.
- Motion safety enforcement.

Project safety configuration:

| Parameter | Default value |
|---|---|
| Low-voltage threshold | 9.6 V |
| Low-voltage confirmation duration | 5 seconds |

The low-voltage threshold is a configurable project requirement, not a verified manufacturer specification.

Verify it against the actual battery chemistry, cell configuration, and discharge characteristics before autonomous operation.

## 11. Audio Hardware Reference

Audio hardware is controlled directly by the Raspberry Pi.

Audio does not pass through the ESP32 UART protocol.

Use the manufacturer's `audio_ctrl.py` and `asound.conf` only as implementation references.

The custom AI Gateway is responsible for:

- Microphone capture.
- Speaker playback.
- Audio stream management.
- Audio buffering.
- gRPC audio transmission.

Use ALSA-compatible audio interfaces.

Audio device identifiers, sample rates, channel counts, and buffer sizes must be configurable.

Do not assume the manufacturer audio device configuration matches the custom Ubuntu environment.

## 12. Firmware Configuration and Restricted Commands

The firmware supports additional command categories beyond the normal production control interface.

Examples include:

- Motor PID configuration.
- IMU calibration.
- Servo configuration.
- Firmware restart.
- Emergency state reset.
- Robot type configuration.
- File system operations.
- Wi-Fi configuration.
- ESP-NOW communication.
- Mission programming.

Do not expose unrestricted access to these commands through ROS2 topics or AI tools.

Hardware configuration and calibration operations must be explicitly authorized and validated.

## 13. Robot Core Implementation Requirements

Implement the UART integration using C++17.

Separate the implementation into clear responsibilities:

- Serial transport.
- JSON serialization.
- JSON deserialization.
- Command validation.
- Telemetry parsing.
- Hardware abstraction.
- Safety management.
- ROS2 interface.

Do not distribute raw JSON construction across unrelated ROS2 nodes.

Keep firmware-specific field names and command identifiers inside the hardware abstraction layer.

Upper-level ROS2 components should operate on typed messages and semantic commands.

## 14. Error Handling and Recovery

The Robot Core must handle:

- UART disconnection.
- Serial device unavailability.
- Malformed JSON.
- Incomplete messages.
- Unsupported feedback types.
- Invalid telemetry values.
- Stale telemetry.
- Unexpected firmware restart.
- Command transmission failures.

When hardware communication is lost:

- Enter a safe state.
- Inhibit new movement commands.
- Report the hardware connection status.
- Attempt bounded reconnection.
- Require fresh telemetry before restoring normal operation.

Do not assume that sending a serial command guarantees its execution.

Do not automatically replay movement commands after reconnection.

## 15. Protocol Compatibility

The ESP32 firmware is an external hardware dependency.

Before changing firmware versions, verify:

- Command identifiers.
- Required JSON fields.
- Feedback structures.
- Measurement units.
- Motor control behavior.
- Emergency stop behavior.
- Heartbeat behavior.
- Gimbal limits.
- Robot and module configuration.

Record the verified firmware version or Git commit hash in the project configuration.

Do not assume that the current GitHub `main` branch exactly matches the firmware installed on the physical robot.

## 16. Development and Testing

Maintain protocol tests using recorded and synthetic UART messages.

Test at minimum:

- JSON command serialization.
- Telemetry deserialization.
- Newline framing.
- Partial serial messages.
- Multiple messages in one buffer.
- Invalid JSON.
- Unknown feedback types.
- Missing telemetry fields.
- Watchdog timeout.
- Battery protection.
- Emergency stop behavior.
- Serial reconnection.

Use a simulated serial interface or pseudo-terminal for software tests.

Physical motor and gimbal tests must be performed in a controlled environment.

## 17. Source of Truth

Use the following source priority when resolving protocol behavior:

1. The manufacturer Raspberry Pi reference implementation.
2. This protocol document.
3. Assumptions or undocumented behavior.

When sources disagree, inspect the active firmware implementation and verify behavior before updating this document.

Do not invent command identifiers, telemetry fields, units, or hardware behavior.
