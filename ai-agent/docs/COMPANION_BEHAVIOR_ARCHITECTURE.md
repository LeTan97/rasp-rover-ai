# Companion Behavior Architecture

**Project:** RaspRover AI Companion  
**Location:** `ai-agent/docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`  
**Status:** Proposed design specification; not evidence of implementation or hardware validation

## 1. Purpose and Scope

RaspRover should behave as a consistent, context-aware Vietnamese AI companion rather than a stateless question-answering interface. The desired experience includes natural turn-taking, conversational continuity, respectful initiative, appropriate silence, and coordinated speech and physical expression.

The system **simulates** personality, attentiveness, and expressive style. It must not claim consciousness, human emotions, genuine attachment, or reliable access to a user's internal emotional state. Human-like behavior means intelligible, socially appropriate interaction, not deceptive personhood.

This specification refines the existing Agent design. It does **not** authorize new services, transport fields, hardware behaviors, or changes to the deployment architecture.

## 2. Existing Architectural Constraints

- AI applications run as native host processes; only PostgreSQL/pgvector runs in Docker on the AI PC.
- The AI Agent uses LangGraph. Companion modules are logical components within the Agent, **not additional microservices**.
- The AI Server owns conversational reasoning, memory, high-level expressive intents, and consent policy.
- Robot AI Gateway owns robot microphone/speaker I/O, audio streaming, and future ReSpeaker DoA/VAD acquisition.
- Robot Core owns physical execution, Expressive Behavior Controller, Behavior Arbiter, ROS 2 safety and the sole ESP32 UART bridge.
- Core, Vision and LiDAR communicate onboard through ROS 2 Jazzy; the Gateway accesses approved local gRPC interfaces, not ROS subscriptions by default.
- Robot-to-server communication uses approved bidirectional gRPC streaming. `robot/proto/` is the canonical implemented wire contract; `robot/docs/GRPC_API.md` contains proposed design details.
- No LLM output may directly control PWM, servo angles, UART JSON, ROS motion topics, or safety-critical decisions.
- Unverified expressive motion and DoA tracking remain **disabled by default**.
- Local inference is the default. DeepSeek/cloud processing requires explicit authorization and separate context filtering.

## 3. Design Principles

1. **Consistent but configurable:** stable personality with user-selected tone and address conventions.
2. **Context before response:** interpret utterances with session state, authorized memory and uncertain perception.
3. **Listen before acting:** allow interruptions, repairs, pauses and no-response outcomes.
4. **Consent before personalization:** do not infer that a remembered preference authorizes persistent storage or cloud sharing.
5. **Deterministic policy boundaries:** LLMs can propose dialogue acts and intents; validated policy decides whether to execute them.
6. **Graceful degradation:** speech, memory, recognition and physical expression may fail independently without compromising safety.
7. **Bounded resources:** queues, context, retries, model calls and initiative frequency have explicit limits.
8. **Inspectable decisions:** record non-sensitive reason codes for accepted, rejected, suppressed or cancelled actions.

## 4. Logical Component Architecture

**Approved routing rule:** The AI Server communicates with the robot **only through AI Gateway**. It must never establish direct connections to Core or Vision, including for telemetry, camera frames, control, acknowledgments, or cancellation. Core and Vision expose only approved robot-local gRPC interfaces to Gateway. This is a normative architectural decision, not a claim that the corresponding endpoints are implemented.

```text
PC AI SERVER (native host)
  LangGraph Agent / Voice / Face Vision / LLM / Memory
                     ^
                     | bidirectional gRPC over LAN/TLS
                     v
RASPBERRY PI 5: AI GATEWAY (audio I/O, session/media/control relay)
             |                             |
             | robot-local gRPC            | robot-local gRPC
             v                             v
      CORE (ROS 2, safety)            VISION (USB camera)
             ^                             |
             | ROS 2 /scan, diagnostics    | ROS 2 status (if approved)
             v                             v
       LIDAR (D500)                 ROS 2 onboard domain
             |
      CORE -> safety arbitration -> UART bridge -> ESP32
```

LiDAR scan data remains onboard via ROS 2; it is not implicitly forwarded to the AI Server. Gateway receives only approved Core telemetry and Vision JPEG frames, not unrestricted sensor streams. All hardware actions remain Core-validated. The robot-local gRPC addresses must be reachable by Gateway and access-restricted; no assumption that host-networked ROS services resolve by Compose service name.

