# AI SERVER — CLAUDE CODE PROJECT INSTRUCTIONS

## 1. Project Overview

This repository contains the PC-side AI infrastructure for the RaspRover AI Companion.

The AI Server provides:

- LangGraph-based AI Agent orchestration.
- LLM inference.
- Speech-to-Text (STT) and Text-to-Speech (TTS).
- Face Detection, Tracking, and Recognition.
- GPU Resource Management.
- PostgreSQL-backed application data, consent-managed memory, pgvector embeddings, and LangGraph checkpoint persistence.
- Companion cognition, conversational continuity, social interaction policy, and high-level expressive behavior planning.

The AI Server communicates with the Raspberry Pi **only through AI Gateway** using the approved bidirectional gRPC connection. It must never connect directly to Robot Core or Vision. Gateway alone calls their approved robot-local gRPC adapters.

**Companion behavior source of truth:** `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`. Read this document before modifying Agent cognition, personality, memory, relationship, conversation, initiative, social perception, or expressive behavior. This file defines AI Server boundaries; the companion document defines detailed behavior semantics and policies.

## 2. Host Runtime Architecture

**IMPORTANT: AI applications do NOT run in Docker. Only PostgreSQL runs in Docker.**

```text
PC AI SERVER (HOST OS)
|
+-- LangGraph AI Agent
|   +-- Context / Personality / Internal State / Social Cognition
|   +-- Conversation / Memory / Relationship / Behavior Policy
|   +-- High-level Expression Planning
+-- LLM Service (local llama.cpp/Gemma or DeepSeek API)
+-- Voice Service (STT / TTS / VAD)
+-- Face Vision Service (Detection / Tracking / Recognition)
+-- GPU Resource Manager
+-- PostgreSQL + pgvector (Docker only)
+-- Robot LAN gRPC Connection (AI Gateway ONLY)
```

### Runtime Rules

- Do not create Dockerfiles for AI applications or containerize LangGraph, LLM, Voice, Face Vision, or GPU Resource Manager.
- Do not use Docker Compose to launch AI application processes. Use native Python virtual environments and native executables.
- PostgreSQL is the only component managed through Docker Compose.
- AI applications must be independently startable, stoppable, and restartable.
- Use systemd on Linux or an equivalent process supervisor elsewhere; do not assume a host OS without confirmation.
- Companion cognitive components are **modules inside the existing LangGraph Agent**, not new services or containers.

## 3. Suggested Repository Structure

```text
ai-agent/
├── CLAUDE.md
├── README.md
├── pyproject.toml
├── .env.example
├── docker/
│   ├── postgres/
│   └── docker-compose.yml
├── config/
│   ├── app.yaml
│   ├── gpu_policy.yaml
│   ├── llm.yaml
│   ├── voice.yaml
│   ├── face_vision.yaml
│   ├── database.yaml
│   └── companion.yaml                # proposed; validate before creating
├── src/rasprover/
│   ├── common/                       # config, logging, grpc clients, health
│   ├── agent/
│   │   ├── graph.py
│   │   ├── state.py
│   │   ├── nodes/
│   │   ├── tools/
│   │   ├── memory/
│   │   ├── cognitive/
│   │   ├── conversation/
│   │   ├── social_perception/
│   │   ├── behavior/
│   │   └── policy/                   # proposed logical boundary
│   ├── llm/                          # service, client, local/deepseek providers
│   ├── voice/                        # service, stt, tts, vad
│   ├── face_vision/                  # service, detection, tracking, recognition
│   ├── gpu_manager/                  # monitoring, scheduling, admission, lifecycle
│   └── database/                     # models, repositories, migrations
├── scripts/                          # start, stop, health, install
├── systemd/                          # native host services
├── tests/
└── docs/
    ├── COMPANION_BEHAVIOR_ARCHITECTURE.md
    ├── AGENT_ORCHESTRATION.md
    ├── MEMORY_AND_IDENTITY.md
    ├── DATABASE.md
    ├── VOICE_SERVICE.md
    ├── FACE_VISION_SERVICE.md
    └── GPU_RESOURCE_MANAGER.md
```

