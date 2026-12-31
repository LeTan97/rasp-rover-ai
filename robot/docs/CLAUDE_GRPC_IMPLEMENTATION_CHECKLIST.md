# Claude Code Implementation Checklist — RaspRover gRPC P0/P1

**Target path:** `robot/docs/CLAUDE_GRPC_IMPLEMENTATION_CHECKLIST.md`  
**Status:** Implementation checklist, not evidence of completed work  
**Scope:** Protocol consistency, turn correlation, cancellation, playback status, and safe Gateway/Core integration before Cognitive Layer development.

## 0. Mandatory Rules

- [ ] Read root `CLAUDE.md`, `robot/CLAUDE.md`, `ai-agent/CLAUDE.md`, `robot/docs/GRPC_API.md`, and `ai-agent/docs/COMPANION_BEHAVIOR_ARCHITECTURE.md`.
- [ ] Inspect actual repository tree and source files. Treat proposed designs as proposals, not implemented services.
- [ ] Read `robot/docs/DOCKER_BASE_IMAGE.md` and deployment/hardware-testing policies before touching images, remote hosts or devices.
- [ ] Audit the six canonical files under `robot/proto/rasprover/v1/` and the existing generated bindings, CMake, Docker and Makefiles.
- [ ] **Do not write implementation code while cross-document contradictions remain unresolved.** Present targeted questions and proposed defaults; update approved specifications first.
- [ ] Keep all technical documentation, identifiers, comments, and commits in English.
- [ ] Never operate motors, servos, LEDs, flash firmware, alter host boot/services, or run privileged containers without the required explicit approval. Static tests and mocks are preferred.
- [ ] Record for every phase: files changed, commands executed, actual results, unverified assumptions, and next blockers.

## 1. Architecture Freeze (P0)

- [ ] Confirm AI Server connects **only to AI Gateway**, never directly to Core or Vision.
- [ ] Confirm AI Gateway is a client of Core (`50051`), Vision (`50052`) and AI Server (`50061`); all addresses configurable.
- [ ] Confirm Core/Vision gRPC endpoints are robot-local and access-restricted. Validate Docker host/bridge networking and actual reachable addresses; do not assume service-name DNS works across networks.
- [ ] Confirm LiDAR publishes ROS 2 `/scan`; it has no default Gateway gRPC endpoint.
- [ ] Confirm Gateway owns robot ALSA microphone/speaker, Vision owns camera, Core exclusively owns ESP32 UART and physical safety.
- [ ] Confirm no `rclpy` dependency is added to Gateway by default.
- [ ] Confirm physical expression and ReSpeaker DoA tracking remain disabled pending approved hardware validation.
- [ ] Verify TLS, authorization and service/client roles against actual configuration; do not expose Core/Vision publicly.

**Gate A:** No code path, config, diagram, or documentation permits AI Server direct Core/Vision access.

## 2. Protobuf Baseline and Build (P0)

- [ ] Check `common.proto`, `media.proto`, `robot.proto`, `expression.proto`, `audio_perception.proto`, `ai_session.proto` exist and match `GRPC_API.md`.
- [ ] Verify all imports, package `rasprover.v1`, oneof field numbers, enum values and RPC method signatures.
- [ ] Preserve all preexisting field numbers and semantics. Do not silently renumber or remove fields.
- [ ] Verify `Header.turn_id = 7` and `Header.turn_epoch = 8`.
- [ ] Verify `ConversationCancel`, `ConversationCancelResult`, and `ConversationCancelState` are defined in `ai_session.proto`.
- [ ] Verify `AIMessage.conversation_cancel = 10`, `AIMessage.conversation_cancel_result = 11`, `GatewayMessage.conversation_cancel_result = 11`, and `GatewayMessage.conversation_cancel = 12`.
- [ ] Verify `GatewayMessage.audio_playback_status = 10` and `AudioPlaybackStatus.playback_state = 5`, `AudioPlaybackStatus.header = 6`.
- [ ] Verify `AITextResponse.header = 5` and `AudioPlaybackControl.header = 4` for turn correlation.
- [ ] Preserve `ExpressionState` numeric values. Treat it as per-intent execution status, **not** Core's global expression mode.
- [ ] Confirm `VoiceDirectionEvent` is future-only and not emitted by the current microphone.
- [ ] Compile all `.proto` files and generate C++/Python bindings using the repository's documented build targets. Do not hand-edit generated files.
- [ ] Confirm where generation runs (PC/temporary container/image build), and ensure build outputs are inspectable without committing them.
- [ ] Build/test generated bindings for `linux/amd64` development and `linux/arm64` deployment as needed; do not assume compiled artifacts are architecture-independent.
- [ ] Add serialization/deserialization tests for new messages and verify old field numbers remain intact.
- [ ] Define mixed-version capability negotiation or fail-closed behavior for peers without P0/P1 support.