**Roles:** Gateway is the robot-facing endpoint for the AI Server and a local client of Core/Vision. The exact initiating side of the LAN bidirectional stream, server/client roles, methods, TLS/authentication, and addresses remain subject to `robot/proto/` and `robot/docs/GRPC_API.md` review. Never infer transport implementation from this diagram.

### 4.1 Suggested Source Organization

Preserve the actual repository structure. The following are **proposed logical modules**, not mandatory files:

```text
ai-agent/src/rasprover/agent/
├── cognitive/
│   ├── context_manager.py
│   ├── personality.py
│   ├── internal_state.py
│   ├── social_reasoning.py
│   └── uncertainty.py
├── conversation/
│   ├── dialogue_manager.py
│   ├── turn_manager.py
│   ├── repair_policy.py
│   └── interruption_manager.py
├── memory/
│   ├── retrieval.py
│   └── relationship_model.py
├── behavior/
│   ├── proactive_policy.py
│   ├── expression_planner.py
│   └── multimodal_coordinator.py
└── policy/
    ├── consent.py
    ├── interaction.py
    └── action_validation.py
```

## 5. Input and Context Model

Normalize inbound information into typed internal events. Examples of event *categories*, not wire-schema commitments:

- `speech_partial`, `speech_final`, `speech_end`, `speech_cancelled`
- `user_interrupt`, `session_started`, `session_ended`
- `person_observed`, `identity_candidate`, `attention_cue`
- `voice_direction_cue`, `robot_health`, `manual_override`
- `tts_started`, `tts_completed`, `tts_cancelled`

Each event should carry a locally assigned ID, source, capture/receive timestamps, session scope, validity, confidence where meaningful, and expiry. Reject or quarantine malformed, stale, unauthorized and out-of-order events. Identity candidates and social cues are uncertain observations, not facts.

**Context Manager** constructs a bounded view of: current turn, recent dialogue, explicit user preferences, consent-approved retrieved memories, robot availability, active tasks, current interaction mode, and relevant uncertainty. Do not place raw unrestricted biometric or camera data into LLM prompts.

## 6. Personality Specification

Personality is a stable configuration, not an unrestricted LLM-generated identity.

- Default: warm, attentive, concise, helpful, lightly playful when context permits.
- Primary language: Vietnamese; preserve technical terminology where useful.
- Pronouns, address style, humor, verbosity and initiative level must be user-configurable.
- Do not assume intimate pronouns or familiarity until the user chooses them.
- Adapt response length and register to the conversation without changing core safety or consent rules.
- Do not imply romantic attachment, dependence, distress when switched off, or human feelings.
- Avoid repetitive acknowledgments, excessive praise, and forced questions at the end of every response.

**Proposed configuration (illustrative, not committed):**

```yaml
companion:
  language: vi
  personality:
    tone: warm
    humor_level: low
    verbosity: adaptive
    address_style: user_selected
  initiative:
    enabled: false
  physical_expression:
    enabled: false
```

## 7. Internal State Model

Keep a small explicit state separate from LLM conversational text. Suggested fields:

| Field | Example values | Meaning |
| --- | --- | --- |
| `interaction_mode` | `idle`, `listening`, `thinking`, `speaking`, `attending`, `error` | Operational dialogue mode |
| `expression_style` | `calm`, `curious`, `attentive`, `playful` | Simulated presentation style |
| `engagement_level` | `low`, `medium`, `high`, `unknown` | Uncertain interaction estimate |
| `user_availability` | `available`, `busy`, `unknown` | Policy input, not inferred certainty |
| `proactive_allowed` | boolean | Computed from consent and policy |
| `active_session_id` | optional ID | Session association |

Transitions must be event-driven, validated and deterministic where possible. Missing observations should transition to `unknown`, not fabricated certainty. Expired sessions clear transient state; durable preferences remain subject to retention rules. Never use internal state as evidence of real emotions.

## 8. Social Cognitive Engine

The Social Cognitive Engine produces **advisory interpretations** of context:

- Is a direct answer, clarifying question, acknowledgment or silence appropriate?
- Is the user addressing the robot or speaking to someone else?
- Is interruption appropriate under the user's settings?
- Is an attention or emotion-related cue too uncertain to use?
- Does a proposed response conflict with a known preference or boundary?

Output should include a proposed dialogue act, supporting observations, uncertainty and a reason code. Policy validation remains separate. The engine must not diagnose emotion, claim mind-reading or treat face recognition as permission to initiate contact.

**Illustrative behavior:** A user says “Hôm nay mệt quá.” The system may offer a brief empathetic acknowledgment and an optional question. If the user declines or goes silent, it should not persistently probe.

## 9. Memory and Relationship Policy

Keep **working** memory (transient session), **episodic** memory (approved events), **semantic** memory (approved facts/preferences), and **relationship** memory (approved interaction conventions) separate from LangGraph checkpoints. Relationship Model is a consent-filtered view of PostgreSQL memory, **not a new database, attachment score, or authority to infer intimacy**.

### 9.1 Write and update lifecycle

1. LLM may propose a candidate; it cannot persist it directly.
2. A deterministic gate checks authenticated user scope, consent purpose, sensitivity, provenance, retention, duplication and contradictions.
3. Explicit user corrections override older inferred preferences; newer ambiguous evidence must not silently overwrite an explicit preference. Conflicts remain unresolved until clarified.
4. Persist approved source data in PostgreSQL, then enqueue an idempotent embedding job. Use `intfloat/multilingual-e5-small`, normalized 384-dimensional vectors, `query: ` / `passage: ` prefixes, CPU default, and CUDA only after GPU Manager admission.
5. Source updates invalidate/rebuild vectors. Deletion/revocation removes source records, associated vectors, queued jobs and derived relationship views, subject to documented backup/deletion policy.

### 9.2 Retrieval and recall

- Enforce user isolation, purpose/consent, identity authorization, retention and freshness **before** retrieval/ranking.
- Never load a known user's memories from an ambiguous face/voice match. Unknown or guest sessions remain non-personalized unless the user explicitly authenticates and authorizes access.
- Retrieve only task-relevant memories into bounded context; distinguish user statements from uncertain inferences.
- Proactive recall of an old topic additionally requires proactive opt-in and relevance; stored memory alone never grants permission to initiate dialogue.
- Keep SQL/full-text retrieval available while vectors are pending or unavailable.
- Local consent does not authorize DeepSeek/cloud sharing. Apply separate cloud-context authorization.

**Open policy values:** retention durations, authentication strength, and conflict-resolution UX require approval before persistent personalization is enabled. Without approved consent and retention settings, operate with transient session context only.

## 10. Conversation State and Cancellation

### 10.1 Independent state machines

**`ConversationState` (AI Server owner):** `IDLE`, `LISTENING`, `PROCESSING`, `SPEAKING`, `INTERRUPTED`, `ERROR`. It describes dialogue processing and is driven by session, VAD/STT, generation and TTS events.

**`ExpressionState` (Robot Core owner):** provisional `IDLE`, `LISTENING`, `THINKING`, `SPEAKING`, `ATTENDING`, `ERROR`, subject to Core's actual implementation. It describes approved onboard expressive behavior, not conversational truth.

There is **no required one-to-one state mapping**. AI Server sends high-level intent proposals through Gateway; Core independently validates, accepts, rejects, cancels or falls back to neutral. Core rejection does not force ConversationState to `ERROR`. An AI Server `SPEAKING` transition does not prove an LED/gimbal action happened. Expression status is observed through approved acknowledgments only.

### 10.2 Conversation handling

- Turn-taking uses partial/final STT and VAD without treating every pause as turn completion.
- Barge-in interrupts generation and TTS/playback and suppresses pending expression requests.
- Uncertain transcription triggers narrow clarification or abstention, not fabricated content.
- Backchannels are optional, bounded and should not overlap speech.
- Silence/no-action is valid. Preserve continuity using only authorized context.

### 10.3 End-to-end cancellation protocol (normative semantics, wire format pending)

**Routing:** `AI Server <-> AI Gateway <-> Robot Core` for expression cancellation; Voice/TTS cancellation occurs in the AI Server and robot playback is stopped by Gateway. The AI Server must never cancel Core directly. Vision media streams can be cancelled by Gateway through its robot-local Vision connection when relevant.

