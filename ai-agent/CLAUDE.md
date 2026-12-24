# CLAUDE.md — RaspRover AI Agent

## 1. Scope

This directory contains the external AI server for RaspRover.

The AI server runs on a GPU-equipped PC and provides intelligence to the onboard robot over a local network.

Its responsibilities include:

- Large language model inference.
- Vietnamese speech recognition.
- Vietnamese speech synthesis.
- Conversational orchestration.
- Multimodal perception.
- Person recognition and identity management.
- Long-term memory.
- Personality and behavior management.
- High-level robot action planning.
- Bidirectional gRPC communication with the robot.

The AI server does not directly control physical hardware.

## 2. Hardware and Resource Constraints

Target hardware:

- NVIDIA RTX 5060 Ti.
- 16 GB VRAM.

The AI services share a limited GPU memory budget.

Do not assume that all models can simultaneously consume their peak memory allocation.

Account for:

- Model weights.
- KV cache.
- CUDA runtime overhead.
- Inference buffers.
- Concurrent requests.
- Temporary tensor allocations.
- Vision models.
- Operating system and driver overhead.

Prefer predictable memory consumption over theoretical maximum model size.

GPU resource management is a system-level concern, not an individual service concern.

## 3. AI Inference Stack

### LLM Brain

- Model: Gemma-4-26B-A4B-it.
- Quantization: `UD-IQ3_XXS`.
- Engine: llama.cpp `llama-server`.
- Default port: 8080.
- Estimated model VRAM: Approximately 11.4 GB plus KV cache.
- Role: Conversational reasoning, tool selection, high-level planning, and structured responses.

Use the llama.cpp server API rather than loading the LLM directly into the Python agent process.

Validate model architecture, quantization compatibility, server build, context length, and memory usage against the installed llama.cpp version.

### Speech-to-Text

- Model: PhoWhisper-medium.
- Engine: faster-whisper.
- Precision: int8 or float16.
- Default port: 8001.
- Estimated VRAM: Approximately 1.5 GB.
- Role: Vietnamese speech transcription.

Prefer streaming or bounded-chunk processing.

Do not accumulate unbounded audio recordings.

### Text-to-Speech

- Model: VieNeu-TTS v3 Turbo.
- Interface: OpenAI-compatible speech API.
- Default port: 8002.
- Estimated VRAM: Approximately 1 GB or CPU execution.
- Role: Natural Vietnamese speech generation.

Prefer incremental speech generation and playback to reduce perceived response latency.

### Resource Policy

If the combined GPU workload exceeds the available memory:

1. Measure actual memory consumption.
2. Reduce context length or concurrent requests.
3. Evaluate lower-memory inference settings.
4. Consider moving TTS to CPU.
5. Evaluate sequential model scheduling.
6. Change model quantization only after compatibility and quality evaluation.

Do not silently replace the selected models or inference engines.

## 4. Architecture Principles

Keep inference services separate from agent orchestration.

The Python agent should call inference services through explicit interfaces.

Do not embed unrelated model-loading logic into the central agent.

Prefer lightweight, typed service clients.

Avoid introducing large agent frameworks unless they solve a demonstrated problem.

Separate the following concerns:

- Network transport.
- Session management.
- Model inference.
- Conversation state.
- Memory.
- Perception.
- Identity.
- Tool execution.
- Robot command authorization.
- Logging and observability.

## 5. Suggested Module Structure

The source layout may evolve, but preserve clear module boundaries.

```text
ai-agent/
├── CLAUDE.md
├── pyproject.toml
├── config/
├── proto/
├── src/
│   └── rasprover_ai/
│       ├── main.py
│       ├── config.py
│       ├── server/
│       │   ├── grpc_server.py
│       │   └── session.py
│       ├── agent/
│       │   ├── orchestrator.py
│       │   ├── personality.py
│       │   ├── context.py
│       │   └── tools.py
│       ├── inference/
│       │   ├── llm_client.py
│       │   ├── stt_client.py
│       │   └── tts_client.py
│       ├── perception/
│       ├── memory/
│       ├── identity/
│       ├── robot/
│       └── common/
└── tests/
```

This is a recommended structure, not a requirement to create every module immediately.

Create modules incrementally when their responsibilities become necessary.

## 6. Communication Contract

The canonical protocol is defined in:

```text
robot/proto/
```

The AI server implements the gRPC server.

The onboard AI gateway implements the gRPC client.

The service uses bidirectional streaming:

```protobuf
rpc StreamSession(stream RobotUpLink)
    returns (stream ServerDownLink);
```

### Robot Uplink

Expected payload categories:

