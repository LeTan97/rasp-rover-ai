# AI SERVER — CLAUDE CODE PROJECT INSTRUCTIONS

## 1. Project Overview

This repository contains the PC-side AI infrastructure for the RaspRover AI Companion.

The AI Server runs on the main PC and provides:

- LangGraph-based AI Agent orchestration.
- LLM inference.
- Speech-to-Text (STT).
- Text-to-Speech (TTS).
- Face Detection, Tracking, and Recognition.
- GPU Resource Management.
- PostgreSQL-backed application data and LangGraph checkpoint persistence.

The AI Server communicates with Raspberry Pi through the gRPC interfaces defined in the Robot repository.

## 2. Host Runtime Architecture

**IMPORTANT: AI applications do NOT run in Docker.**

Only PostgreSQL runs in Docker.

All AI services, agents, model runtimes, and the GPU Resource Manager run directly as native host applications/processes.

```text
PC AI SERVER (HOST OS)
|
+-- LangGraph AI Agent
|
+-- LLM Service
|   +-- Provider adapter: local llama.cpp/Gemma or DeepSeek API
|
+-- Voice Service
|   +-- Speech-to-Text
|   +-- Text-to-Speech
|   +-- VAD
|
+-- Face Vision Service
|   +-- Face Detection
|   +-- Face Tracking
|   +-- Face Recognition
|
+-- GPU Resource Manager
|   +-- GPU Monitoring
|   +-- Workload Scheduler
|   +-- Model Lifecycle Coordinator
|   +-- Adaptive Face Recognition Controller
|
+-- PostgreSQL (Docker)
|
+-- gRPC Client Connections
    +-- Robot Core
    +-- Robot Vision
    +-- AI Gateway
```

### Runtime Rules

- Do not create Dockerfiles for AI applications.
- Do not containerize LangGraph, LLM, Voice, Face Vision, or GPU Resource Manager.
- Do not use Docker Compose to launch AI application processes.
- Use native Python virtual environments and native executables.
- PostgreSQL is the only component managed through Docker Compose.
- AI applications must be independently startable, stoppable, and restartable.
- Use systemd on Linux or an equivalent process supervisor on other host operating systems.
- Do not assume a specific host OS unless the user confirms it. Prefer Linux-compatible implementation and document OS-specific differences.

## 3. Suggested Repository Structure

```text
ai-server/
|
+-- CLAUDE.md
+-- README.md
+-- pyproject.toml
+-- .env.example
|
+-- docker/
|   +-- postgres/
|       +-- docker-compose.yml
|       +-- init/
|
+-- config/
|   +-- app.yaml
|   +-- gpu_policy.yaml
|   +-- llm.yaml
|   +-- voice.yaml
|   +-- face_vision.yaml
|   +-- database.yaml
|
+-- src/
|   +-- rasprover/
|       +-- common/
|       |   +-- config.py
|       |   +-- logging.py
|       |   +-- grpc_clients.py
|       |   +-- health.py
|       |
|       +-- agent/
|       |   +-- graph.py
|       |   +-- state.py
|       |   +-- nodes/
|       |   +-- tools/
|       |   +-- memory/
|       |   +-- cognitive/
|       |   +-- conversation/
|       |   +-- social_perception/
|       |   +-- behavior/  # structured expression intents
|       |
|       +-- llm/
|       |   +-- service.py
|       |   +-- client.py
|       |   +-- providers/  # local and deepseek
|       |
|       +-- voice/
|       |   +-- service.py
|       |   +-- stt/
|       |   +-- tts/
|       |   +-- vad/
|       |
|       +-- face_vision/
|       |   +-- service.py
|       |   +-- detection/
|       |   +-- tracking/
|       |   +-- recognition/
|       |
|       +-- gpu_manager/
|       |   +-- service.py
|       |   +-- gpu_monitor.py
|       |   +-- scheduler.py
|       |   +-- admission_controller.py
|       |   +-- model_manager.py
|       |   +-- face_controller.py
|       |   +-- service_registry.py
|       |   +-- metrics.py
|       |
|       +-- database/
|           +-- models/
|           +-- repositories/
|           +-- migrations/
|
+-- scripts/
|   +-- start_all.py
|   +-- stop_all.py
|   +-- health_check.py
|   +-- install_services.sh
|   +-- install_dependencies.sh
|
+-- systemd/
|   +-- rasprover-agent.service
|   +-- rasprover-llm.service
|   +-- rasprover-voice.service
|   +-- rasprover-face-vision.service
|   +-- rasprover-gpu-manager.service
|
+-- tests/
|
+-- docs/
    +-- AGENT_ORCHESTRATION.md
    +-- MEMORY_AND_IDENTITY.md
    +-- DATABASE.md
    +-- VOICE_SERVICE.md
    +-- FACE_VISION_SERVICE.md
    +-- GPU_RESOURCE_MANAGER.md
```

