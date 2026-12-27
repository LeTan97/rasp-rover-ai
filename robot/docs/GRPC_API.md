# gRPC API Specification

## 1. Purpose

This document defines the gRPC communication protocol between:

- Raspberry Pi robot software.
- The Robot AI Gateway.
- The remote AI Server running on a PC or Cloud.

The protocol supports:

- Camera image streaming.
- Microphone audio streaming.
- Speaker audio playback.
- Robot telemetry streaming.
- AI responses and events.
- Robot action requests.
- Command execution status.
- Connection management and recovery.

The protocol uses Protocol Buffers (Protobuf) and gRPC.

The AI Gateway is the communication coordinator between robot-side services and the remote AI Server.

## 2. Architecture Decisions

### 2.1. Communication Topology

The system contains **four robot-side containers** and one external AI Server. The LiDAR container is an independent onboard service; it is not an additional Gateway gRPC endpoint by default.

| Component | Role | gRPC Role |
|---|---|---|
| `rasprover_core` | Hardware control and safety | gRPC server |
| `rasprover_vision` | Camera capture and image publication | gRPC server |
| `rasprover_lidar` | D500 scan acquisition, ROS 2 `/scan` and diagnostics | No Gateway gRPC endpoint by default |
| `rasprover_ai_gateway` | Audio I/O and communication coordinator | gRPC client |
| AI Server | AI processing and agent orchestration | gRPC server |

The Gateway connects to three logical services:

1. Vision Image Service.
2. Core Robot Service.
3. Remote AI Service.

No additional ROS 2 bridge container is required. Core owns the onboard Expressive Behavior Controller and Behavior Arbiter; AI Gateway owns audio and future ReSpeaker DoA/VAD acquisition. The AI Server sends only high-level expression intent.

### 2.2. Image Flow

The image pipeline is:

```text
USB Camera
    |
    v
rasprover_vision
    |
    v
ROS 2 Camera Node
    |
    v
Image Processing
    |
    v
JPEG Encoding
    |
    v
Vision gRPC Image Service
    |
    v
rasprover_ai_gateway
    |
    v
AI Server
```

Vision owns camera access and image acquisition.

Vision publishes images through ROS 2 and exposes a gRPC streaming interface for the Gateway.

The Gateway must not access the camera device directly.

JPEG encoding should happen once in Vision. The Gateway forwards the encoded payload without unnecessary decoding and re-encoding.

### 2.3. Audio Flow

Microphone input:

```text
Microphone
    |
    v
AI Gateway Audio Capture
    |
    v
Audio Encoding / Chunking
    |
    v
AI Server gRPC Stream
    |
    v
Speech Recognition / AI Processing
```

Speaker output:

```text
AI Server
    |
    v
AI Response / TTS Audio
    |
    v
AI Gateway
    |
    v
Audio Playback Buffer
    |
    v
Speaker
```

The AI Gateway exclusively owns the currently installed onboard microphone and speaker. A future ReSpeaker XVF3800 adapter also belongs here. The current onboard microphone has no verified DoA output. Future ReSpeaker DoA/VAD data would be a timestamped directional cue, not verified speaker identity or position; no new external gRPC service is required by default.

### 2.4. Robot Command Flow

```text
AI Agent
    |
    v
AI Server
    |
    v
AI Gateway
    |
    v
Core gRPC Service
    |
    v
Core Command Validation
    |
    v
Safety Controller
    |
    v
ROS 2
    |
    v
ESP32 UART
    |
    v
Motors / Gimbal / Lights
```

The AI Server must never communicate directly with the ESP32.

The AI Gateway must never access UART directly.

All physical actions must pass through Core validation and local safety checks. Expressive LED patterns and pan-tilt gestures are executed by the Core Expressive Behavior Controller through existing validated LED/gimbal interfaces; neither AI Server nor Gateway may send raw PWM or UART commands.

## 3. Network and Endpoints

The following ports are proposed defaults and must be configurable.

| Service | Default Port | Protocol |
|---|---:|---|
| Core Robot Service | `50051` | gRPC |
| Vision Image Service | `50052` | gRPC |
| AI Server | `50061` | gRPC |

Suggested configuration:

### AI Gateway

```env
CORE_GRPC_HOST=rasprover_core
CORE_GRPC_PORT=50051

VISION_GRPC_HOST=rasprover_vision
VISION_GRPC_PORT=50052

AI_SERVER_HOST=<AI_SERVER_HOST>
AI_SERVER_PORT=50061
```