**Gate B:** Protobuf compilation, generated bindings and schema compatibility tests pass. If `protoc` or toolchains are missing, report the limitation instead of claiming validation.

## 3. Turn Identity and Stale-Response Rejection (P0)

- [ ] Define server-owned session/turn registry and monotonic `turn_epoch` within each session.
- [ ] Assign unique `turn_id` and positive epoch to each active conversation turn; preserve them across forwarding.
- [ ] Keep `message_id`, `trace_id`, `command_id`, `intent_id`, `playback_id`, `cancel_id` semantically distinct.
- [ ] Propagate correlation through text, TTS audio chunks, playback controls/status, expression requests/results and cancellations.
- [ ] Validate robot/session/turn/epoch/authorization at ingress and immediately before playback or Core dispatch.
- [ ] Reject missing/unknown/stale/expired turn-scoped output in strict mode; allow only explicitly approved uncorrelated telemetry.
- [ ] Invalidate old epochs and purge bounded pending queues on supersession, cancellation or disconnect.
- [ ] Prevent checkpoint restore or reconnect from replaying invalidated LLM/TTS output, gestures or commands.
- [ ] Test delayed chunks, reordered events, duplicate messages, wrong session, old epoch, and late completion acknowledgments.

**Gate C:** No stale response or physical expression can resume after a turn has been invalidated.

## 4. Conversation Cancellation Across Services (P0)

### AI Server

- [ ] Handle server-initiated and Gateway-initiated `ConversationCancel`.
- [ ] Immediately invalidate affected turn and stop/suppress LLM generation and TTS synthesis locally.
- [ ] Send cancellation or correlated result only through the established AI Gateway session.
- [ ] Deduplicate by `cancel_id` and turn identity; never restart work due to retries.
- [ ] Separate `ACCEPTED` from confirmed `COMPLETED`; do not claim physical completion from an AI Server-only acknowledgment.

### AI Gateway

- [ ] Detect barge-in through approved audio/VAD policy without assuming every sound is user speech.
- [ ] Stop current ALSA playback locally without waiting for a remote acknowledgment.
- [ ] Purge queued TTS chunks and mark affected turn/epoch invalid.
- [ ] Forward cancellation to AI Server and to Core for associated expression operations only.
- [ ] Maintain a bounded mapping of turn -> playback IDs / expression intent IDs / Core command IDs.
- [ ] Do not open UART, publish protected ROS commands, or bypass Core safety.
- [ ] Correlate and return cancellation outcomes; report failed/unknown downstream state honestly.

### Robot Core

- [ ] Accept cancellation only through approved robot-local gRPC interfaces with validated identity and permissions.
- [ ] Resolve expression intent ID and/or original command ID without cancelling unrelated manual/safety actions.
- [ ] Apply Behavior Arbiter priority and safe hold/neutral fallback; E-Stop remains independent and highest priority.
- [ ] Make repeated cancellation idempotent; report actual terminal state.
- [ ] Never replay an expired/cancelled gesture after reconnect.

### End-to-end scenarios

- [ ] User interrupts while LLM is generating.
- [ ] User interrupts while TTS is synthesizing.
- [ ] User interrupts during Gateway speaker playback.
- [ ] User interrupts during an approved mock expression.
- [ ] Cancellation races with normal completion.
- [ ] Duplicate cancellation arrives before/after completion.
- [ ] Gateway loses AI Server connection during cancellation.
- [ ] Gateway loses Core connection during cancellation.
- [ ] Core rejects cancellation due to safety/manual priority.
- [ ] Reconnect occurs with old buffered media/command messages.