This is the target organization. Preserve existing repository structure where practical and avoid unnecessary large-scale restructuring.

## 4. Programming Standards

### Python

- Python 3.12.
- Type hints for public functions and interfaces.
- Pydantic for configuration and API schemas.
- Asyncio for asynchronous service orchestration.
- Structured logging.
- Explicit exception handling.
- Unit tests for core business logic.
- Keep services modular and independently testable.

### Code Quality

- Avoid circular imports.
- Avoid global mutable application state.
- Use dependency injection for service dependencies.
- Keep hardware-specific operations outside the Agent layer.
- Do not put model inference logic inside LangGraph nodes.
- Do not couple GPU scheduling logic to individual AI model implementations.

## 5. AI Agent Architecture

Use LangGraph for agent orchestration.

The Agent is responsible for:

- Understanding user requests.
- Managing conversation context.
- Calling approved tools and services.
- Coordinating LLM, Voice, and Face Vision capabilities.
- Managing memory and identity context.
- Producing structured decisions and responses.

The Agent MUST NOT directly control motors or publish ROS 2 commands.

Physical robot actions must go through:

```text
AI Agent
   |
   v
AI Gateway
   |
   v
Robot Core
   |
   v
ROS 2
   |
   v
ESP32
```

Robot Core owns physical safety validation.

### 5.1 Cognitive and Companion Behavior

Use modular Python components inside the existing LangGraph Agent, not new microservices. Keep the same pipeline for both LLM providers.

- **Context Manager:** Assemble bounded dialogue, approved memories, current session and structured perception events.
- **Personality Engine:** Maintain stable, configurable Vietnamese conversational character.
- **Simulated Affective State:** Represent bounded expressive styles (calm, curious, attentive, playful); do not claim real emotions or infer users' feelings as facts.
- **Memory System:** Separate working, episodic, semantic and relationship memory from LangGraph checkpoints.
- **Natural Conversation:** Support streaming, VAD-based turn taking, barge-in, cancellation, STT uncertainty and TTS interruption recovery.
- **Social Perception:** Consume structured person, attention and voice-direction events; treat identity and attention inference as uncertain.
- **Motivation/Behavior Planner:** Default to reactive dialogue. Proactive interactions require opt-in, cooldown, frequency caps, quiet hours, do-not-disturb and opt-out.

### 5.2 Memory Embedding and Retrieval

- Use existing PostgreSQL with **pgvector**, not a separate vector database. Persist only consent-approved memories with user isolation, provenance, retention, correction and deletion controls.
- Use `intfloat/multilingual-e5-small` via Sentence Transformers, default `EMBEDDING_DEVICE=cpu`; allow explicit `cuda` option after GPU Resource Manager admission. Never switch device automatically.
- Use **384-dimensional**, normalized embeddings with cosine similarity. Prefix queries with `query: ` and stored memories with `passage: `; enforce the model input limit and record model/version.
- Load the embedding model once per process. Run query embeddings on demand; process new or updated memory vectors through a bounded, retryable, idempotent queue. Keep SQL/text retrieval available while vectors are pending.
- Store source memory and embedding vectors separately. Updates must invalidate/rebuild vectors; deletion must remove vectors and queued work. Re-embed on model/version changes.
- Memory write: LLM candidate extraction -> deterministic consent/sensitivity/duplicate/contradiction validation -> PostgreSQL -> embedding job. Memory read: permission filter -> SQL/full-text/vector retrieval -> ranking -> bounded LLM context.
- Never infer that local memory consent authorizes cloud transmission. Filter DeepSeek-bound memory context separately.
- Benchmark real Vietnamese retrieval Recall@K, CPU latency and RAM usage before changing model or enabling CUDA.

