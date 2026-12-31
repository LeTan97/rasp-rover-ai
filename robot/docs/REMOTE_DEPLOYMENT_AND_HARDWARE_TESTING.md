# Remote Deployment and Hardware Testing

## 1. Purpose

This document defines how Claude Code builds, deploys, monitors, and tests RaspRover on the Raspberry Pi 5 over SSH.

The workflow supports two operating modes:

1. **Development Mode** — automated software development, deployment, and non-invasive diagnostics.
2. **Hardware Test Mode** — controlled testing of physical hardware, requiring explicit user approval before each physical operation.

The default mode is **Development Mode**.

The objective is to allow Claude Code to work independently on software while preventing unintended physical actions that could affect people, equipment, or the robot.

## 2. Operating Modes

### 2.1 Development Mode (Default)

Claude Code may perform the following operations without asking for confirmation:

- Inspect and modify project source code.
- Build Docker images for `linux/arm64`.
- Run unit tests, static analysis, and software integration tests.
- Inspect Docker image metadata and architecture.
- Transfer Docker images and deployment files to the Raspberry Pi over SSH.
- Load Docker images on the Raspberry Pi.
- Run Docker Compose configuration validation.
- Start, stop, restart, and update software containers.
- Inspect container status, logs, resource usage, and exit codes.
- Check ROS 2 node and topic availability without commanding physical movement.
- Check gRPC service availability and software health endpoints.
- Inspect device existence and permissions without opening devices for actual operation.
- Perform software-only diagnostics and configuration checks.
- Roll back to a previously deployed software image when necessary.

Development Mode does not authorize physical hardware operations.

### 2.2 Hardware Test Mode

Hardware Test Mode is used when validating actual hardware behavior.

Claude Code may automatically:

- Prepare test scripts and configurations.
- Check whether hardware devices are detected.
- Check device permissions and connection status.
- Inspect relevant ROS 2 nodes, topics, and service availability.
- Read existing logs and telemetry that are already being published.
- Validate test parameters and safety constraints.
- Explain the proposed test and its expected effects.

However, Claude Code MUST obtain explicit user approval before initiating any physical hardware operation.

Examples requiring approval:

| Hardware | Operations requiring approval |
|---|---|
| Camera | Capturing frames, recording video, or streaming camera content |
| Microphone | Recording audio or transmitting microphone data |
| Speaker | Playing audio or generating audible test signals |
| Gimbal | Moving, rotating, or changing its position |
| LED / Lights | Turning lights on or off, changing brightness |
| Motors | Moving the robot, changing wheel speed, or testing motor control |
| Other actuators | Any operation that physically changes hardware state |

Reading already-available telemetry or checking whether a device exists does not itself authorize activating that device.

## 3. Approval Policy

### 3.1 Explicit Approval Is Required

Before every physical hardware operation, Claude Code must:

1. Describe the exact operation.
2. Identify the hardware device.
3. Specify the parameters, such as speed, angle, duration, or recording length.
4. Explain the expected physical effect.
5. Identify relevant risks.
6. Ask the user for explicit approval.
7. Execute only the approved operation.

A general instruction such as "test the robot" is not sufficient authorization for all hardware tests.

Approval for one operation does not authorize subsequent operations.

For example, approval to rotate the gimbal does not authorize turning on the lights or moving the motors.

### 3.2 Approval Request Format

Use a clear request similar to:

**Hardware test requiring approval**

- Device: Gimbal
- Operation: Rotate horizontally
- Parameters: X = 30 degrees, Y = 0 degrees
- Duration: One movement, then return to the original position
- Expected effect: The camera will physically rotate.
- Risk: The gimbal may contact nearby objects if obstructed.

Do you approve this specific operation?

Wait for the user's explicit approval before executing it.

### 3.3 Approval Scope

Approval applies only to:

- The specified device.
- The specified operation.
- The specified parameters.
- The specified duration or number of repetitions.

If any of these change, request approval again.

Do not treat previous approvals as permanent permissions.

### 3.4 Emergency Stop

Emergency stop is always permitted.

Claude Code may issue a stop command immediately when it detects or is informed of an unsafe robot movement.

Emergency stop must not require prior user approval.

The emergency stop mechanism must be implemented independently of the AI decision-making process and must remain available even if the AI Server is disconnected.