**Gate D:** All cancellation paths fail closed, produce honest outcomes, and never replay stale physical operations.

## 5. Audio Playback Lifecycle (P1)

- [ ] Gateway sends `AudioPlaybackStatus` through `GatewayMessage.audio_playback_status`.
- [ ] Report `QUEUED`, `PLAYING`, `COMPLETED`, `CANCELLED`, `FAILED`, `EXPIRED` as appropriate.
- [ ] Include `playback_id` and matching `Header` session/turn/epoch.
- [ ] Distinguish generic `Status` from `PlaybackState`.
- [ ] Report playback cancellation and device errors without claiming audio was heard by the user.
- [ ] Apply bounded playback buffers and a documented overflow/drop policy.
- [ ] Test cancellation while chunks are queued and while the device is actively playing.

**Gate E:** AI Server can distinguish playback requested, started, completed, cancelled and failed.

## 6. State Ownership (P1)

- [ ] AI Server owns `ConversationState`: `IDLE`, `LISTENING`, `PROCESSING`, `SPEAKING`, `INTERRUPTED`, `ERROR`.
- [ ] Core owns its internal provisional `RobotExpressionMode`: `IDLE`, `LISTENING`, `THINKING`, `SPEAKING`, `ATTENDING`, `ERROR`.
- [ ] Protobuf `ExpressionState` remains **per-intent execution status** with existing numeric values.
- [ ] Do not require one-to-one synchronization of ConversationState and RobotExpressionMode.
- [ ] Do not infer hardware action from a conversation state transition or accepted intent.
- [ ] Test Core rejection/cancellation while AI conversation continues normally.

**Gate F:** No state enum is conflated with another layer's state machine.

## 7. Documentation Synchronization (P1)

- [ ] Update `robot/docs/GRPC_API.md` with routing, field numbers, cancellation, playback, state distinctions and failure handling.
- [ ] Remove obsolete statements claiming `robot/proto/` is empty or that expression fields still need to be created.
- [ ] Update root `CLAUDE.md` and `robot/CLAUDE.md` to prohibit AI Server direct Core/Vision access.
- [ ] Update `ai-agent/CLAUDE.md` and `ai-agent/docs/COMPANION_BEHAVIOR_ARCHITECTURE.md` if workflow, ownership or cancellation behavior changes.
- [ ] Update `robot/proto/README.md` with build/regeneration instructions and architecture-specific generated output rules.
- [ ] Ensure diagrams match real gRPC server/client roles and ROS 2 hardware ownership.
- [ ] Cross-check actual code/config names against docs; do not silently rename topics, devices or ports.

**Gate G:** Source, `.proto`, generated bindings, docs and tests describe the same behavior.

## 8. Build and Integration Validation

- [ ] Run documented proto compile/build targets in a clean environment.
- [ ] Run C++/Python unit tests for message mapping and cancellation registries.
- [ ] Run mock integration tests: AI Server <-> Gateway <-> Core, and Gateway <-> Vision.
- [ ] Verify no AI Server direct Core/Vision connections in code or deployment configuration.
- [ ] Validate Compose configuration and gRPC address reachability for the actual network mode.
- [ ] Test queue pressure, deadlines, authorization failures, retry backoff and connection loss.
- [ ] Test amd64 logic locally; validate arm64 image build separately. Do not claim Raspberry Pi runtime validation from PC tests.
- [ ] Document measured outcomes and unresolved hardware-only tests.

**Gate H:** Software integration is validated without any unapproved physical actuation.

## 9. Final Report Template

```text
Implementation status: [not started / partial / complete]
Architecture audit: [pass / blocked]
Proto compilation: [pass / fail / not run]
Generated bindings: [C++ / Python; locations]
Unit tests: [commands, pass/fail]
Integration tests: [commands, pass/fail]
Hardware tests: [not run unless explicitly approved]
Changed files: [...]
Contract differences: [...]
Open decisions / blockers: [...]
Next safe implementation step: [...]
```

**Stop rule:** Do not begin LangGraph Cognitive Layer integration until Gates A–G are satisfied and Gate H has at least a successful mock integration test. Do not claim full implementation or hardware validation solely because `.proto` files and documentation exist.