This is a target organization, not a claim about existing files. Preserve the actual repository structure and avoid unnecessary restructuring. Detailed module suggestions belong in `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`.

## 4. Programming Standards

- Python 3.12, public type hints, Pydantic configuration/API schemas, asyncio, structured logging, explicit exception handling, and unit tests.
- Avoid circular imports and global mutable application state; use dependency injection.
- Keep inference out of LangGraph nodes and hardware-specific operations outside the Agent.
- Keep GPU scheduling separate from model implementations.
- Bound context, queues, timeouts, retries, memory operations, and background tasks.
- Never silently swallow exceptions or fabricate implementation/test results.

## 5. AI Agent Architecture

Use LangGraph for agent orchestration. The Agent understands requests, assembles authorized context, invokes approved tools/services, coordinates LLM/Voice/Face Vision, manages memory and identity context, and produces structured dialogue decisions and high-level behavior proposals.

The Agent **MUST NOT** directly control motors, UART, ESP32, ROS 2 motion topics, servo angles, or PWM.

```text
AI Agent <-> AI Gateway <-> Robot Core -> ROS 2 safety -> ESP32
                     |
                     +----> Robot Vision (approved local gRPC)
```

Robot Core owns physical safety validation and execution. Do not bypass its arbitration or approved gRPC contracts. The AI Server must not create direct Core/Vision clients, including for media, telemetry, cancellation or acknowledgments. Gateway is the only robot-facing endpoint.

### 5.1 Cognitive and Companion Behavior

Implement companion cognition as modular components inside the existing LangGraph Agent, **not separate microservices**. Both LLM providers share the same cognitive, memory, conversation, and policy pipeline.

- **Context Manager:** Assemble bounded dialogue, authorized memories, session state, robot status, and structured perception events.
- **Personality Engine:** Maintain stable, configurable Vietnamese conversational character, pronouns, humor, and response length; do not impose intimate address styles.
- **Internal State Model:** Maintain explicit transient interaction modes and simulated expression styles. These are operational state, not genuine feelings.
- **Social Cognitive Engine:** Recommend dialogue acts from uncertain social context, attention, and user availability; never claim to know thoughts or feelings.
- **Uncertainty Model:** Preserve confidence, freshness, source, and ambiguity; avoid converting weak identity/emotion/attention cues into facts.
- **Memory System:** Separate working, episodic, semantic, and relationship memory from LangGraph checkpoints.
- **Relationship Model:** Apply consent-approved user preferences and interaction history without inventing intimacy, emotional dependence, or an attachment score.
- **Conversation Manager:** Coordinate streaming, turn-taking, VAD, barge-in, STT repair, TTS cancellation, appropriate silence, and conversational continuity.
- **Motivation / Proactive Behavior Planner:** Default to reactive dialogue; initiative requires opt-in, quiet hours, cooldown, frequency caps, DND, and opt-out.
- **Multimodal Coordinator:** Synchronize approved high-level expression proposals with dialogue/TTS state, without generating raw hardware commands.
- **Deterministic Policy Layer:** Validate consent, identity/session scope, deadlines, initiative, and action authorization separately from LLM output.

**MANDATORY:** Before implementing or changing any component above, read `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`, inspect existing code and contracts, and preserve its component responsibilities, state semantics, policy gates, failure cases, and validation requirements. Do not implement illustrative module names or event categories as committed interfaces without review.

### 5.2 Memory Embedding and Retrieval