### Network Requirements

- Core and Vision must be reachable from AI Gateway.
- AI Gateway must be able to reach the AI Server.
- AI Server does not need direct access to Core or Vision.
- No public exposure of Core or Vision gRPC ports is required.
- The robot-side gRPC services should remain on the private robot network.

For local Docker communication, use service names when containers share a Docker network.

For the AI Server connection, use a configurable LAN address, DNS name, or Cloud endpoint.

## 4. Protocol Conventions

### 4.1. Serialization

All RPC messages use Protocol Buffers version 3.

Package name:

```protobuf
package rasprover.v1;
```

Language conventions:

- C++17 for Core and Vision.
- Python 3.12 for AI Gateway.
- Protobuf-generated code shared across services.

Proto files must be version-controlled and generated during the appropriate build process.

### 4.2. Timestamp

All timestamps use:

```protobuf
google.protobuf.Timestamp
```

Timestamps should be UTC.

### 4.3. Identifiers

| Field | Purpose |
|---|---|
| `robot_id` | Stable robot identifier |
| `session_id` | AI interaction session identifier |
| `command_id` | Unique physical command identifier |
| `message_id` | Unique message identifier |
| `sequence_number` | Monotonically increasing stream sequence |
| `trace_id` | Cross-service request tracing |

IDs must be generated by the originating service and preserved when forwarding messages.

### 4.4. Units

Use SI units unless explicitly documented otherwise.

| Measurement | Unit |
|---|---|
| Linear velocity | m/s |
| Angular velocity | rad/s |
| Distance | m |
| Angle | rad |
| Battery voltage | V |
| Temperature | °C |
| Duration | ms |
| Audio sample rate | samples/s |

Camera dimensions are measured in pixels.

## 5. Protobuf Directory Structure

Recommended structure:

```text
robot/
└── proto/
    └── rasprover/
        └── v1/
            ├── common.proto
            ├── media.proto
            ├── robot.proto
            ├── expression.proto
            ├── audio_perception.proto
            └── ai_session.proto
```

The same protocol definitions must be used by the robot-side services and AI Server.

Generated code should not be manually edited.

## 6. Common Message Definitions

File: `common.proto`

```protobuf
syntax = "proto3";

package rasprover.v1;

import "google/protobuf/timestamp.proto";

message Header {
  string robot_id = 1;
  string session_id = 2;
  string message_id = 3;

  uint64 sequence_number = 4;

  google.protobuf.Timestamp timestamp = 5;

  string trace_id = 6;
}

enum Status {
  STATUS_UNSPECIFIED = 0;
  STATUS_OK = 1;
  STATUS_ACCEPTED = 2;
  STATUS_REJECTED = 3;
  STATUS_BUSY = 4;
  STATUS_UNAVAILABLE = 5;
  STATUS_ERROR = 6;
}
```

## 7. Media Protocol

File: `media.proto`

### 7.1. Image Messages

Vision sends JPEG-encoded frames to AI Gateway.

```protobuf
syntax = "proto3";

package rasprover.v1;

import "rasprover/v1/common.proto";

message ImageFrame {
  Header header = 1;

  uint32 width = 2;
  uint32 height = 3;

  string encoding = 4;

  bytes data = 5;

  uint32 jpeg_quality = 6;

  uint64 capture_timestamp_ns = 7;
}
```

Requirements:

- `encoding` should be `jpeg`.
- `data` contains the complete JPEG payload.
- `width` and `height` describe the encoded image dimensions.
- Sequence numbers must increase for each published frame.
- Capture timestamps should be assigned as close to camera acquisition as practical.

### 7.2. Image Stream Control

```protobuf
message ImageStreamRequest {
  string robot_id = 1;

  uint32 target_fps = 2;

  uint32 max_width = 3;
  uint32 max_height = 4;

  uint32 jpeg_quality = 5;

  bool include_metadata = 6;
}

message ImageStreamStatus {
  Status status = 1;

  string message = 2;

  uint32 actual_fps = 3;

  uint64 frames_sent = 4;
}
```

### 7.3. Vision Service

```protobuf
service VisionService {
  rpc StreamImages(ImageStreamRequest)
      returns (stream ImageFrame);

  rpc GetStreamStatus(ImageStreamRequest)
      returns (ImageStreamStatus);
}
```

The Gateway opens `StreamImages` and receives frames continuously.