### 5.3 Expressive Behavior Integration (AI Server Responsibilities)

The AI Server plans *intent*, not hardware execution. The robot-side `Expressive Behavior Controller` and `Behavior Arbiter` in `rasprover_core` own LED patterns, gimbal gesture execution, priority arbitration and safety. ReSpeaker DoA/VAD acquisition belongs to the robot AI Gateway. Follow `robot/CLAUDE.md` as the source of truth for onboard behavior.

- Define a small **allowlist of high-level expression intents**: `idle`, `listen`, `think`, `speak`, `acknowledge`, `nod`, `look_at_speaker`, `return_neutral`. These are proposed semantic values, **not yet a committed protobuf/ROS contract**.
- Produce typed, validated intents with intent ID, source, conversation/session ID, optional target reference, bounded intensity, expiration/deadline and cancellation token. The execution layer, not LLM output, validates permissions and expiry.
- Never generate or transmit raw PWM, servo angles, UART JSON, ROS motion commands, or arbitrary animation scripts from LangGraph/LLM. Physical movement and LED execution must remain behind robot-side validation and exclusive ESP32 UART ownership.
- Use conversational events to suggest expression: listening -> subtle LED pulse, thinking -> breathing, speaking -> steady, acknowledgment -> optional blink/nod. These mappings are configurable, not guaranteed hardware capabilities.
- Separate **dialogue act** from **expression request**. LLM may suggest `acknowledge`, but deterministic policy decides whether any nod or LED animation is appropriate. Do not nod after every utterance or claim emotion detection.
- Voice direction is a structured, timestamped, validity-checked DoA cue from ReSpeaker; do not treat it as a speaker identity, range, elevation or exact person location. AI Agent may request attention to a voice source but must not translate DoA directly into gimbal angles.
- Do not require cloud inference for expression. On LLM/API outage, robot can keep conservative local idle/listening indicators; AI Server must not queue stale gestures for later execution.
- Honor user preference, opt-out, quiet hours, do-not-disturb and ongoing manual control. Avoid initiating expressions when the user is not engaged or context is uncertain.
- Respect robot priority ordering: safety/E-Stop, authorized manual control, task-critical camera use, voice orientation, gestures, idle. A robot-side rejection/cancellation is final; never retry blindly or attempt to bypass safety.
- ReSpeaker and expressive movement features are **planned and hardware-unverified**. Until capabilities, calibration and safety checks are confirmed, keep physical expression disabled by default.
- Before adding an expression message to `robot/proto/`, inspect existing contracts and update both sides, bindings, tests and documentation together. Do not invent transport fields or assume existing gRPC messages support these intents.
- Test intent validation, expiry, cancellation, duplicate suppression, disconnection, no-action fallback, user opt-out and robot-side rejection with mocks; never claim physical validation without approved hardware tests.

## 6. LLM Service

Use a provider-independent LLM client for LangGraph. Configure `LLM_PROVIDER=local|deepseek`, default `local`, without automatic cloud fallback.

- **Local:** Gemma-4-26B-A4B-it `UD-IQ3_XXS` via native llama.cpp at `127.0.0.1:8080`. Estimated weights approximately 11.4 GB are unverified; check actual runtime, context and VRAM.
- **DeepSeek:** Configurable API model/HTTPS endpoint and `DEEPSEEK_API_KEY` secret from environment; handle errors, timeouts, rate limits, streaming and cancellation. Do not run llama.cpp solely for API mode.
- Provide `.env.example` entries for `LLM_PROVIDER`, `LLM_LOCAL_MODEL`, `LLM_LOCAL_BASE_URL`, `DEEPSEEK_MODEL`, `DEEPSEEK_BASE_URL`, `DEEPSEEK_API_KEY`; never commit or log secrets.
- Keep model inference out of LangGraph nodes. Check provider-specific tool calling and structured-output support; minimize and explicitly authorize cloud-bound data.
- GPU Resource Manager schedules local inference only; `rasprover-llm` host process is required only in local mode.