**Ownership and identity:** Associate each active operation with a session scope, turn ID, operation ID, generation/epoch and expiry. These are *required semantics*, not approved protobuf field names. Maintain a local operation registry at each owning component. Never execute an operation with a stale epoch, unknown authorization or expired deadline.

**Triggers:** user barge-in, session end, new turn superseding old turn, explicit stop, timeout, network loss, safety override or manual override.

**Processing rules:**

1. Detect interruption; locally stop or suppress the relevant work immediately without waiting for a remote acknowledgment.
2. AI Server invalidates the prior turn/epoch, cancels LLM generation and TTS synthesis, and sends cancellation via its existing Gateway connection once the contract supports it.
3. Gateway stops local audio playback/queued media, invalidates pending requests, and forwards cancellation to Core for any associated expression; it may also stop Vision streaming if scoped to that operation.
4. Core independently cancels eligible lower-priority expressions through its arbiter, applies safe hold/neutral fallback, and never bypasses safety or manual control. E-Stop remains separately authoritative.
5. Each component reports a terminal outcome (`cancelled`, `already_completed`, `not_found`, `rejected`, `failed`) through approved acknowledgments once defined. Duplicate cancellation is idempotent; acknowledgments are observational, not permission to keep an old action running.
6. On timeout/disconnect, mark remote outcome unknown, invalidate the old epoch locally, and fail closed. Do **not** replay cancelled or expired physical operations, TTS segments or queued commands after reconnect. New session/epoch requires fresh authorization.

**Race handling:** completion and cancellation may cross in flight. Terminal status must be correlated to the operation; late completion cannot revive a cancelled turn. Cancellation of an expression must not be implemented by direct unsafe servo/PWM writes from Gateway or AI Server.

**Implementation gate:** Review actual `robot/proto/`, `robot/docs/GRPC_API.md`, voice APIs and Gateway/Core adapters before choosing RPC method, IDs, deadlines, status values, auth or acknowledgment schema. Update both ends, generated bindings, docs and tests together. No invented wire fields are authorized by this document.

## 11. Proactive Behavior Policy

**Default: disabled.** Enabling requires separate, explicit per-user opt-in for initiative; memory or face-recognition consent is not sufficient. An allowed event must have an authorized session/recipient, relevant reason, and a deterministic policy decision.

Policy checks, in order: (1) opt-in/not revoked; (2) DND and quiet hours; (3) user/session identity authorization; (4) cooldown and frequency cap; (5) user availability and active-turn interruption risk; (6) safety/manual control; (7) content relevance, sensitivity and uncertainty. Any unknown required value results in **silence** with a non-sensitive suppression reason. Face presence or inactivity alone is never a trigger.

A proactive interaction must be short, dismissible, and non-coercive. Never pressure the user to respond, imply surveillance, exploit loneliness, or use remembered vulnerability to increase engagement. Honor immediate opt-out. Do not retry a suppressed or rejected proposal automatically.

**Configuration still requiring approval:** quiet-hour timezone/window, cooldown, per-day cap, user-authentication policy, and interruption thresholds. Feature remains off until all enabled-mode limits are valid and tested.

## 12. Multimodal Expression Coordination

The AI Agent may propose high-level allowlisted intents already documented as **provisional**: `idle`, `listen`, `think`, `speak`, `acknowledge`, `nod`, `look_at_speaker`, `return_neutral`.

- Do not invent or transmit protobuf fields before reviewing `robot/proto/` and `robot/docs/GRPC_API.md`.
- Intent proposals require identity/session scope, expiry, cancellation semantics and bounded intensity **once the contract is approved**.
- TTS start/stop/cancel events should coordinate LED/gimbal expression without requiring synchronized raw hardware commands from the Agent.
- Robot Core validates and arbitrates requests; rejection is final, not a trigger for repeated retries.
- Priority: safety/E-Stop > authorized manual control > task-critical camera/gimbal use > speaker orientation > gestures > idle animation.
- DoA is an uncertain sound-source azimuth, not identity, distance, elevation or a reliable person location. ReSpeaker XVF3800 is not yet installed/validated.
- Keep physical gestures, LED dimming assumptions and voice-directed tracking disabled until hardware limits and electrical behavior are verified.
- Network loss, expiry, cancellation and TTS interruption must suppress stale expressions. Never replay queued physical actions after reconnect.