The requested FPS and image dimensions are upper limits, not guarantees.

Vision may reduce the output rate or resolution when resources are constrained.

The implementation must avoid unlimited frame queues.

For real-time vision, stale frames should be dropped rather than accumulated.

## 8. Audio Protocol

Audio capture and playback are owned by AI Gateway.

### 8.1. Audio Format

Initial recommended audio configuration:

| Parameter | Default |
|---|---|
| Encoding | PCM signed 16-bit little-endian |
| Sample rate | 16000 Hz |
| Channels | 1 |
| Chunk duration | 20 ms |
| Samples per chunk | 320 |
| Bytes per chunk | 640 |

These values are initial defaults and must be configurable.

A 20 ms mono PCM16 chunk at 16 kHz contains:

```text
16000 samples/s × 0.020 s × 2 bytes
= 640 bytes
```

The protocol must explicitly describe the audio format.

The receiver must not infer sample rate or channel count.

### 8.2. Audio Messages

```protobuf
message AudioFormat {
  string encoding = 1;

  uint32 sample_rate_hz = 2;
  uint32 channels = 3;
  uint32 bits_per_sample = 4;

  uint32 chunk_duration_ms = 5;
}

message AudioChunk {
  Header header = 1;

  AudioFormat format = 2;

  bytes data = 3;

  uint64 sample_index = 4;

  bool end_of_stream = 5;
}
```

`sample_index` represents the starting sample index of the chunk within its audio stream.

The sequence number must increase monotonically.

### 8.3. Audio Input Control

```protobuf
message AudioInputControl {
  bool enabled = 1;

  AudioFormat format = 2;

  bool voice_activity_detection = 3;
}
```

### 8.4. Audio Output Control

```protobuf
message AudioOutputControl {
  bool enabled = 1;

  uint32 playback_buffer_ms = 2;

  float volume = 3;
}
```

Volume must be clamped to the supported range by the Gateway.

### 8.5. Audio Playback Events

```protobuf
message AudioPlaybackStatus {
  string playback_id = 1;

  Status status = 2;

  string message = 3;

  uint64 samples_played = 4;
}
```

The Gateway should support interruption of current playback when a new response explicitly requests interruption.

Playback must use bounded buffers.

If the buffer becomes full, the Gateway must apply backpressure or a documented drop policy.

## 9. Robot Telemetry Protocol

File: `robot.proto`

### 9.1. Robot State

```protobuf
message RobotTelemetry {
  Header header = 1;

  double linear_velocity_mps = 2;
  double angular_velocity_radps = 3;

  double odom_x_m = 4;
  double odom_y_m = 5;
  double odom_yaw_rad = 6;

  double battery_voltage_v = 7;
  double battery_percentage = 8;

  bool is_moving = 9;
  bool emergency_stop = 10;

  string system_state = 11;
}
```

Additional sensor fields may be added in later protocol versions.

Telemetry should be generated from Core's ROS 2 state.

Do not use uncalibrated encoder or IMU values as physical measurements.

### 9.2. Telemetry Stream

```protobuf
message TelemetryRequest {
  string robot_id = 1;

  uint32 requested_rate_hz = 2;
}

service RobotService {
  rpc StreamTelemetry(TelemetryRequest)
      returns (stream RobotTelemetry);
}
```

Telemetry rates must be configurable.

The implementation must not publish unnecessary high-frequency telemetry over the remote AI connection.

Core may publish high-frequency ROS 2 data locally while Gateway receives a lower-rate telemetry stream.

## 10. Robot Command Protocol

### 10.1. Supported Command Types

The existing command envelope specifies:

- Velocity control.
- Stop.
- Gimbal control.
- Light control.

Navigation goals and autonomous route planning should be added as separate capabilities after the basic control interface is validated.

### 10.2. Velocity Command

```protobuf
message VelocityCommand {
  double linear_x_mps = 1;
  double angular_z_radps = 2;

  uint32 duration_ms = 3;
}
```

`duration_ms` defines the maximum requested action duration.

Core must clamp velocity and duration to configured safety limits.

The robot must not continue moving indefinitely if the command source disconnects.

### 10.3. Stop Command

```protobuf
message StopCommand {
  bool immediate = 1;
}
```

A stop command must be handled with higher priority than normal motion commands.

The local safety controller remains authoritative.

### 10.4. Gimbal Command