- Use existing PostgreSQL with **pgvector**, not a separate vector database. Persist only consent-approved memories with user isolation, provenance, retention, correction, and deletion controls.
- Use `intfloat/multilingual-e5-small` via Sentence Transformers, default `EMBEDDING_DEVICE=cpu`; allow explicit `cuda` only after GPU Resource Manager admission. Never switch automatically.
- Use 384-dimensional normalized embeddings with cosine similarity; prefix queries with `query: ` and stored memories with `passage: `. Enforce input limits and record model/version.
- Load the model once per process. Embed queries on demand; process writes through a bounded, retryable, idempotent queue. Keep SQL/text retrieval available while vectors are pending.
- Store source memories and vectors separately. Updates invalidate/rebuild vectors; deletion removes vectors and queued work. Re-embed on model/version changes.
- Memory write: LLM candidate -> deterministic consent/sensitivity/duplicate/contradiction checks -> PostgreSQL -> embedding job.
- Memory read: permission filter -> SQL/full-text/vector retrieval -> ranking -> bounded LLM context.
- Relationship personalization must respect identity uncertainty, explicit preferences, consent, correction, and deletion.
- Local memory consent does not authorize cloud transmission. Filter DeepSeek-bound context separately.
- Benchmark Vietnamese Recall@K, CPU latency, and RAM before changing model or enabling CUDA.

### 5.3 Expressive Behavior Integration

The AI Server plans **intent**, not physical execution. Robot Core owns the Expressive Behavior Controller, Behavior Arbiter, LED patterns, gimbal execution, and safety. AI Gateway owns robot audio and future ReSpeaker DoA/VAD acquisition.

- Proposed allowlist: `idle`, `listen`, `think`, `speak`, `acknowledge`, `nod`, `look_at_speaker`, `return_neutral`. These are **not yet committed protobuf/ROS values**.
- Propose typed, validated intents with source, session, expiry, cancellation, and bounded intensity **only after the transport contract is approved**.
- Never generate or transmit raw PWM, servo angles, UART JSON, ROS motion commands, or arbitrary animation scripts from LangGraph/LLM.
- Separate dialogue acts from physical expression requests. Deterministic policy decides whether any expression is appropriate.
- DoA is an uncertain sound-source azimuth, not identity, range, elevation, or exact person location. The Agent must not convert DoA directly into gimbal angles.
- Honor opt-out, quiet hours, DND, user preferences, and manual control.
- Respect priority: safety/E-Stop > manual control > task-critical camera/gimbal use > voice orientation > gestures > idle.
- Robot-side rejection/cancellation is final. Do not retry blindly or replay stale gestures after reconnect.
- ReSpeaker and expressive movement are planned and hardware-unverified; keep physical expression disabled by default.
- Before adding expression messages, inspect `robot/proto/` and `robot/docs/GRPC_API.md`; update both sides, bindings, tests, and documentation together.
- Test validation, expiry, cancellation, duplicate suppression, opt-out, disconnect, and rejection with mocks; never claim physical validation without approved hardware tests.

### 5.4 Companion Behavior Execution Rules

- **Context before generation:** validate source/session and build only authorized, bounded context before invoking an LLM.
- **LLM output is advisory:** proposed dialogue acts, memories, and expressions must pass deterministic policy checks.
- **Barge-in:** cancellation must propagate to generation, TTS, and pending expression; cancelled outputs must not resume after reconnect.
- **Conversation repair:** uncertain STT or identity should trigger clarification, non-personalized response, or abstention rather than fabricated certainty.
- **Silence is valid:** do not force a reply, backchannel, question, or physical gesture for every event.
- **Proactive dialogue is off by default:** do not enable until explicit opt-in and validated limits exist; face detection or inactivity alone is insufficient.
- **Personality is configurable:** maintain consistency without pretending to be human, sentient, emotionally dependent, or personally distressed.
- **Relationship memory is consent-bound:** no covert profiling or persistent unapproved inference about emotional vulnerability.
- **Feature flags fail closed:** missing required cooldowns, rate limits, consent, calibration, or contracts must keep the relevant feature disabled.
- **State is not identity:** simulated affect and interaction state must not be presented as real emotions or as verified knowledge of the user.
- **Degrade safely:** missing memory, GPU capacity, recognition, or network connectivity must not cause unauthorized retrieval, repeated speech, or physical command replay.