- Audio frames.
- Video frames.
- Robot telemetry.
- Battery state.
- Odometry.
- Gimbal state.
- Optional DOA information.

### Server Downlink

Expected payload categories:

- TTS audio.
- Velocity requests.
- Gimbal commands.
- LED commands.
- E-Stop commands.

Before changing the contract:

- Inspect both server and robot implementations.
- Preserve backward compatibility where practical.
- Regenerate protobuf bindings.
- Update tests and documentation.
- Validate reconnect behavior.

## 7. gRPC Session Management

Each robot connection should have an explicit session lifecycle.

Handle:

- Connection establishment.
- Robot identification.
- Capability negotiation.
- Authentication.
- Streaming.
- Heartbeats.
- Cancellation.
- Disconnects.
- Reconnection.
- Graceful shutdown.

Use bounded queues for audio, video, telemetry, and outbound commands.

Apply backpressure when consumers cannot keep up.

Do not buffer unlimited media frames.

For video, prefer the latest available frame over processing stale frames.

For audio, preserve ordering and handle interruptions explicitly.

Do not replay stale motion commands after reconnecting.

## 8. Agent Orchestration

Use LangGraph as the primary framework for AI agent orchestration.

The agent orchestrator runs on the PC AI Server and coordinates the interaction between AI services, memory systems, and the robot through the gRPC gateway.

### 8.1. Orchestrator Responsibilities

The orchestrator is responsible for coordinating:

- Incoming audio processing.
- Speech-to-text transcription.
- Conversation state management.
- Short-term and long-term memory retrieval.
- Perception and telemetry events from the robot.
- LLM reasoning and response generation.
- Tool selection and execution.
- Text-to-speech synthesis.
- Robot action requests.
- Error handling and workflow recovery.

LangGraph manages the workflow and state transitions. Individual services remain responsible for their own processing.

### 8.2. Graph Design

Design the agent workflow using explicit, modular, and maintainable graph nodes.

Each node should have a clearly defined responsibility.

Typical graph nodes include:

- Speech recognition.
- Context preparation.
- Memory retrieval.
- Perception processing.
- LLM reasoning.
- Tool routing.
- Action validation.
- Response generation.
- Speech synthesis.
- Memory update.

Use conditional edges to route execution based on the current state and LLM decisions.

Avoid unnecessary multi-agent architectures. Prefer a single well-structured agent graph with specialized tools unless multiple agents provide a clear architectural benefit.

Do not implement the entire orchestration workflow inside a single monolithic coroutine.

### 8.3. State Management

Use a typed LangGraph state definition as the shared state between graph nodes.

The agent state may contain:

- Conversation messages.
- Session and user identifiers.
- Transcribed input.
- Retrieved memory.
- Perception context.
- Robot telemetry.
- Pending tool calls.
- Requested robot actions.
- Generated responses.
- Execution status and errors.

Keep the graph state lightweight and serializable.

Do not store large audio buffers, raw camera frames, or other binary payloads directly in the graph state.

Use explicit state transitions for long-running interactions, interruptions, and resumable workflows.

### 8.4. Memory and Persistence

Use PostgreSQL as the primary persistent storage backend.

Use the LangGraph PostgreSQL checkpointer for persistent graph checkpoints.

PostgreSQL is responsible for storing:

- Conversation history.
- Workflow checkpoints.
- Persistent agent state.
- Long-term memory.
- User preferences.

Separate temporary conversation context from persistent long-term memory.

Retrieve only relevant memory before LLM inference to minimize unnecessary context usage and GPU memory pressure.

Database credentials must be loaded from environment variables.

Do not commit credentials or sensitive user data to the repository.

### 8.5. Tool Execution

Implement external capabilities as explicit LangGraph tools.

Tools may provide access to:

- Robot telemetry.
- Camera observations.
- Gimbal control.
- Robot movement.
- Memory operations.
- Other approved external services.

Keep tools small, deterministic, and independently testable.

Validate tool arguments before execution.

Apply appropriate timeouts and handle service failures gracefully.

Do not allow arbitrary shell execution or unrestricted hardware access through agent tools.

### 8.6. Robot Action Boundaries

Separate conversational responses from physical robot action requests.

The LLM must not directly publish ROS2 messages, access UART devices, or communicate directly with the ESP32.

All physical action requests must follow this execution path:

LLM → LangGraph Tool → gRPC Gateway → Robot Core → ESP32

Validate physical action requests before forwarding them to the robot.

The Robot Core remains the final authority for hardware safety and command execution.

AI decisions must never override:

- Emergency stop mechanisms.
- Motor watchdog protection.
- Battery protection.
- Hardware command limits.
- Robot Core safety constraints.

