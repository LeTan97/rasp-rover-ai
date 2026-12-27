# Voice Service Architecture

## 1. Purpose

This document defines the architecture, responsibilities, interfaces, resource requirements, and implementation guidelines for the RaspRover Voice Service.

The Voice Service enables natural voice interaction between users and RaspRover.

Core capabilities:

1. Speech-to-Text (STT).
2. Text-to-Speech (TTS).
3. Voice Activity Detection (VAD).
4. Audio streaming and buffering.
5. Vietnamese speech recognition and synthesis.
6. Conversation interruption and response cancellation.
7. Integration with LangGraph.
8. Low-latency audio communication between the Raspberry Pi and AI Server.

The Voice Service runs on the PC AI Server.

The Raspberry Pi 5 is responsible for microphone capture, speaker playback, audio device management, and real-time audio transport.

## 2. Architectural Principles

- Voice processing must be independent of LangGraph execution.
- Audio capture and playback must remain responsive even when the LLM is busy.
- STT, TTS, and VAD must be independent modules.
- Support streaming audio whenever the selected model permits it.
- Do not send microphone audio to external services unless explicitly configured and authorized.
- Keep audio buffers bounded.
- Support interruption while TTS is playing.
- Prevent old audio from being played after a conversation has been interrupted.
- Support Vietnamese as the primary language.
- Allow future multilingual support.
- Coordinate GPU usage with LLM and Face Vision services.
- Do not make physical audio operations without following the project's hardware approval policy.

## 3. Deployment Architecture

### 3.1 Raspberry Pi 5

The Pi runs `rasprover_ai_gateway`, which owns audio hardware access.

Responsibilities:

- Capture audio from the microphone.
- Play audio through the speaker.
- Convert audio into the agreed PCM format.
- Send microphone audio to the AI Server.
- Receive synthesized audio from the AI Server.
- Manage local audio buffers.
- Handle playback interruption.
- Report audio device status.

The Gateway must not require ROS 2 or `rclpy`.

### 3.2 PC AI Server

The PC runs `rasprover_voice`.

Responsibilities:

- Receive audio streams.
- Perform VAD.
- Run STT.
- Normalize recognized text.
- Send user utterances to LangGraph.
- Receive text responses from LangGraph.
- Run TTS.
- Stream generated audio back to the Pi.
- Manage voice session state.

### 3.3 System Diagram

```text
RASPBERRY PI 5
+-----------------------------------------+
| rasprover_ai_gateway                    |
|                                         |
| Microphone                              |
|    |                                    |
| Audio Capture                           |
|    |                                    |
| PCM16 Encoding                          |
|    |                                    |
| gRPC Audio Stream                       |
|                                         |
| Speaker                                 |
|    ^                                    |
| Audio Playback                          |
|    ^                                    |
| PCM Audio Buffer                        |
+-------------------+---------------------+
                    |
                    | gRPC bidirectional
                    |
PC AI SERVER        v
+-----------------------------------------+
| rasprover_voice                         |
|                                         |
| Audio Receiver                          |
|    |                                    |
| VAD                                     |
|    |                                    |
| STT                                     |
|    |                                    |
| Transcript                              |
|    |                                    |
| LangGraph Integration                   |
|    |                                    |
| Assistant Response                      |
|    |                                    |
| TTS                                     |
|    |                                    |
| Audio Streaming                         |
+-------------------+---------------------+
                    |
                    v
              LangGraph Agent
```

## 4. Technology Stack

| Component | Technology |
|---|---|
| Language | Python 3.12 |
| API | gRPC |
| Audio format | PCM16 |
| Audio sample rate | 16 kHz |
| Audio channels | Mono |
| VAD | Silero VAD |
| STT | PhoWhisper / faster-whisper |
| TTS | VieNeu-TTS |
| Agent orchestration | LangGraph |
| Database | PostgreSQL |
| Container | Docker |
| Audio hardware | ALSA on Raspberry Pi |

Model choices are initial recommendations and must be validated against actual model availability, license terms, and performance.

## 5. Audio Format and Transport