## 4. Deployment Architecture

The Raspberry Pi is the ARM64 runtime environment.

The development PC wsl redhat amd64 is responsible for building and preparing deployment artifacts.

Expected deployment components:

| Component | Runtime |
|---|---|
| `rasprover_ros_base` | Raspberry Pi 5, ARM64 |
| `rasprover_core` | Raspberry Pi 5, ARM64 |
| `rasprover_vision` | Raspberry Pi 5, ARM64 |
| `rasprover_ai_gateway` | Raspberry Pi 5, ARM64 |
| `rasprover_lidar` | Raspberry Pi 5, ARM64 |

The AI Server and its inference services run on the development PC or designated AI host, not on the Raspberry Pi.

Claude Code should use the existing SSH configuration and host alias. Do not hardcode SSH passwords, private keys, tokens, or other credentials in this repository.

the current SSH host alias:

`rasp`

## 5. Deployment Workflow

### 5.1 Build

Build Docker images for the Raspberry Pi architecture.

use Makefile that is located at workspace robot/Makefile
run make help to discover the current available command

```bash
cd robot && make help
```


Build shared dependencies before dependent images:

1. `rasprover_ros_base`
2. `rasprover_ros_grpc_base`
3. `rasprover_core`
4. `rasprover_vision`
5. `rasprover_lidar`
6. `rasprover_ai_gateway`

Run available software tests before deployment.

Do not deploy an image if its build or required tests fail.

### 5.2 Transfer Images

Raspberry Pi can be ssh by the following command: 
```bash
ssh rasp
```
If ssh command fails, ask the user to repair and continue working after user confirmation.

Images may be exported, compressed, transferred over SSH, and loaded on the Raspberry Pi.

Example:

```bash
docker save rasprover_core:jazzy-arm64 \
  | gzip \
  | ssh rasp 'gunzip | docker load'
```

Repeat for other images as necessary.

Use a reliable transfer method and verify that the image was loaded successfully.

### 5.3 Deploy

The deployment directory on the Raspberry Pi should be configurable.

Example:

```text
/opt/rasprover/
├── docker-compose.yml
├── .env
├── config/
├── logs/
└── scripts/
```

Do not overwrite user configuration or secrets during deployment.

Before updating containers:

1. Record the currently deployed image tags or digests.
2. Validate the new Compose configuration.
3. Preserve the previous deployment information for rollback.
4. Deploy the new images.
5. Check container startup and software health.

Example:

```bash
docker compose config
docker compose up -d
docker compose ps
```

Restart only the services that need updating whenever practical.

### 5.4 Post-deployment Verification

After deployment, Claude Code should automatically check:

- All expected containers are running.
- No container is repeatedly restarting.
- ROS 2 nodes start successfully.
- Required ROS 2 topics and services are available.
- gRPC services respond successfully.
- UART initialization succeeds without sending movement commands.
- Camera and audio devices are detected without activating capture or playback.
- Logs contain no critical startup errors.
- Resource usage is within reasonable limits.

These checks must not trigger physical movement, recording, playback, or actuator changes.

### 5.5 Rollback

If deployment fails:

1. Stop the failed deployment if necessary.
2. Restore the previous image versions.
3. Restore the previous Compose configuration if it was changed.
4. Restart the previous services.
5. Verify software health.
6. Report the failure and rollback result.

Rollback must not initiate physical hardware operations.

## 6. Hardware Testing Workflow

Hardware tests must follow this sequence:

```text
Prepare test
    |
    v
Check device availability
    |
    v
Validate parameters and safety constraints
    |
    v
Explain the proposed physical operation
    |
    v
Request explicit user approval
    |
    v
Wait for approval
    |
    v
Execute the approved operation only
    |
    v
Observe result and collect diagnostics
    |
    v
Stop or restore the device to a safe state
    |
    v
Report test results
```

If approval is denied, unavailable, or unclear, do not execute the operation.

### 6.1 Camera Tests

Automatic checks:

- Check device that was determined in docker compose file.
- Inspect device permissions.
- Check whether the camera driver is available.
- Check the Vision container status.
- Check camera configuration.

Approval required:

- Opening the camera for capture.
- Capturing images.
- Recording video.
- Streaming camera frames.

### 6.2 Audio Tests