### 8.7. Reliability and Recovery

Handle failures at the appropriate workflow boundary.

Do not restart the entire agent workflow when an individual service fails.

Use bounded retries for recoverable operations.

Support checkpoint-based recovery where appropriate.

Do not automatically replay physical robot actions after recovery unless their execution status has been verified.

Conversation processing should remain available whenever possible, even if non-essential tools or robot services are unavailable.

Keep orchestration logic independent from the implementation details of individual AI services.


## 9. Tool Execution and Physical Actions

Expose only approved high-level robot capabilities.

Examples:

- `get_robot_status`
- `stop_robot`
- `request_gimbal_position`
- `set_led_state`
- `request_follow_person`
- `request_return_to_safe_state`

Each tool must define:

- Input schema.
- Preconditions.
- Authorization requirements.
- Timeout.
- Expected response.
- Failure behavior.

Validate all tool arguments independently of the LLM.

Reject:

- Invalid numeric values.
- NaN and infinity.
- Unsupported actions.
- Unauthorized targets.
- Expired commands.
- Excessive durations.
- Commands outside configured limits.

Do not generate arbitrary shell commands, UART payloads, or low-level motor commands from LLM output.

The onboard safety node remains authoritative.

## 10. Voice Interaction

Primary language: Vietnamese.

Design the speech pipeline around low latency and natural turn-taking.

Expected flow:

```text
Robot microphone
    -> gRPC audio stream
    -> Voice activity detection
    -> PhoWhisper transcription
    -> Agent orchestration
    -> LLM response
    -> VieNeu-TTS
    -> gRPC audio stream
    -> Robot speaker
```

Requirements:

- Preserve audio ordering.
- Support cancellation and interruption.
- Handle partial utterances.
- Separate audio transport from transcription.
- Make sample rates and chunk sizes configurable.
- Avoid storing raw audio by default.
- Do not assume that an OpenAI-compatible endpoint necessarily provides true streaming audio without verifying its implementation.
- Support graceful fallback when STT or TTS is unavailable.

## 11. Vision and Perception

Vision processing is a PC-side responsibility.

Potential capabilities:

- Person detection.
- Face detection.
- Face recognition.
- Object detection.
- Person tracking.
- Scene understanding.
- Perception event generation.

Do not run expensive inference on every received frame by default.

Use configurable frame sampling and event-driven processing.

Prefer lightweight perception events over forwarding full image data to the LLM.

Example perception event:

```json
{
  "event": "person_detected",
  "track_id": "track_12",
  "identity": null,
  "confidence": 0.82,
  "timestamp": "2026-01-01T12:00:00Z"
}
```

Separate temporary tracking identifiers from persistent person identities.

Do not treat a face-recognition score as proof of identity.

Require explicit enrollment and consent before persisting biometric information.

Do not implement unrestricted surveillance or continuous personal recording.

## 12. Memory and Identity

Design the memory system as a modular, maintainable, and replaceable subsystem.

Use PostgreSQL as the primary persistence backend and integrate it with LangGraph for agent state management and memory retrieval.

The memory system must remain independent from LLM inference, speech processing, and robot hardware control.

### 12.1. Memory Architecture

Separate memory into the following categories:

- Short-term memory.
- Long-term structured memory.
- Semantic memory.
- Episodic memory.
- Identity memory.
- Agent state.

Do not treat every conversation message as permanent memory.

Store information according to its purpose, importance, ownership, and retention requirements.

### 12.2. Short-Term Memory

Short-term memory represents the current interaction and active conversation context.

It may contain:

- Recent conversation messages.
- Current user intent.
- Temporary perception context.
- Current robot telemetry.
- Pending tool calls.
- Intermediate reasoning context.
- Active interaction state.

Manage short-term workflow state through LangGraph.

Do not include unnecessary historical context in every LLM request.

Keep short-term memory lightweight to reduce inference latency, context usage, and GPU memory consumption.

### 12.3. Long-Term Structured Memory

Use long-term structured memory for explicit and persistent information.

Examples include:

- User preferences.
- Registered users.
- Relationship context.
- Important dates and events.
- Personal settings.
- Explicitly remembered facts.
- Robot configuration preferences.

Prefer structured database records for information that requires exact retrieval or modification.

Each memory record should support:

- A unique identifier.
- Data ownership.
- Creation and update timestamps.
- Source and provenance.
- Memory category.
- Retention or expiration metadata.
- Deletion and correction.

### 12.4. Semantic Memory

Semantic memory represents information that may require similarity-based retrieval.

Potential use cases include:

- Conversation summaries.
- Related past experiences.
- User interests.
- Important contextual information.
- Previously learned facts.

Use PostgreSQL with the pgvector extension if vector-based retrieval is required.

Keep the embedding model and retrieval implementation replaceable.

Do not introduce a separate vector database unless PostgreSQL and pgvector no longer satisfy the system requirements.

Semantic retrieval is optional during early development.

Start with structured storage and introduce vector search only when it provides measurable value.

### 12.5. Episodic Memory

Episodic memory represents meaningful interactions and robot experiences over time.

Examples

## 13. Personality

RaspRover should behave as a friendly, curious, concise, and helpful companion.

Personality configuration should be separate from orchestration logic.

The robot should:

- Communicate naturally in Vietnamese.
- Be honest about its limitations.
- Ask for clarification when uncertain.
- Avoid inventing memories or identities.
- Avoid excessive or repetitive speech.
- Respect user privacy.
- Avoid claiming emotions or perceptions that it cannot substantiate.

Personality must never override authorization or physical safety.

## 14. Configuration

Keep deployment configuration outside source code.

Use environment variables or validated configuration files for:

- Inference service endpoints.
- Model names.
- gRPC listening address.
- Timeouts.
- Queue sizes.
- Audio parameters.
- Video processing rates.
- Memory locations.
- GPU execution settings.
- Logging levels.

Never hardcode:

- Credentials.
- Private keys.
- Personal information.
- Machine-specific absolute paths.
- Production IP addresses.

## 15. Error Handling and Degraded Operation

AI services may fail independently.

Handle:

- LLM timeouts.
- STT failures.
- TTS failures.
- GPU out-of-memory errors.
- Invalid model responses.
- Malformed tool calls.
- gRPC disconnects.
- Database failures.
- Interrupted audio playback.

Do not crash the entire agent because one optional service is unavailable.

When an AI service is unavailable:

- Report the limitation.
- Cancel affected tasks.
- Release associated resources.
- Do not replay stale physical commands.
- Allow the onboard robot to remain in its safe state.

Use bounded retries with backoff.

Avoid infinite retry loops.

## 16. Security and Privacy

The local network must not be assumed to be trusted.

Use explicit authentication and transport protection appropriate to the deployment.

Do not expose inference endpoints publicly by default.

Do not log:

- Raw audio.
- Camera frames.
- Face embeddings.
- Credentials.
- Complete private conversations.

Treat LLM output, retrieved memory, speech transcripts, and perception data as untrusted input.

Protect the agent against prompt injection that attempts to:

- Bypass safety rules.
- Execute arbitrary code.
- Access secrets.
- Enroll identities without authorization.
- Exfiltrate personal information.
- Issue unauthorized physical actions.

## 17. Python Standards

- Use Python 3.12.
- Use type annotations.
- Prefer `asyncio` for network I/O.
- Use typed request and response models.
- Keep asynchronous boundaries explicit.
- Avoid blocking the event loop.
- Use dependency injection where it improves testability.
- Use structured logging.
- Write unit tests for orchestration and validation logic.
- Mock inference services and gRPC clients in tests.
- Do not require GPU access for ordinary unit tests.

Use a virtual environment or containerized development environment.

Do not install packages globally.

## 18. Testing Strategy

Test each layer independently:

1. Configuration validation.
2. Inference service clients.
3. gRPC message handling.
4. Session lifecycle.
5. Agent orchestration.
6. Tool argument validation.
7. Command authorization.
8. Memory retrieval.
9. Audio interruption.
10. Reconnect behavior.
11. Resource limits.
12. End-to-end integration.

Use mocks for unit tests.

Use actual model endpoints for inference integration tests.

Do not require the physical robot for tests that can be performed with simulated clients.

Measure:

- First-token latency.
- Speech transcription latency.
- Time to first audio.
- End-to-end response latency.
- GPU memory usage.
- Queue depth.
- Frame age.
- Reconnect recovery time.

Do not claim real-time performance without measurements.

## 19. Rules for Claude Code

When working in `ai-agent/`:

- Read this file and the root `CLAUDE.md`.
- Preserve the selected inference stack.
- Keep inference services separate from agent logic.
- Do not add unnecessary agent frameworks.
- Do not bypass the gRPC contract.
- Do not implement direct hardware access.
- Do not treat LLM output as trusted.
- Do not introduce persistent personal data without a defined privacy model.
- Do not silently change model names, quantization, ports, or VRAM assumptions.
- Profile before making GPU-related architectural changes.
- Report dependencies on unavailable models, services, or hardware.
- Clearly distinguish implemented features from proposed features.