```protobuf
message GimbalCommand {
  double pan_deg = 1;
  double tilt_deg = 2;

  uint32 speed = 3;
  uint32 acceleration = 4;
}
```

Core must validate gimbal limits against the configured hardware limits. The existing gRPC fields use degrees while ROS `GimbalCmd` units must be explicitly verified; perform a documented conversion at the Core boundary, never assume the firmware uses degrees.

The AI Server must not assume that the mechanical range is identical across hardware revisions.

### 10.5. Light Command

```protobuf
message LightCommand {
  uint32 io4_value = 1;
  uint32 io5_value = 2;
}
```

Values must be clamped to the supported firmware range. Do not assume `io4_value`/`io5_value` support continuous PWM dimming without firmware and wiring validation.

The current hardware baseline identifies IO5 as connected to a physical robot light.

The exact physical mapping of IO4 must be verified before exposing it as a user-facing feature.

### 10.6. Robot Command Envelope

```protobuf
message RobotCommand {
  Header header = 1;

  string command_id = 2;

  uint32 timeout_ms = 3;

  oneof command {
    VelocityCommand velocity = 10;
    StopCommand stop = 11;
    GimbalCommand gimbal = 12;
    LightCommand light = 13;
  }
}
```

`command_id` must be unique.

`timeout_ms` defines the maximum time allowed for Core to accept the command after its creation.

Commands received after expiration must be rejected.

A command must not be executed more than once due to network retries.

### 10.7. Command Result

```protobuf
enum CommandState {
  COMMAND_STATE_UNSPECIFIED = 0;
  COMMAND_STATE_ACCEPTED = 1;
  COMMAND_STATE_EXECUTING = 2;
  COMMAND_STATE_COMPLETED = 3;
  COMMAND_STATE_REJECTED = 4;
  COMMAND_STATE_FAILED = 5;
  COMMAND_STATE_CANCELLED = 6;
  COMMAND_STATE_EXPIRED = 7;
}

message CommandResult {
  string command_id = 1;

  CommandState state = 2;

  string message = 3;

  google.protobuf.Timestamp timestamp = 4;
}
```

### 10.8. Command RPC

```protobuf
message CommandRequest {
  RobotCommand command = 1;
}

message CommandResponse {
  Status status = 1;

  CommandResult result = 2;
}

service RobotCommandService {
  rpc SubmitCommand(CommandRequest)
      returns (CommandResponse);

  rpc GetCommandStatus(CommandStatusRequest)
      returns (CommandResult);

  rpc CancelCommand(CommandStatusRequest)
      returns (CommandResult);
}

message CommandStatusRequest {
  string robot_id = 1;

  string command_id = 2;
}
```

Core must return an immediate acceptance or rejection response.

Acceptance does not mean physical execution has completed.

The final execution state must be reported separately.

## 10A. Expression and Audio Perception Protocol (API v1 Design)

**Status:** This is the initial `rasprover.v1` design specification. The user confirms `robot/proto/` currently contains no files. The declarations below are the intended schema to create, **not deployed code**. ReSpeaker XVF3800 is future hardware and is **not installed**. Current audio input uses the existing onboard microphone via AI Gateway. DoA must be reported unavailable until a supported direction sensor is installed, configured and calibrated.

### 10A.1. File Ownership and Routing

- `expression.proto`: high-level expression intent, cancellation, and execution result, imported by `robot.proto` and `ai_session.proto`.
- `audio_perception.proto`: optional voice-direction observation, imported by `ai_session.proto` only if external AI context needs it; a local Gateway-to-Core transport must be selected and documented before implementation.
- AI Server sends **expression intents**, not raw LED PWM, gimbal angles or ESP32 JSON. AI Gateway forwards intents. Core hosts Expressive Behavior Controller and Behavior Arbiter, performs validation, and alone executes via approved ROS safety paths and UART bridge.
- AI Gateway exclusively owns the current onboard ALSA microphone and speaker. Do not require ReSpeaker, DoA, beamforming, a new container or a new ROS dependency to operate API v1.

### 10A.2. `expression.proto` (Proposed v1 Schema)