**ConversationState vs ExpressionState:** The AI Server owns `ConversationState` (`IDLE`, `LISTENING`, `PROCESSING`, `SPEAKING`, `INTERRUPTED`, `ERROR`). Robot Core owns its independent, provisional `ExpressionState` (`IDLE`, `LISTENING`, `THINKING`, `SPEAKING`, `ATTENDING`, `ERROR`). Do not equate these state machines or infer physical execution from an Agent state change.

**Cancellation:** Barge-in, explicit stop, timeout, session end, network loss and safety/manual override invalidate affected operations. AI Server cancels LLM/TTS and sends cancellation to Gateway; Gateway stops robot audio and forwards applicable expression cancellation to Core; Core arbitrates and applies safe fallback. Require scoped operation identity, expiry, idempotent terminal outcomes and no replay after reconnect. These are semantic requirements, **not approved protobuf fields**. Review `robot/proto/` and `robot/docs/GRPC_API.md` before implementation.

**Cognitive workflow:** validate Gateway event -> session/consent -> bounded context/authorized memory -> social/state assessment -> dialogue act -> optional LLM/intent -> deterministic policy -> Gateway dispatch -> completion/cancellation -> consent-approved memory write. Prefer small LangGraph nodes calling typed modules; never make LLM output authoritative for permissions.

**Memory/identity:** user isolation, consent, provenance, retention and correction precede retrieval/persistence. Uncertain identity must not unlock personal memory. Explicit preference corrections override older inferences. Revocation deletes source/vectors/pending work under approved retention policy.

**Proactive:** off by default; require opt-in, DND/quiet hours, identity, cooldown/cap, availability and safety checks. Missing policy values fail closed; face presence or inactivity alone is insufficient.

See `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md` for state/event examples, failure matrix, evaluation scenarios, and phased implementation. Treat its examples as proposed designs, not proof of existing implementation.

## 6. LLM Service

Use a provider-independent client for LangGraph. Configure `LLM_PROVIDER=local|deepseek`, default `local`, with **no automatic cloud fallback**.

- **Local:** Gemma-4-26B-A4B-it `UD-IQ3_XXS` via native llama.cpp at `127.0.0.1:8080`. Estimated weights around 11.4 GB are unverified; measure actual context, VRAM, and runtime.
- **DeepSeek:** Configurable API model/HTTPS endpoint and `DEEPSEEK_API_KEY` in environment; handle errors, timeouts, rate limits, streaming, and cancellation. Do not run llama.cpp solely for API mode.
- Provide `.env.example` entries for `LLM_PROVIDER`, `LLM_LOCAL_MODEL`, `LLM_LOCAL_BASE_URL`, `DEEPSEEK_MODEL`, `DEEPSEEK_BASE_URL`, and `DEEPSEEK_API_KEY`.
- Never commit or log secrets. Check provider-specific tool calling and structured-output support.
- GPU Resource Manager schedules local inference only; `rasprover-llm` is required only in local mode.
- Apply identical companion policy checks to both providers and separately authorize/filter all cloud-bound context.

## 7. Voice Service

The Voice Service runs natively on the host and handles STT, TTS, VAD, streaming audio, barge-in, and playback cancellation.

- STT: faster-whisper with PhoWhisper.
- TTS: VieNeu-TTS v3 Turbo.
- VAD: Silero VAD.
- Store model names in `.env`/non-secret configuration.
- Initial internal endpoints: `127.0.0.1:8001` (STT) and `127.0.0.1:8002` (TTS), subject to implementation.
- Robot AI Gateway owns Pi microphone capture and speaker playback; Voice Service must not access Pi ALSA directly.
- Raw audio retention is disabled by default.
- Expose or adapt cancellation and turn-state signals only through approved interfaces; verify actual endpoint semantics before coding.