## 13. LangGraph Cognitive Workflow and Policy Pipeline

This is a **logical execution graph**, not a mandate to create one LangGraph node per module. Prefer a small graph whose nodes call typed Python components; avoid LLM calls for deterministic policy decisions.

```text
Gateway event -> validate/normalize -> resolve session and consent
             -> assemble bounded context and authorized memory
             -> update ConversationState + uncertain social assessment
             -> choose dialogue act (reply / clarify / silence / defer)
             -> optional LLM generation and high-level expression proposal
             -> deterministic output/initiative/privacy/expiry policy gate
             -> dispatch dialogue via Voice/Gateway; expression via Gateway/Core
             -> observe completion/cancellation -> approved memory write
```

**Suggested graph boundaries:** input/session validation; context assembly; dialogue decision/generation; policy/dispatch; completion/persistence. Internal State, Personality, Social Reasoning, Relationship Retrieval and Proactive Policy may be injected services called from these nodes rather than additional graph nodes.

**State ownership:** LangGraph checkpoint stores recoverable conversation orchestration state; ephemeral operation registry and cancellation epochs must not be blindly replayed on checkpoint restore. PostgreSQL memory persists only via the consent-managed memory pipeline. Robot Core alone owns ExpressionState and hardware state.

**Routing:** The only robot-facing Agent transport is AI Gateway. Gateway is responsible for authorized robot-local Core/Vision fan-out. Do not create direct AI Server clients for Core or Vision.

**Decision contract (internal proposal):** dialogue act, optional text/audio response, optional high-level expression intent, source/session reference, uncertainty, expiry and policy reason. These are conceptual outputs; wire fields and protobuf methods require separate approval.

## 14. Failure and Edge-Case Matrix

| Scenario | Required behavior |
| --- | --- |
| User interrupts TTS | Cancel playback/generation and pending expression; listen to new turn |
| STT uncertain | Ask targeted clarification or abstain |
| Identity ambiguous | Use non-personalized response; do not load another user's memory |
| No memory consent | Continue conversation without persistent personal memory |
| Cloud mode selected | Apply separate explicit cloud authorization and context filtering |
| Memory service unavailable | Continue with bounded session context; do not invent history |
| GPU pressure | Respect GPU Manager admission; degrade optional recognition first |
| AI Server disconnected | Robot enters independently safe behavior; no stale physical command replay |
| Manual control or E-Stop | Suppress or cancel lower-priority expressions |
| DoA stale or unavailable | Do not orient toward sound; keep neutral/approved fallback |
| Proactive policy denies | Remain silent and record non-sensitive reason code |
| Duplicate or delayed event | Deduplicate or expire; avoid repeated speech/action |

## 15. Privacy, Identity and Observability

- Store consent decisions with scope, provenance and revocation support.
- Separate identity recognition confidence from authorization to retrieve personal memory.
- Minimize logs: avoid raw audio, video, embeddings, transcripts, secrets and personal memory content by default.
- Expose safe operational metrics: turn latency, cancellation success, repair frequency, proactive suppression, expression rejection, queue depth and service errors.
- Protect logs and metrics with access controls and configurable retention.
- Provide user-visible controls for memory review/correction/deletion, quiet hours, personalization and proactive opt-out.

## 16. Configuration and Feature Flags

Configuration should be validated at startup, with explicit safe defaults. Proposed settings (names to be finalized during implementation):

```yaml
companion:
  proactive:
    enabled: false
    quiet_hours_enabled: true
    cooldown_seconds: null  # Must be selected and validated before enabling
    max_events_per_day: null
  conversation:
    allow_barge_in: true
    backchannels_enabled: false
    max_context_tokens: null
  memory:
    persistent_personalization_enabled: false
  expression:
    physical_enabled: false
    doa_tracking_enabled: false
```

`null` denotes an **unresolved value**, not an acceptable enabled-mode runtime setting. If an enabled feature requires an unresolved limit, startup validation must disable that feature or fail clearly. Do not silently substitute arbitrary limits.

## 17. Testing and Acceptance Criteria

### Unit and integration tests