```proto
syntax = "proto3";
package rasprover.v1;

import "google/protobuf/timestamp.proto";
import "rasprover/v1/common.proto";

enum ExpressionKind {
  EXPRESSION_KIND_UNSPECIFIED = 0;
  EXPRESSION_IDLE = 1;
  EXPRESSION_LISTEN = 2;
  EXPRESSION_THINK = 3;
  EXPRESSION_SPEAK = 4;
  EXPRESSION_ACKNOWLEDGE = 5;
  EXPRESSION_NOD = 6;
  EXPRESSION_LOOK_AT_SPEAKER = 7;
  EXPRESSION_RETURN_NEUTRAL = 8;
}

message ExpressionIntent {
  Header header = 1;
  string intent_id = 2;
  ExpressionKind kind = 3;
  float intensity = 4; // normalized [0,1], not PWM/servo value
  google.protobuf.Timestamp expires_at = 5;
  string target_event_id = 6; // optional direction event reference
}

message ExpressionCancel {
  Header header = 1;
  string intent_id = 2;
  string reason = 3;
}

enum ExpressionState {
  EXPRESSION_STATE_UNSPECIFIED = 0;
  EXPRESSION_STATE_ACCEPTED = 1;
  EXPRESSION_STATE_EXECUTING = 2;
  EXPRESSION_STATE_COMPLETED = 3;
  EXPRESSION_STATE_REJECTED = 4;
  EXPRESSION_STATE_FAILED = 5;
  EXPRESSION_STATE_CANCELLED = 6;
  EXPRESSION_STATE_EXPIRED = 7;
}

message ExpressionResult {
  Header header = 1;
  string intent_id = 2;
  ExpressionState state = 3;
  string reason = 4;
}
```

`ExpressionState` is defined locally in `expression.proto` to avoid circular imports with `robot.proto`. Keep state mapping to `CommandState` explicit in Core.

- `EXPRESSION_LOOK_AT_SPEAKER` is a defined intent but must be rejected as unavailable while DoA is absent; no fake direction is permitted.
- Other gestures and LED patterns are enabled only after hardware capability checks and explicit physical-test approval. `intensity` is advisory and must be clamped by Core.
- Core rejects unknown, stale, unauthorized, duplicate or conflicting intents. `intent_id` provides idempotency; acceptance is not completion. Cancellation and priority preemption must be supported.

### 10A.3. `audio_perception.proto` (Optional v1 Schema)

```proto
syntax = "proto3";
package rasprover.v1;

import "google/protobuf/timestamp.proto";
import "rasprover/v1/common.proto";

message VoiceDirectionEvent {
  Header header = 1;
  string event_id = 2;
  float azimuth_deg = 3; // calibrated microphone-frame azimuth
  bool speech_active = 4;
  bool valid = 5;
  google.protobuf.Timestamp valid_until = 6;
  string frame_id = 7;
  string calibration_id = 8;
}
```

- This message is **optional in API v1**. It is not emitted by the current onboard microphone, which supplies audio but no verified DoA. The existing `AudioChunk`/`AudioFormat` stream remains the baseline.
- Onboard VAD from AI Server/voice processing is distinct from hardware DoA. Do not invent `azimuth_deg=0` as a placeholder; absence means unavailable.
- Future ReSpeaker integration must verify device variant, firmware mode, USB permissions, timestamping, zero-angle, handedness and transform. DoA is an azimuth cue, not speaker identity, range, elevation or confirmed person position.
- Gateway and Core must reject stale/ambiguous directions and suppress tracking of robot playback. Pan-only orientation is the initial target; no tilt inference from DoA.

### 10A.4. Required Additions to Existing v1 Messages

The following **field numbers are reserved for the new design** and must be applied to actual `.proto` files when created. They do not modify the previously documented field meanings.

```proto
// In robot.proto: extend existing RobotCommand.oneof command
// ExpressionIntent expression = 14;
// ExpressionCancel cancel_expression = 15;

// In ai_session.proto: extend existing AIMessage.oneof payload
// ExpressionIntent expression_intent = 8;
// ExpressionCancel expression_cancel = 9;
// ExpressionResult expression_result = 10;

// Optional future GatewayMessage.oneof payload:
// VoiceDirectionEvent voice_direction = 8;
```

- AI-to-Gateway `expression_intent` and `expression_cancel` are forwarded to Core using `RobotCommand` envelope with the same IDs, timeout and authorization semantics; `ExpressionResult` returns Core's final state to AI Server.
- Do not add `VoiceDirectionEvent` to active Gateway streaming until the future ReSpeaker feature is installed and explicitly enabled. Current voice capture continues with onboard microphone and existing audio messages.
- To avoid duplicate or inconsistent results, define one canonical mapping between `ExpressionResult` and existing `CommandResult`. Maintain unique IDs across reconnects and do not replay physical gestures.
- Core validates hardware state, calibrated limits, manual override, E-Stop, cooldown, expiration, and exclusive gimbal ownership. Priority: safety > manual > task-critical camera > speaker orientation > nod/expressions > idle.
- The exact Core RPC service ownership and local Gateway-to-Core voice-event route must be validated against implementation before enabling DoA; do not assume this documentation proves the service exists.