Automatic checks:

- Check `/dev/snd`.
- Inspect ALSA devices.
- Inspect audio configuration.
- Check Gateway logs and audio service availability.

Approval required:

- Recording from the microphone.
- Transmitting microphone audio.
- Playing audio through the speaker.
- Running audio tests that produce audible output.

Specify recording duration and whether audio will be transmitted or stored before requesting approval.

### 6.3 Gimbal Tests

Automatic checks:

- Check Core service availability.
- Inspect gimbal configuration.
- Validate requested angle limits.
- Inspect existing gimbal telemetry if available.

Approval required:

- Any gimbal movement.
- Returning the gimbal to a different position.
- Repeated movement tests.

Use conservative movement parameters and respect configured mechanical limits.

### 6.4 Motor and Movement Tests

Automatic checks:

- Check ESP32 communication status.
- Check motor-control node availability.
- Inspect encoder and IMU telemetry already being published.
- Validate velocity command limits.
- Verify emergency stop availability.

Approval required:

- Sending any motor movement command.
- Changing wheel speed.
- Running encoder or odometry tests that require movement.
- Any autonomous navigation test involving physical movement.

Movement tests must use conservative speeds, a clear test area, and a defined stopping condition.

Never assume that a robot is in a safe physical environment.

### 6.5 LED Tests

Automatic checks:

- Inspect LED configuration.
- Check Core service availability.
- Validate brightness parameters.

Approval required:

- Turning lights on or off.
- Changing brightness or light patterns.

## 7. Safety Requirements

The following rules are mandatory:

1. Claude Code must never bypass the approval policy by directly executing shell commands, Python scripts, ROS 2 commands, or gRPC requests that cause physical hardware operations.
2. Approval checks must be enforced by the execution layer, not only described in prompts or Markdown instructions.
3. Hardware test scripts must default to a non-actuating or dry-run mode.
4. Movement commands must have bounded velocity and duration.
5. Movement commands must have a defined timeout and stopping behavior.
6. Emergency stop must be available independently of AI Server connectivity.
7. The Robot Core must enforce hardware safety limits even when commands originate from the AI Server.
8. Failed communication, expired commands, and invalid parameters must not cause uncontrolled motion.
9. Never automatically repeat a physical command after a timeout without first verifying whether the original command was executed.
10. Never assume a previous approval authorizes a new physical operation.

## 8. Implementation Requirements

The approval policy must be enforced technically.

Do not rely solely on Claude Code remembering the instructions in this document.

Recommended implementation:

- Separate software deployment commands from hardware test commands.
- Use a deployment script or tool wrapper for SSH and Docker operations(using Makefile of bash script).
- Use a dedicated hardware-test interface for physical operations.
- Require an explicit approval token or approval response before executing a hardware operation.
- Validate the approved operation and parameters at execution time.
- Reject hardware commands that do not have valid approval.
- Log the operation, parameters, approval, execution result, and timestamp.
- Provide a separate emergency-stop path.

Where practical, expose hardware tests through a controlled interface rather than unrestricted shell access to ROS 2 or the ESP32 UART.

Claude Code must not be able to bypass these controls simply by choosing another command execution method.

## 9. Reporting

After each deployment, provide:

- Build result.
- Image tags or digests.
- Raspberry Pi connection result.
- Deployment result.
- Container status.
- ROS 2 and gRPC health status.
- Any warnings or errors.
- Rollback result, if applicable.

After each hardware test, additionally provide:

- The approved operation.
- The parameters used.
- The execution result.
- Relevant telemetry or logs.
- Whether the device was returned to a safe state.

Clearly distinguish between:

- Software checks completed successfully.
- Hardware detected but not activated.
- Hardware operation approved and executed.
- Hardware test not performed because approval was not granted.

## 10. Claude Code Operating Rules

At the beginning of a deployment or testing task:

1. Read this document.
2. Identify the current operating mode.
3. Default to Development Mode unless the user requests hardware testing.
4. Perform all permitted software preparation automatically.
5. Request approval before each physical hardware operation.
6. Do not interpret requests to deploy, debug, or test software as permission to operate physical hardware.

The user may switch between Development Mode and Hardware Test Mode at any time.

**Default policy: Automate software work; require explicit approval for physical hardware operations.**