- Personality and pronoun preference remain consistent across turns.
- State transitions are valid under duplicate, late and out-of-order events.
- Uncertain social/identity cues do not become asserted facts.
- Barge-in cancels generation, TTS and pending expression without replay.
- Silence, clarification and no-action paths are supported.
- Proactive interactions are blocked without opt-in, during DND/quiet hours and when limits are unresolved.
- User isolation, consent revocation, memory correction/deletion and embedding cleanup work.
- Cloud-bound prompts exclude unapproved memory and media.
- Invalid, expired and unauthorized expression requests are rejected.
- Robot-side rejection, manual override and disconnect produce no unsafe retry.
- Optional recognition throttling and degraded memory/GPU modes preserve essential conversation where feasible.

### Evaluation scenarios

Use scripted Vietnamese dialogues and human review for naturalness, consistency, interruptibility, restraint and privacy. Include: tired user who declines discussion; user focused on work; ambiguous speaker; forgotten/withdrawn consent; interruption during TTS; reconnection after cancelled gesture; preference changes; multi-user context. Track both qualitative feedback and measurable failure rates. Do not claim human-likeness or hardware safety from language-only tests.

### Hardware validation gate

No LED PWM pattern, pan-tilt gesture, DoA tracking or physical movement is considered validated until explicitly approved testing confirms actual limits, transforms, firmware behavior, latency and safe fallback on the real robot.

## 18. Implementation Phases

1. **Specification and contracts:** audit current repository, existing proto, GRPC API, ownership and safety boundaries; resolve conflicts in documentation first.
2. **Personality and state:** implement typed config, transient state and deterministic transitions with tests.
3. **Conversation:** implement interruption, repair, turn lifecycle and bounded queues with mock audio services.
4. **Social cognition:** add uncertain contextual recommendations and policy validation.
5. **Memory and relationship:** integrate consent-filtered PostgreSQL/pgvector retrieval and deletion behavior.
6. **Proactive behavior:** enable only after opt-in UX, quiet hours, limits and suppression tests.
7. **Multimodal expression:** review/approve transport contract, implement mock adapters, then separately approve physical hardware testing.
8. **Evaluation:** benchmark Vietnamese dialogue quality, latency, memory correctness and user-control outcomes.

Each phase should preserve existing source structure and avoid new microservices unless an architectural change is explicitly approved.

## 19. Decisions and Remaining Approval Gates

**Chosen:** AI Server communicates with robot only through AI Gateway; Gateway alone calls robot-local Core/Vision gRPC adapters. ConversationState belongs to AI Server; ExpressionState belongs to Core. Cancellation is scoped, idempotent, deadline-aware, fail-closed and never replayed after reconnect. Companion cognition stays inside LangGraph Agent. Memory and proactive access require deterministic consent/policy checks.

**Still open before implementation/enabling affected features:**

1. Existing protobuf and GRPC API support for operation identity, cancellation, acknowledgment, deadlines, auth and reconnect.
2. Exact LAN stream initiator/server role and TLS credentials; Gateway/Core/Vision bind addresses and permissions.
3. Actual Voice/TTS cancellation guarantees and robot playback stop behavior.
4. Persona/address preferences and multi-user authentication/guest policy.
5. Retention, memory correction/consent UX and deletion from backups.
6. Quiet hours, proactive cooldown/caps, and interaction thresholds.
7. Robot LED/gimbal calibration, ReSpeaker installation and DoA validation.
8. Evaluation metrics and acceptance thresholds.

Do not treat these open items as approved implementation constants.

## 20. Source of Truth and Change Control

- Root `CLAUDE.md`: global architecture, privacy and safety constraints.
- `ai-agent/CLAUDE.md`: native-host AI runtime, Agent ownership and service boundaries.
- `robot/CLAUDE.md`: onboard hardware ownership, ROS 2 interfaces and safety.
- `robot/docs/DOCKER_BASE_IMAGE.md`: image and dependency boundaries.
- `robot/docs/GRPC_API.md`: proposed API behavior; `robot/proto/`: canonical implemented wire schema.
- This document: companion behavior semantics and Agent-side policy design.

Before coding, audit these documents and the actual source tree. For unresolved contradictions or hardware-sensitive behavior, ask targeted questions with proposed defaults; update the approved specification **before** code changes. Regenerate bindings and update both subsystems and tests for any approved wire-contract change. Never silently redefine established interfaces.