### 10A.5. Implementation and Acceptance Gates

1. Create the six files in `robot/proto/rasprover/v1/`: `common.proto`, `media.proto`, `robot.proto`, `expression.proto`, `audio_perception.proto`, `ai_session.proto`.
2. Verify imports, message field numbers, `oneof` uniqueness, state mapping and generated C++/Python bindings. The commented `oneof` additions above must be placed inside their respective messages when implementing.
3. Implement baseline onboard microphone audio, robot commands and expression routing first. No ReSpeaker dependency in initial build or startup health checks.
4. Test serialization, duplicate/expired intents, cancellation, E-Stop/manual preemption, disconnections, unavailable DoA, bounded queues and status reconciliation with mocks.
5. Hardware tests of LED dimming and pan-tilt gestures require explicit Hardware Test Mode approval; ReSpeaker tests remain deferred until installation and calibration.

## 11. AI Session Protocol

File: `ai_session.proto`

### 11.1. Purpose

The AI Server provides a single bidirectional streaming session for the Gateway.

The session carries:

- Audio input.
- Image references or image payloads.
- Robot telemetry.
- User interaction events.
- AI responses.
- TTS audio.
- Robot action requests.
- Command execution updates.

The Gateway acts as the transport endpoint.

The AI Server handles AI processing and agent orchestration.

### 11.2. Session Initialization

```protobuf
message SessionStart {
  string robot_id = 1;

  string firmware_version = 2;

  string software_version = 3;

  AudioFormat audio_format = 4;

  string preferred_language = 5;
}

message SessionStarted {
  string session_id = 1;

  Status status = 2;

  string message = 3;

  google.protobuf.Timestamp server_time = 4;
}
```

The AI Server assigns a session ID when a session is successfully created.

### 11.3. Gateway-to-AI Messages

```protobuf
message GatewayMessage {
  oneof payload {
    SessionStart session_start = 1;

    AudioChunk audio_input = 2;

    ImageFrame image_input = 3;

    RobotTelemetry telemetry = 4;

    CommandResult command_result = 5;

    AudioInputControl audio_control = 6;

    string heartbeat = 7;
  }
}
```

### 11.4. AI-to-Gateway Messages

```protobuf
message AIMessage {
  oneof payload {
    SessionStarted session_started = 1;

    AudioChunk audio_output = 2;

    RobotCommand robot_command = 3;

    CommandResult command_update = 4;

    AudioPlaybackControl playback_control = 5;

    AITextResponse text_response = 6;

    ServerEvent server_event = 7;
  }
}

message AITextResponse {
  string response_id = 1;

  string text = 2;

  string language = 3;

  bool final = 4;
}

message AudioPlaybackControl {
  string playback_id = 1;

  bool interrupt_current = 2;

  bool end_playback = 3;
}

message ServerEvent {
  string event_type = 1;

  string message = 2;
}
```

### 11.5. AI Session Service

```protobuf
service AISessionService {
  rpc Connect(stream GatewayMessage)
      returns (stream AIMessage);
}
```

The Gateway maintains one active session per robot unless multiple sessions are explicitly supported by a later design.

The session should remain open during active interaction.

The AI Server may send multiple response messages for one user interaction.

Audio chunks must preserve their ordering.

Image and telemetry events may be interleaved with audio messages.

## 12. Image Delivery Strategy

The default implementation uses Vision's gRPC streaming service.

Gateway subscribes to the image stream and forwards selected frames to the AI Server session.

The Gateway must not blindly forward every camera frame if the AI Server cannot process them at the same rate.

Recommended initial camera configuration:

| Parameter | Initial Value |
|---|---:|
| Resolution | 640 × 480 |
| Capture FPS | 20 |
| JPEG Quality | 80 |
| AI forwarding FPS | Configurable |

AI forwarding rate should be independently configurable from camera capture rate.

The Gateway should support:

- Latest-frame selection.
- Bounded image queues.
- Frame dropping when overloaded.
- Frame sequence tracking.
- Reconnection to Vision.
- Image forwarding throttling.