## 8. Face Vision Service

Face Vision runs natively on the host and handles face detection, tracking, recognition, person identity association, and structured recognition events.

- Initial design: SCRFD detector, ArcFace embeddings, ByteTrack tracking, ONNX Runtime CUDA provider with CPU fallback.
- Detection and Tracking must be independent of Recognition.
- GPU Resource Manager controls global recognition frequency; Face Vision owns per-track recognition state.
- Do not permanently enroll or retain unknown faces by default. Persistent unknown-face images or biometric retention require explicit authorization and consent.
- LangGraph receives structured recognition events, not raw embeddings or unrestricted frames.
- A recognition event does not itself authorize personalized memory retrieval, unsolicited conversation, or physical tracking.

## 9. GPU Resource Manager

GPU Resource Manager is a mandatory **native host application**, not a Docker container.

Responsibilities: NVML GPU/VRAM/temperature/power monitoring, pressure classification, bounded priority scheduling, admission control, model lifecycle coordination through service APIs, adaptive Face Recognition frequency, GPU pressure/OOM recovery, health and metrics.

- Initial monitoring interval: 2 seconds.
- Initial priorities: (1) active voice interaction, (2) LLM response generation, (3) TTS preparation, (4) Face Detection/Tracking, (5) Face Recognition, (6) optional background tasks.
- Do not assume CUDA kernel preemption.

| GPU Pressure | Recognition Interval |
| --- | ---: |
| NORMAL | 1 second |
| MODERATE | 2 seconds |
| HIGH | 5 seconds |
| CRITICAL | 10 seconds |
| EMERGENCY | Paused |

These are initial values; tune using measured performance. Keep Detection/Tracking operational when Recognition is throttled if resources permit.

GPU Manager owns global admission/scheduling; local LLM owns generation/model lifecycle; Voice owns audio inference; Face Vision owns per-track state; CUDA/runtimes own actual memory allocation. Logical VRAM budgets do not physically isolate memory.

## 10. PostgreSQL

PostgreSQL with pgvector is the **only Docker-managed component** on the AI PC. Use Docker Compose for its persistent storage, health checks, restart policy, and environment-provided credentials. Never commit secrets.

Native applications connect through a host-accessible endpoint, initially:

```text
postgresql://<user>:<password>@127.0.0.1:5432/rasprover
```

Separate ownership for application data, identity/face data, voice metadata, LangGraph checkpoints, and consent-managed memories/embeddings. Use PostgreSQL-backed LangGraph checkpointing. Do not store raw audio, camera frames, or face embeddings without an explicit retention policy.

## 11. Configuration and Secrets

- Store non-secret configuration in YAML, including embedding, personality, conversation, initiative, and expression policies.
- Store credentials/API keys in environment variables; provide `.env.example`; never commit `.env`.
- Validate configuration at startup and fail clearly when required dependencies are unavailable.
- Bind internal services to loopback unless remote access is explicitly required and protected.
- New companion feature flags must default to safe/off states where consent, timing limits, hardware calibration, or transport contracts remain unresolved.

## 12. Process Management

All AI services must support independent start, stop, restart, startup ordering, health checks, graceful shutdown, structured logs, and environment-file configuration.

Required native services:

- `rasprover-agent`
- `rasprover-llm` (local mode only)
- `rasprover-voice`
- `rasprover-face-vision`
- `rasprover-gpu-manager`

Use systemd on Linux. Start GPU Manager before GPU-dependent services where practical; services must fail safely under temporary GPU Manager unavailability with conservative local policies. PostgreSQL startup must not depend on AI application containers.

## 13. Networking

Prefer loopback for PC-internal communication.

| Service | Initial Endpoint |
| --- | --- |
| LLM | `127.0.0.1:8080` |
| STT | `127.0.0.1:8001` |
| TTS | `127.0.0.1:8002` |
| GPU Manager | `127.0.0.1:8090` |
| PostgreSQL | `127.0.0.1:5432` |