## 7. Voice Service

The Voice Service runs natively on the host.

Responsibilities:

- Speech-to-Text.
- Text-to-Speech.
- Voice Activity Detection.
- Streaming audio processing.
- Barge-in and playback cancellation.

Initial components:

- STT: faster-whisper with PhoWhisper.
- TTS: VieNeu-TTS v3 Turbo.
- VAD: Silero VAD.

Save model name in .env file

Initial internal endpoint: `127.0.0.1:8001` for STT and `127.0.0.1:8002` for TTS, subject to the implementation and service configuration.

Voice Service does not access Raspberry Pi ALSA devices directly.

Microphone capture and speaker playback on the robot are handled by the Pi AI Gateway.

Raw audio retention is disabled by default.

## 8. Face Vision Service

Face Vision runs natively on the host.

Responsibilities:

- Face detection.
- Face tracking.
- Face recognition.
- Person identity association.
- Recognition event generation.

Initial design:

- SCRFD face detector.
- ArcFace embeddings.
- ByteTrack tracking.
- ONNX Runtime with CUDA execution provider and CPU fallback.

Face Detection and Tracking must be independent of Face Recognition.

Face Recognition frequency must be dynamically controlled by GPU Resource Manager.

Unknown faces must not be permanently enrolled or retained by default.

Any persistent unknown-face image or biometric data retention requires explicit authorization and appropriate consent.

LangGraph receives structured recognition events, not raw embeddings or unrestricted camera frames.

## 9. GPU Resource Manager

GPU Resource Manager is a mandatory native host application.

It is not a Docker container.

Responsibilities:

- Monitor GPU and VRAM through NVIDIA NVML.
- Classify GPU pressure.
- Coordinate GPU workload scheduling.
- Apply admission control.
- Coordinate model lifecycle operations through service APIs.
- Dynamically adjust Face Recognition frequency.
- Handle GPU pressure and OOM events.
- Expose health and metrics endpoints.

### 9.1 Monitoring

Monitor:

- GPU utilization.
- VRAM used and free.
- GPU temperature.
- Power usage when available.
- Per-process GPU memory when supported.

Initial monitoring interval: 2 seconds.

### 9.2 Scheduling

Use a priority-based scheduler with bounded queues and timeouts.

Initial priorities:

1. Active voice interaction.
2. LLM response generation.
3. TTS preparation.
4. Face Detection and Tracking.
5. Face Recognition.
6. Optional background tasks.

The scheduler must not assume CUDA kernel preemption.

### 9.3 Adaptive Face Recognition

Initial intervals:

| GPU Pressure | Recognition Interval |
|---|---:|
| NORMAL | 1 second |
| MODERATE | 2 seconds |
| HIGH | 5 seconds |
| CRITICAL | 10 seconds |
| EMERGENCY | Paused |

These intervals are initial values and must be tuned using actual performance measurements.

GPU Resource Manager controls global recognition policy through Face Vision service APIs.

Face Vision owns per-track recognition state.

Detection and Tracking must remain operational when Recognition is throttled, whenever sufficient resources are available.

### 9.4 Resource Ownership

- GPU Manager owns global scheduling and admission decisions.
- Local LLM Service owns local model execution and generation lifecycle; DeepSeek inference is remote.
- Voice Service owns audio inference operations.
- Face Vision owns per-track state and recognition queues.
- CUDA and the model runtimes own actual GPU memory allocation.

Logical VRAM budgets do not physically isolate memory.

## 10. PostgreSQL

PostgreSQL (including pgvector) is the only Docker-managed component on the PC AI Server.

Use Docker Compose exclusively for PostgreSQL and its persistent storage.

Requirements:

- Persistent Docker volume.
- Health checks.
- Automatic restart policy.
- Database credentials loaded from environment variables.
- No database credentials committed to Git.