For real-time perception, prioritize recent frames rather than preserving every frame.

If an image is used as context for a specific AI request, preserve its message ID and capture timestamp.

## 13. Audio Streaming Strategy

The Gateway captures microphone input continuously when enabled.

Audio is divided into small chunks and forwarded through the active AI session.

The AI Server may use:

- Voice activity detection.
- Streaming speech recognition.
- Conversation processing.
- Streaming text generation.
- Text-to-speech.

The Gateway must support:

- Audio stream start and stop.
- Chunk sequence tracking.
- Bounded buffering.
- Playback interruption.
- Playback completion reporting.
- Audio device error reporting.

Do not use an unbounded audio queue.

The Gateway must handle temporary AI Server disconnections without blocking microphone capture or speaker management indefinitely.

## 14. Command Execution and Safety

This section defines mandatory safety behavior.

### 14.1. Authority

Core is the final authority for physical robot actions.

The AI Server proposes actions.

The Gateway transports actions.

Core validates and executes permitted actions.

### 14.2. Command Validation

Before execution, Core must validate:

1. Command type.
2. Command ID.
3. Command expiration.
4. Velocity limits.
5. Duration limits.
6. Hardware availability.
7. Emergency stop state.
8. Current safety state.
9. Command conflicts.

Invalid commands must be rejected with an explanatory result.

### 14.3. Motion Timeout

Velocity commands must have bounded execution duration.

Core must stop or safely neutralize motion when:

- The requested duration expires.
- The local command watchdog expires.
- An emergency stop is activated.
- Hardware communication becomes invalid.
- A critical safety condition occurs.

The local watchdog must not depend on the AI Server or Cloud connection.

### 14.4. Command Idempotency

Every physical command must have a unique `command_id`.

Core must maintain a bounded record of recently processed command IDs.

If a duplicate command is received:

- Do not execute it again.
- Return the known command status if available.

The Gateway must not automatically replay physical commands after reconnecting.

If the execution status of a command is unknown, the Gateway must query Core using the original command ID.

If Core cannot confirm the status, the Gateway must report the result as unknown rather than assuming success.

### 14.5. Emergency Stop

Emergency stop must be handled locally by Core.

It must not require an active AI session.

An AI-generated stop request is permitted, but the local emergency stop mechanism must have higher priority.

## 15. Connection Management

### 15.1. Reconnection

The Gateway must independently manage connections to:

- Core.
- Vision.
- AI Server.

A failure in one service must not unnecessarily terminate the other connections.

Recommended behavior:

| Failure | Expected Behavior |
|---|---|
| Core disconnected | Stop issuing physical commands and report robot control unavailable |
| Vision disconnected | Continue audio interaction if possible |
| AI Server disconnected | Keep local audio device handling operational; do not issue new AI actions |
| Microphone failure | Report audio input unavailable |
| Speaker failure | Report audio output unavailable |

### 15.2. Retry Policy

Use exponential backoff with jitter.

Initial suggested configuration:

```text
Initial delay: 500 ms
Maximum delay: 30 seconds
Multiplier: 2
Jitter: enabled
```

Retries must not cause duplicate physical actions.

### 15.3. Heartbeat

The Gateway and AI Server should exchange application-level heartbeats.

Heartbeats are used for connection health monitoring.

They are not a replacement for Core's local motion watchdog.

## 16. Security

### 16.1. Robot LAN

Core and Vision gRPC endpoints should only be reachable from trusted robot-side services.

Do not expose them to the public Internet.

Use network restrictions and service-level authorization where practical.

### 16.2. PC or Cloud Connection

The Gateway-to-AI Server connection should use TLS.

For deployments requiring device identity, use mutual TLS.

Credentials and certificates must not be committed to Git.

### 16.3. Authorization

AI Server commands must be restricted to explicitly supported robot capabilities.

Core must validate all commands regardless of their origin.

Do not treat a valid gRPC connection as proof that a physical action is safe.

## 17. Resource and Performance Constraints

The protocol must be suitable for Raspberry Pi 5.

Requirements:

- Bounded message queues.
- Bounded audio buffers.
- Bounded image buffers.
- No unbounded stream accumulation.
- Configurable image forwarding rate.
- Configurable telemetry rate.
- No unnecessary image decoding.
- No unnecessary audio format conversions.
- Non-blocking media forwarding where practical.

Large image payloads should use appropriate gRPC message size limits.