Use configured host addresses/ports for the AI Server <-> AI Gateway gRPC link only. Gateway handles local Core/Vision gRPC connectivity. Do not expose internal management endpoints to the LAN without need and protection. Verify actual server/client roles and proto contracts before adding endpoints.

## 14. Deployment Rules

Claude Code may inspect/modify source, create virtual environments, install dependencies, build native applications, start/stop native processes, create/update systemd units, manage PostgreSQL through Compose, run software health checks, and inspect logs/GPU metrics.

Do not assume Docker images are needed for AI services. Physical robot operations require the separate hardware-testing approval policy. Never bypass root or robot safety instructions.

## 15. Testing Requirements

Before considering implementation complete:

- Unit-test LangGraph orchestration and companion state/policy transitions.
- Test PostgreSQL connectivity/persistence and LangGraph checkpointing.
- Test local LLM health, DeepSeek failure modes, provider selection, and cloud context filtering.
- Test E5 query/passage prefixes, 384-dimensional embeddings, CPU/CUDA selection, pgvector retrieval, user isolation, correction, and vector deletion.
- Test memory consent, retention, relationship personalization, and revocation.
- Test STT/TTS independently, turn-taking, conversational repair, barge-in, and cancellation propagation across Server -> Gateway -> Core, including races, duplicates, deadlines, disconnect, and no replay.
- Test independent ConversationState/ExpressionState transitions, personality consistency, uncertain identity/social cues, appropriate silence, and no-action outcomes.
- Test proactive opt-in, quiet hours, cooldowns, frequency caps, DND, opt-out, and unresolved-limit fail-closed behavior. Verify no AI Server direct Core/Vision connections.
- Test expression intent validation, expiry, cancellation, duplicate suppression, disconnect, and robot-side rejection using mocks.
- Test Face Detection/Tracking independently of Recognition and unknown-person privacy.
- Test GPU monitoring, scheduling, admission, dynamic recognition intervals, pressure recovery, and OOM behavior.
- Test process restart, graceful shutdown, and degraded service behavior.
- Verify AI services run natively and only PostgreSQL runs in Docker.
- Evaluate scripted Vietnamese conversations for naturalness, consistency, interruption handling, restraint, and privacy; do not claim physical validation from mock tests.

## 16. Development Principles and Documentation Workflow

1. Prefer simple, independently testable services.
2. Keep AI inference separate from Agent orchestration.
3. Keep hardware control separate from AI decisions.
4. Make GPU resource management explicit and configurable.
5. Degrade Face Recognition before sacrificing interactive responsiveness where possible.
6. Never treat estimated model memory as measured performance.
7. Avoid unnecessary Docker adoption or speculative microservices.
8. Preserve existing code paths and interfaces unless an approved change requires otherwise.
9. Before companion work, read root `CLAUDE.md`, this file, `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`, and relevant robot contracts.
10. Audit cross-document consistency, actual source code, existing proto, ownership, permissions, and hardware limits **before coding**.
11. For contradictions, missing edge cases, or hardware-sensitive ambiguity, stop and ask concise targeted questions with proposed defaults; **update approved `.md` specifications first**, then implement.
12. Keep source, config, tests, documentation, and generated bindings synchronized. Do not silently introduce wire-contract changes.
13. Distinguish design review, static checks, unit/integration tests, simulation, and approved physical hardware testing.
14. Keep technical documentation, code comments, identifiers, and commit messages in English.

---

**Primary architectural constraint:** PostgreSQL runs in Docker; all AI applications and agents run natively on the PC host.

**Primary companion constraint:** `docs/COMPANION_BEHAVIOR_ARCHITECTURE.md` governs companion behavior design; LLM outputs remain advisory, consent and deterministic policy are mandatory, and Robot Core retains final physical safety authority.