All native applications connect to PostgreSQL through the host-accessible database endpoint.

Suggested local connection:

```text
postgresql://<user>:<password>@127.0.0.1:5432/rasprover
```

Use separate schemas or clearly separated table ownership for:

- Application data.
- Person and face identity data.
- Voice session metadata.
- LangGraph checkpoints.
- Consent-managed memories and pgvector embeddings, stored separately.

Use PostgreSQL-backed LangGraph checkpointing.

Do not store raw audio, camera frames, or face embeddings without an explicit retention policy.

## 11. Configuration and Secrets

- Store non-secret configuration in YAML, including embedding device/model and expression policy.
- Store credentials and API keys in environment variables.
- Provide `.env.example`.
- Never commit `.env`.
- Validate configuration during application startup.
- Fail clearly when required dependencies are unavailable.

Services should bind to loopback by default unless remote access is explicitly required.

## 12. Process Management

All AI services must support independent process management.

On Linux, provide systemd unit files.

Required services:

- `rasprover-agent`
- `rasprover-llm` (local mode only)
- `rasprover-voice`
- `rasprover-face-vision`
- `rasprover-gpu-manager`

Provide:

- Startup ordering.
- Restart policies.
- Health checks.
- Graceful shutdown.
- Structured logs.
- Environment file configuration.

GPU Resource Manager should start before GPU-dependent services when practical.

Other services must still start safely if GPU Manager is temporarily unavailable, using conservative local fallback policies.

Do not make PostgreSQL startup depend on AI application containers because no AI application containers should exist.

## 13. Networking

Prefer loopback for PC-internal service communication.

Initial endpoints:

| Service | Endpoint |
|---|---|
| LLM | `127.0.0.1:8080` |
| STT | `127.0.0.1:8001` |
| TTS | `127.0.0.1:8002` |
| GPU Manager | `127.0.0.1:8090` |
| PostgreSQL | `127.0.0.1:5432` |

Use configured host addresses and ports for gRPC communication with Raspberry Pi.

Do not expose internal management endpoints to the LAN unless required and protected.

## 14. Deployment Rules

Claude Code may:

- Inspect and modify source code.
- Create Python virtual environments.
- Install dependencies.
- Build native applications.
- Start and stop AI application processes.
- Create and update systemd unit files.
- Start and manage PostgreSQL through Docker Compose.
- Run software health checks.
- Inspect logs and GPU metrics.

Claude Code must not assume that a Docker image is required for any AI service.

Physical robot operations remain subject to the separate hardware testing approval policy.

## 15. Testing Requirements

Before considering implementation complete:

- Unit-test agent orchestration.
- Test PostgreSQL connectivity and persistence.
- Test local LLM health, DeepSeek adapter failure modes and provider selection.
- Test E5 query/passage prefixes, embedding dimensions, CPU/CUDA selection, pgvector retrieval, user isolation and vector deletion.
- Test expression intent validation, expiry, cancellation, opt-out, duplicate suppression and robot-side rejection using mocks.
- Test memory consent, correction, retention and cloud-context filtering.
- Test STT and TTS independently.
- Test Face Detection and Tracking independently of Recognition.
- Test GPU monitoring.
- Test scheduling and admission control.
- Test dynamic recognition interval changes.
- Test service restart and graceful shutdown.
- Test GPU pressure recovery.
- Verify that all AI services run as native host processes.
- Verify that only PostgreSQL is running in Docker for this AI Server architecture.

## 16. Development Principles

1. Prefer simple, independently testable services.
2. Keep AI inference separate from agent orchestration.
3. Keep hardware control separate from AI decision-making.
4. Make GPU resource management explicit.
5. Degrade Face Recognition before sacrificing interactive responsiveness.
6. Preserve active user interactions during GPU pressure whenever possible.
7. Never assume estimated model memory usage is measured performance.
8. Keep all resource policies configurable.
9. Avoid unnecessary Docker adoption.
10. Document architectural changes in the relevant files before implementation.

---

**Primary architectural constraint: PostgreSQL runs in Docker. All AI applications and agents run natively on the PC host.**