Set explicit send and receive limits on both client and server.

The initial implementation should benchmark actual frame size, audio throughput, CPU usage and end-to-end latency before tuning these limits.

## 18. Error Handling

Use standard gRPC status codes where appropriate.

Application-level failures should also include a meaningful message and status.

Examples:

| Condition | Expected Result |
|---|---|
| Invalid command | `INVALID_ARGUMENT` or application-level rejection |
| Command expired | Application-level `EXPIRED` |
| Duplicate command | Return existing command status |
| Hardware unavailable | Application-level `UNAVAILABLE` |
| Unauthorized request | `PERMISSION_DENIED` |
| Missing session | `FAILED_PRECONDITION` |
| Server overloaded | `RESOURCE_EXHAUSTED` |
| Internal failure | `INTERNAL` |

Errors must not be silently ignored.

## 19. Versioning and Compatibility

The API package starts at:

`rasprover.v1`

Compatibility rules:

- Never change the meaning of an existing field number.
- Never reuse removed field numbers.
- Add new fields with new field numbers.
- Use `reserved` for removed field numbers and names.
- Add new enum values without changing existing numeric values.
- Introduce a new package version for breaking changes.

All components should log their protocol version during startup.

## 20. Implementation Order

Recommended implementation sequence:

### Phase 1: Protocol Foundation

- Create shared Protobuf definitions.
- Generate C++ and Python bindings.
- Validate serialization and deserialization.
- Implement common headers and identifiers.

### Phase 2: Core gRPC Service

- Implement Core gRPC server.
- Expose telemetry stream.
- Implement command submission.
- Implement command status query.
- Connect command execution to local safety validation.

### Phase 3: Vision gRPC Service

- Implement Vision gRPC server.
- Subscribe to the ROS 2 camera image source.
- Publish JPEG frames through gRPC.
- Implement frame throttling and bounded queues.

### Phase 4: AI Gateway

- Implement Core gRPC client.
- Implement Vision gRPC client.
- Implement audio capture and playback.
- Implement AI session client.
- Forward image, audio and telemetry data.

### Phase 5: AI Server

- Implement AI session server.
- Connect streaming audio to speech recognition.
- Connect user requests to LangGraph.
- Connect generated speech to TTS.
- Implement the robot action tool interface.
- Return command execution results to the AI session.

### Phase 6: Integration and Safety Testing

- Test camera streaming.
- Test audio streaming.
- Test network disconnection and reconnection.
- Test duplicate command handling.
- Test expired commands.
- Test emergency stop.
- Test AI Server failure during motion.
- Test bounded queue behavior under load.
- Test v1 expression intent rejection/expiry/cancellation, arbitration, no replay, and manual/E-Stop preemption.
- Verify that current onboard microphone works without ReSpeaker or DoA, and `look_at_speaker` fails as unavailable when no valid direction source exists.

## 21. Architecture Decision Summary

| Decision | Selected Approach |
|---|---|
| RPC framework | gRPC |
| Serialization | Protocol Buffers v3 |
| API namespace | `rasprover.v1` |
| Core interface | gRPC server |
| Vision interface | gRPC server |
| Gateway interface | gRPC clients |
| AI Server interface | Bidirectional gRPC streaming |
| Image source | Vision ROS 2 node |
| Image transport | JPEG over gRPC |
| Audio capture | AI Gateway |
| Audio playback | AI Gateway |
| Initial audio format | PCM16, 16 kHz, mono |
| Telemetry source | Core ROS 2 state |
| Robot command authority | Core |
| Hardware communication | Core to ESP32 UART |
| AI inference | Remote PC or Cloud |
| Local ROS dependency in Gateway | None |
| Physical command replay | Prohibited by default |
| Onboard LiDAR | Separate `rasprover_lidar` container, ROS 2 `/scan`; no Gateway gRPC endpoint by default |
| Expressive controller | Inside `rasprover_core`, behind safety and Behavior Arbiter (planned) |
| Current microphone | Onboard microphone via AI Gateway, audio streaming only; no verified DoA |
| ReSpeaker DoA/VAD | Future optional hardware; no direction events until installed and calibrated |
| Expression transport | Initial v1 design includes high-level intents; `.proto` files not yet created |

This document is the source of truth for communication contracts between robot-side services and the remote AI Server.

Any changes to message schemas, transport behavior or command semantics must be reflected here and in the shared Protobuf definitions.