### 5.1 Standard Audio Format

Use the following initial transport format:

```yaml
audio:
  encoding: PCM_S16LE
  sample_rate: 16000
  channels: 1
  sample_width_bits: 16
  frame_duration_ms: 20
  bytes_per_frame: 640
```

A 20 ms frame at 16 kHz mono PCM16 contains:

```text
16000 samples/second * 0.020 seconds = 320 samples

320 samples * 2 bytes = 640 bytes
```

This format is suitable for voice transport and VAD.

The Gateway may use a different native audio format internally, but it must convert to the agreed transport format.

### 5.2 Audio Chunk Requirements

Each audio chunk should include:

- Session ID.
- Sequence number.
- Timestamp.
- Audio format metadata.
- PCM payload.

Use bounded queues and reject or discard obsolete audio when processing falls behind.

Do not allow audio buffers to grow indefinitely.

### 5.3 Audio Latency

The system should minimize delay between:

1. User speaking.
2. VAD detecting speech.
3. STT producing a transcript.
4. LangGraph generating a response.
5. TTS generating audio.
6. Speaker playback.

Measure latency separately for every stage.

Do not assume that streaming transport automatically means streaming inference. The selected STT and TTS models must actually support the intended streaming behavior.

## 6. Voice Activity Detection

### 6.1 Responsibilities

VAD determines whether incoming audio contains speech.

It should:

- Detect speech start.
- Detect speech continuation.
- Detect speech end.
- Ignore extended silence.
- Reduce unnecessary STT processing.
- Support configurable sensitivity.
- Handle background noise.

Use Silero VAD initially.

### 6.2 Initial Configuration

```yaml
vad:
  enabled: true
  model: silero
  sample_rate: 16000
  threshold: 0.50
  min_speech_duration_ms: 250
  min_silence_duration_ms: 500
  speech_pad_ms: 200
  max_speech_duration_seconds: 30
```

These values are starting points and must be calibrated using the actual microphone and environment.

### 6.3 VAD State Machine

```text
IDLE
 |
 | Speech detected
 v
SPEAKING
 |
 | Silence detected
 v
END_OF_SPEECH
 |
 | Segment finalized
 v
TRANSCRIPTION_PENDING
 |
 v
IDLE
```

VAD must not interpret every sound as a speech command.

## 7. Speech-to-Text (STT)

### 7.1 Responsibilities

STT converts user speech into text.

The system must:

- Support Vietnamese.
- Support punctuation restoration where available.
- Handle natural conversational speech.
- Support configurable language detection.
- Return timestamps where supported.
- Report confidence or quality indicators when available.
- Distinguish empty or unusable audio from a valid transcript.

### 7.2 Initial Model

Use PhoWhisper with faster-whisper as the initial STT implementation.

The STT module must be replaceable without changing the rest of the Voice Service API.

### 7.3 STT Configuration

```yaml
stt:
  provider: faster_whisper
  model: medium
  language: vi
  task: transcribe
  device: auto
  compute_type: auto
  beam_size: 5
  vad_filter: false
  max_audio_duration_seconds: 30
```

VAD is handled by the dedicated VAD module. Avoid unintentionally applying two incompatible segmentation policies.

The model size, compute type, and language configuration must be benchmarked with actual Vietnamese audio.

### 7.4 STT Result

Example:

```json
{
  "session_id": "session_001",
  "utterance_id": "utterance_001",
  "text": "Xin chào RaspRover",
  "language": "vi",
  "is_final": true,
  "start_timestamp_ms": 1200,
  "end_timestamp_ms": 2800
}
```

Partial transcripts may be emitted if supported by the selected implementation.

Do not present partial transcripts as final user commands.

### 7.5 STT Error Handling

Handle:

- Empty audio.
- Background noise.
- Unsupported or uncertain language.
- Model inference errors.
- Audio stream interruption.
- Invalid audio format.
- Excessively long utterances.

If transcription fails, do not send fabricated text to LangGraph.

## 8. Text-to-Speech (TTS)

### 8.1 Responsibilities

TTS converts assistant responses into speech.

It should:

- Support natural Vietnamese speech.
- Support configurable voice settings.
- Support sentence-level generation where practical.
- Return audio in the agreed output format.
- Support cancellation.
- Avoid playing obsolete speech after an interruption.

### 8.2 Initial Model

Use VieNeu-TTS as the initial Vietnamese TTS implementation.

The TTS provider must be replaceable without changing the Gateway protocol.

### 8.3 TTS Configuration

```yaml
tts:
  provider: vie_neu
  model: v3_turbo
  language: vi
  sample_rate: 24000
  output_format: PCM_S16LE
  channels: 1
  streaming: true
  voice_id: default
```

The actual sample rate and streaming support must be verified against the selected VieNeu-TTS model and runtime.

If the model does not stream audio natively, implement sentence-level generation and stream completed audio chunks to the Pi.

### 8.4 TTS Output

The service must include:

- Session ID.
- Utterance ID.
- Playback ID.
- Sequence number.
- Sample rate.
- Audio payload.
- End-of-stream indicator.

Do not assume that the model output sample rate matches the Pi's speaker hardware format. Resample where necessary.

## 9. Voice Session Management

Each conversation should have a voice session.

Suggested session states:

- `IDLE`
- `LISTENING`
- `PROCESSING`
- `THINKING`
- `SPEAKING`
- `INTERRUPTED`
- `ERROR`

### 9.1 Session Lifecycle

```text
IDLE
 |
 v
LISTENING
 |
 v
PROCESSING
 |
 v
THINKING
 |
 v
SPEAKING
 |
 +-------> LISTENING
 |
 +-------> INTERRUPTED
 |
 +-------> ERROR
```

Session state must be explicit and synchronized between the AI Server and Gateway.

## 10. Barge-in and Interruption

Barge-in allows the user to interrupt RaspRover while it is speaking.

This is important for natural interaction.

### 10.1 Required Behavior

When speech is detected while the robot is speaking:

1. Detect the user's speech.
2. Cancel or stop the current TTS generation.
3. Send a playback cancellation event to the Gateway.
4. Flush audio buffers belonging to the cancelled playback.
5. Stop speaker playback.
6. Start processing the new user utterance.
7. Ignore late audio chunks from the cancelled playback.

### 10.2 Playback Identification

Every generated response must have a unique `playback_id`.

Audio chunks with an obsolete playback ID must be discarded.

This prevents old audio from being played after cancellation.

### 10.3 Safety

Stopping audio playback must not affect motor emergency stop or hardware safety mechanisms.

Voice interruption is not a substitute for robot emergency stop.

## 11. gRPC API

The Voice Service should integrate with the existing AI session gRPC architecture.

Suggested service:

```protobuf
service VoiceService {
  rpc StreamAudio(stream AudioMessage)
      returns (stream VoiceMessage);

  rpc Transcribe(TranscribeRequest)
      returns (TranscribeResponse);

  rpc Synthesize(SynthesizeRequest)
      returns (stream AudioChunk);

  rpc CancelPlayback(CancelPlaybackRequest)
      returns (CancelPlaybackResponse);

  rpc GetVoiceStatus(VoiceStatusRequest)
      returns (VoiceStatusResponse);
}
```

The main runtime path should use bidirectional streaming.

Unary transcription and synthesis endpoints are useful for testing and offline operations.

### 11.1 Audio Message

```protobuf
message AudioMessage {
  string session_id = 1;
  uint64 sequence_number = 2;
  int64 timestamp_ms = 3;
  uint32 sample_rate = 4;
  uint32 channels = 5;
  bytes pcm_data = 6;
}
```

### 11.2 Voice Message

```protobuf
message VoiceMessage {
  string session_id = 1;
  string utterance_id = 2;
  string playback_id = 3;
  string message_type = 4;
  string text = 5;
  uint64 sequence_number = 6;
  uint32 sample_rate = 7;
  bytes pcm_data = 8;
  bool is_final = 9;
}
```

Possible message types:

- `VAD_SPEECH_STARTED`
- `VAD_SPEECH_ENDED`
- `STT_PARTIAL`
- `STT_FINAL`
- `TTS_STARTED`
- `TTS_AUDIO`
- `TTS_COMPLETED`
- `PLAYBACK_CANCELLED`
- `VOICE_ERROR`

### 11.3 Protocol Requirements

- Include session IDs in every message.
- Use sequence numbers to detect missing or duplicated chunks.
- Include timestamps.
- Bound message and queue sizes.
- Support cancellation.
- Discard stale audio.
- Handle reconnects.
- Avoid blocking STT while sending TTS.
- Do not send audio data to LangGraph directly.

## 12. LangGraph Integration

LangGraph receives text, not raw PCM audio.

Suggested flow:

```text
Microphone Audio
      |
      v
VAD
      |
      v
STT
      |
      v
Final Transcript
      |
      v
LangGraph Agent
      |
      v
Assistant Text Response
      |
      v
TTS
      |
      v
Speaker Playback
```

The Voice Service should expose a clean interface:

```python
async def transcribe_audio(
    audio: bytes,
    session_id: str
) -> TranscriptionResult:
    ...

async def synthesize_text(
    text: str,
    session_id: str
) -> AsyncIterator[AudioChunk]:
    ...

async def cancel_playback(
    playback_id: str
) -> None:
    ...
```

The LangGraph layer should not manage ALSA devices or raw audio buffers.

### 12.1 Conversation Context

Pass the following information to LangGraph:

- Transcript text.
- Session ID.
- Utterance ID.
- Language.
- Timestamp.
- Relevant transcription quality metadata.

Do not automatically persist all raw audio or full voice recordings in PostgreSQL.

## 13. PostgreSQL and Persistence

PostgreSQL is the primary persistent database.

Voice processing should remain primarily stateless.

Recommended optional tables:

### 13.1 voice_sessions

```text
id                  UUID PRIMARY KEY
status              TEXT NOT NULL
language            TEXT
started_at          TIMESTAMPTZ NOT NULL
ended_at            TIMESTAMPTZ NULL
```

### 13.2 voice_utterances

```text
id                  UUID PRIMARY KEY
session_id          UUID NOT NULL
speaker_role        TEXT NOT NULL
transcript          TEXT
language            TEXT
created_at          TIMESTAMPTZ NOT NULL
```

### 13.3 voice_preferences

```text
id                  UUID PRIMARY KEY
person_id           UUID NULL
language            TEXT NOT NULL
voice_id            TEXT NOT NULL
speech_rate         REAL
updated_at          TIMESTAMPTZ NOT NULL
```

Only persist transcripts and session history according to user preferences and retention policy.

Raw audio storage must be disabled by default.

If audio recording is explicitly enabled for debugging or enrollment, require appropriate permission and configure a short retention period.

## 14. GPU Resource Management

The Voice Service shares the 16GB NVIDIA GPU with:

- Gemma LLM inference.
- Face Vision.
- Other AI services.

Do not assume all models can remain loaded on GPU simultaneously.

### 14.1 Initial Resource Estimates

Indicative planning estimates:

| Component | Estimated VRAM |
|---|---:|
| PhoWhisper medium | 1.5–3 GB |
| VAD | Minimal |
| Vietnamese TTS | 0.5–1.5 GB |
| Audio buffers and runtime | 0.1–0.5 GB |
| Total Voice Service | Approximately 2–5 GB |

These are approximate deployment budgets, not measured guarantees. Actual VRAM usage depends on model precision, framework, model loading behavior, batch size, sequence length, and CUDA context overhead.

### 14.2 GPU Priority

Suggested priority:

1. LLM inference.
2. STT for active user utterances.
3. Face Detection.
4. TTS for active responses.
5. Face Recognition.
6. Background processing.

STT and TTS priorities may be adjusted depending on latency requirements.

### 14.3 CPU Fallback

Support CPU execution for:

- VAD.
- STT when GPU memory is constrained.
- TTS when GPU memory is constrained.

CPU fallback must be configurable.

The service must report which execution provider is actually being used.

### 14.4 Resource Controls

```yaml
