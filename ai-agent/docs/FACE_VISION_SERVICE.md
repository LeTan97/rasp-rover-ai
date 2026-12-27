# Face Vision Service

## 1. Purpose

This document defines the architecture, responsibilities, interfaces, resource requirements, and implementation guidelines for the RaspRover Face Vision Service.

The service provides three core capabilities:

1. Face Detection — detect faces in camera frames.
2. Face Tracking — maintain temporary identities across consecutive frames.
3. Face Recognition — identify previously enrolled people using face embeddings.

The service runs on the PC-based AI Server, which has an NVIDIA GPU with 16GB VRAM.

The Raspberry Pi 5 is responsible for camera capture and video transmission. It must not perform computationally expensive face detection or recognition.

The Face Vision Service integrates with:

- RaspRover Vision on the Raspberry Pi.
- The AI Server gRPC infrastructure.
- PostgreSQL.
- LangGraph Agent Orchestration.
- The AI Server GPU Resource Manager.

## 2. Architecture Overview

### 2.1 Deployment Architecture

The Face Vision Service runs as an independent Docker container on the PC AI Server.

```text
RASPBERRY PI 5
+----------------------------------+
| rasprover_vision                 |
|                                  |
| USB Camera                       |
|   -> Capture                     |
|   -> JPEG Encoding               |
|   -> gRPC Video Stream           |
+----------------+-----------------+
                 |
                 | gRPC
                 v
PC AI SERVER
+-------------------------------------------+
| rasprover_face_vision                     |
|                                           |
| Frame Receiver                            |
|      |                                    |
| Face Detector (SCRFD)                     |
|      |                                    |
| Face Alignment                            |
|      |                                    |
| Face Tracker (ByteTrack)                  |
|      |                                    |
| Recognition Scheduler                     |
|      |                                    |
| Face Recognizer (ArcFace)                 |
|      |                                    |
| Identity Matcher                          |
|      |                                    |
| Face Event Publisher                      |
+-------------------+-----------------------+
                    |
          +---------+----------+
          |                    |
          v                    v
+-------------------+  +--------------------+
| PostgreSQL        |  | LangGraph Agent    |
|                   |  |                    |
| Persons           |  | Face Events        |
| Face Samples      |  | Context Updates    |
| Enrollment Queue  |  | Conversation       |
+-------------------+  +--------------------+
```

### 2.2 Architectural Principles

- Face Vision must be independent of LangGraph execution.
- Face detection and tracking must not depend on LLM availability.
- Recognition must be scheduled independently from detection.
- LangGraph must receive structured face events, not raw video frames.
- Face embeddings must not be sent to LangGraph during normal operation.
- PostgreSQL is the authoritative persistent store for enrolled identities.
- Unknown faces must not automatically become enrolled identities.
- Unknown-face retention must follow explicit privacy and retention policies.
- GPU usage must be coordinated with other AI services.

## 3. Technology Stack

| Component | Technology |
|---|---|
| Language | Python 3.12 |
| Face Detection | InsightFace SCRFD |
| Face Alignment | Five-point facial landmarks |
| Face Recognition | InsightFace ArcFace |
| Face Tracking | ByteTrack |
| Inference Runtime | ONNX Runtime |
| GPU Acceleration | NVIDIA CUDA Execution Provider |
| API | gRPC |
| Database | PostgreSQL |
| Vector Search | pgvector, optional |
| Container | Docker |
| Agent Integration | LangGraph |

### 3.1 Model Licensing

Before downloading or deploying any pretrained model, verify its license and redistribution terms.

InsightFace source code is MIT licensed, but pretrained models distributed through its model zoo may have separate non-commercial restrictions.

Do not assume that the license of the Python package also applies to its pretrained weights.

For commercial distribution, select model weights with appropriate commercial usage rights or obtain the necessary license.

## 4. Face Detection

### 4.1 Responsibilities

The detector must:

- Detect one or more faces in a frame.
- Return bounding boxes.
- Return detection confidence.
- Return five facial landmarks when available.
- Reject detections below the configured confidence threshold.
- Support configurable input resolution.
- Support GPU and CPU inference.

### 4.2 Initial Configuration

```yaml
detection:
  model: scrfd
  input_width: 640
  input_height: 640
  target_fps: 5
  min_confidence: 0.60
  min_face_size: 40
  max_faces: 10
  execution_provider: auto
```

These values are initial engineering defaults. They must be calibrated using the actual camera, lighting, distance, and expected environment.

The detector should support configurable processing resolution independently of the original camera resolution.

### 4.3 Detection Output

Each detection should contain:

```json
{
  "bbox": {
    "x": 210,
    "y": 90,
    "width": 120,
    "height": 140
  },
  "confidence": 0.94,
  "landmarks": [
    [240, 130],
    [290, 130],
    [265, 155],
    [245, 180],
    [285, 180]
  ]
}
```

Coordinates must use the original camera frame coordinate system after any required scaling.

## 5. Face Tracking

### 5.1 Responsibilities

The tracker must:

- Associate detections across frames.
- Maintain temporary track IDs.
- Handle short periods of occlusion.
- Detect when a face leaves the camera view.
- Expire stale tracks.
- Avoid unnecessary recognition requests for an existing track.

Use ByteTrack initially.

Tracking must not depend on persistent person identities.

### 5.2 Track Lifecycle

```text
NEW
 |
 v
TENTATIVE
 |
 v
CONFIRMED
 |
 +-------> LOST
 |           |
 |           +-------> CONFIRMED
 |           |
 |           +-------> EXPIRED
 |
 +-------> EXPIRED
```

Recommended states:

- `TENTATIVE`: recently detected, not yet stable.
- `CONFIRMED`: stable track with sufficient observations.
- `LOST`: temporarily missing from the frame.
- `EXPIRED`: track removed after its retention period.

### 5.3 Track Identity

A `track_id` is temporary and must not be treated as a person's permanent identity.

Example:

```json
{
  "track_id": 17,
  "track_state": "CONFIRMED",
  "first_seen_at": "2026-12-24T10:00:00Z",
  "last_seen_at": "2026-12-24T10:00:02Z",
  "person_id": null
}
```

A track may later be associated with an enrolled `person_id`.

A person may receive a new `track_id` after leaving and re-entering the camera view.

## 6. Face Recognition

### 6.1 Responsibilities

The recognizer must:

1. Receive a suitable face crop.
2. Align the face using facial landmarks.
3. Generate a normalized face embedding.
4. Compare the embedding with enrolled face samples.
5. Return the best candidate and similarity score.
6. Return `unknown` when the matching criteria are not satisfied.

### 6.2 Recognition Scheduler

Recognition must not run on every video frame.

A recognition request should be triggered when:

- A track becomes confirmed.
- The face is sufficiently large.
- Image quality is acceptable.
- The face is not excessively blurred.
- The face pose is suitable.
- The track has not recently been recognized.
- The track has no sufficiently reliable identity.

Recognition should be rate-limited per track.

Initial configuration:

```yaml
recognition:
  model: arcface
  max_requests_per_track_per_second: 1
  min_face_size: 80
  min_detection_confidence: 0.70
  min_quality_score: 0.60
  require_multiple_observations: true
  min_observations: 3
  min_identity_consistency: 2
  unknown_threshold: configurable
```

The quality score and thresholds must be calibrated against real camera samples.

### 6.3 Matching Strategy

Use cosine similarity between normalized embeddings.

For normalized vectors:

```text
similarity = dot(embedding_a, embedding_b)
```

Do not use an arbitrary similarity threshold as a universal identity guarantee.

Thresholds must be calibrated using:

- Genuine matches.
- Different-person comparisons.
- Different lighting conditions.
- Different face angles.
- Different camera distances.
- The desired false acceptance and false rejection rates.

Use multiple enrolled samples per person when appropriate.

A recognition result should include:

- Candidate person ID.
- Similarity score.
- Model version.
- Quality information.
- Recognition timestamp.

### 6.4 Identity States

Supported identity states:

- `KNOWN`: matched to an enrolled person with sufficient confidence.
- `UNKNOWN`: no enrolled person meets the configured matching criteria.
- `PENDING_REVIEW`: a possible identity exists but requires additional validation.
- `UNAVAILABLE`: recognition could not be completed.

Never treat `UNKNOWN` as a database error.

## 7. Unknown Face Handling and Enrollment

### 7.1 Default Policy

RaspRover should be able to remember that an unknown person was seen during the current session without permanently storing their biometric data.

By default:

- Keep the temporary track in memory.
- Do not automatically create a permanent person record.
- Do not persist face embeddings for unknown people.
- Do not store raw face images.
- Do not send unknown-face images to external AI services.
- Do not infer a person's identity from contextual information.

If the user wants to enroll an unknown person, the system must request the necessary consent and explicitly initiate enrollment.

### 7.2 Unknown Face Event

Example:

```json
{
  "event_type": "FACE_UNKNOWN",
  "camera_id": "front_camera",
  "track_id": 17,
  "timestamp": "2026-12-24T10:00:02Z",
  "confidence": 0.94,
  "requires_enrollment": false
}
```

This event must not contain a raw image or face embedding.

### 7.3 Optional Unknown Face Review

The system may support an optional enrollment workflow.

When the user explicitly enables this workflow:

1. Detect an unknown face.
2. Create a temporary review item.
3. Request user permission before retaining an image or biometric embedding.
4. If permission is granted, collect suitable samples.
5. Ask the user to identify the person.
6. Obtain confirmation that the person has agreed to enrollment.
7. Create the person record.
8. Generate and store approved face embeddings.
9. Delete temporary enrollment material according to the retention policy.

If consent is denied or not obtained, discard the temporary material.

Do not retain an unknown person's face merely because the user wants to review it later.

### 7.4 Enrollment API

`EnrollPerson` should require:

- Display name.
- Enrollment source.
- Consent status and provenance.
- Approved face samples.
- Enrollment timestamp.

Enrollment must fail if the required consent and authorization checks are missing.

Example:

```json
{
  "display_name": "Alice",
  "consent": {
    "granted": true,
    "source": "explicit_enrollment",
    "recorded_at": "2026-12-24T10:10:00Z"
  }
}
```

This is an API example, not a substitute for the actual consent workflow.

## 8. PostgreSQL Data Model

PostgreSQL is the authoritative persistent store for face identity information.

Use pgvector only when vector search is useful for the expected number of enrolled identities.

### 8.1 persons

Stores enrolled identities.

Suggested fields:

```text
id                  UUID PRIMARY KEY
display_name        TEXT NOT NULL
status              TEXT NOT NULL
created_at          TIMESTAMPTZ NOT NULL
updated_at          TIMESTAMPTZ NOT NULL
deleted_at          TIMESTAMPTZ NULL
```

Possible statuses:

- `ACTIVE`
- `DISABLED`
- `DELETED`

### 8.2 face_samples

Stores approved biometric embeddings.

Suggested fields:

```text
id                  UUID PRIMARY KEY
person_id           UUID REFERENCES persons(id)
embedding           VECTOR(dimension)
model_name          TEXT NOT NULL
model_version       TEXT NOT NULL
quality_score       REAL
created_at          TIMESTAMPTZ NOT NULL
consent_reference   TEXT NOT NULL
```

The embedding dimension must match the selected recognition model.

Do not assume every ArcFace model produces the same embedding dimension.

### 8.3 face_enrollments

Stores enrollment workflow metadata.

Suggested fields:

```text
id                  UUID PRIMARY KEY
person_id           UUID NULL
status              TEXT NOT NULL
consent_status      TEXT NOT NULL
consent_source      TEXT
created_at          TIMESTAMPTZ NOT NULL
completed_at        TIMESTAMPTZ NULL
expires_at          TIMESTAMPTZ NULL
```

Temporary enrollment records must expire automatically.

### 8.4 face_recognition_events

Optional audit table.

Suggested fields:

```text
id                  UUID PRIMARY KEY
person_id           UUID NULL
camera_id           TEXT NOT NULL
event_type          TEXT NOT NULL
similarity_score    REAL NULL
model_version       TEXT NOT NULL
created_at          TIMESTAMPTZ NOT NULL
```

Do not store raw frames or embeddings in recognition event logs.

Recognition history must have a configurable retention policy.

### 8.5 Database Security

- Encrypt sensitive data at rest where supported.
- Restrict database access to authorized services.
- Use separate database roles for Face Vision.
- Do not expose PostgreSQL directly to public networks.
- Avoid logging face embeddings.
- Support deletion of all face samples belonging to a person.
- Ensure database backups follow the same access and retention policies.

## 9. gRPC API

Face Vision should expose a dedicated gRPC service.

Suggested service:

```protobuf
service FaceVisionService {
  rpc GetFaceVisionStatus(StatusRequest)
      returns (StatusResponse);

  rpc StreamFaceEvents(FaceEventRequest)
      returns (stream FaceEvent);

  rpc GetCurrentTracks(TrackRequest)
      returns (TrackList);

  rpc EnrollPerson(EnrollPersonRequest)
      returns (EnrollPersonResponse);

  rpc DeletePerson(DeletePersonRequest)
      returns (DeletePersonResponse);

  rpc ListEnrolledPersons(PersonListRequest)
      returns (PersonListResponse);

  rpc SetRecognitionConfig(RecognitionConfigRequest)
      returns (RecognitionConfigResponse);
}
```

### 9.1 Face Event

Suggested fields:

```protobuf
message FaceEvent {
  string event_id = 1;
  string event_type = 2;
  string camera_id = 3;
  string track_id = 4;
  string person_id = 5;
  string display_name = 6;
  float detection_confidence = 7;
  float similarity_score = 8;
  int64 timestamp_ms = 9;
  BoundingBox bounding_box = 10;
}
```

Fields that do not apply to an event should be omitted or left unset.

Normal face events must not include embeddings or raw image data.

### 9.2 Event Types

- `FACE_DETECTED`
- `FACE_TRACK_STARTED`
- `FACE_TRACK_UPDATED`
- `FACE_RECOGNIZED`
- `FACE_UNKNOWN`
- `FACE_TRACK_LOST`
- `FACE_TRACK_EXPIRED`
- `FACE_RECOGNITION_FAILED`

### 9.3 Event Delivery

- Include event IDs for deduplication.
- Include timestamps.
- Use bounded queues.
- Do not block video processing while waiting for LangGraph.
- Drop obsolete tracking updates under overload.
- Preserve important recognition and track lifecycle events when possible.
- Support reconnection and event resubscription.
- Avoid replaying stale events as if they were new observations.

## 10. LangGraph Integration

LangGraph must consume structured Face Vision events.

It must not execute face detection or recognition directly.

Suggested tools:

- `get_current_faces`
- `get_person_profile`
- `get_face_vision_status`
- `request_person_enrollment`
- `delete_enrolled_person`

LangGraph may use face identity as conversational context.

Example:

```text
FACE_RECOGNIZED
    |
    v
LangGraph Event Handler
    |
    v
Load person profile
    |
    v
Update conversation context
    |
    v
Determine whether a greeting is appropriate
    |
    v
Generate response
```

Important restrictions:

- A face recognition event does not authorize physical robot movement.
- Recognition results must not directly trigger motor or gimbal commands.
- Identity uncertainty must be preserved.
- LangGraph must not invent a person's name.
- Enrollment and deletion must require explicit user authorization.

## 11. GPU Resource Management

The Face Vision Service shares the PC GPU with:

- LLM inference.
- Other AI services.
- Potential future computer vision workloads.

GPU allocation must therefore be controlled.

### 11.1 Expected Resource Budget

Initial engineering estimates for one camera:

| Resource | Estimated usage |
|---|---:|
| Face Vision VRAM | 0.5–1.5 GB |
| Face Vision system RAM | 1–3 GB |
| CPU | 1–3 cores |
| Detection frequency | 5–10 FPS |
| Recognition frequency | Event-driven, rate-limited |

Actual consumption depends on model architecture, input dimensions, ONNX Runtime, CUDA version, number of faces, and inference concurrency.

These figures are planning estimates, not measured performance guarantees.

### 11.2 GPU Priority

Suggested priority:

1. LLM inference.
2. Face Detection.
3. Face Recognition.
4. Non-critical background vision tasks.

Recognition may be delayed or moved to CPU when GPU memory is constrained.

### 11.3 Runtime Requirements

- Support CUDA Execution Provider.
- Support CPU Execution Provider.
- Verify the actual execution provider at startup.
- Expose GPU memory usage.
- Expose inference latency.
- Expose dropped frame counters.
- Limit concurrent inference requests.
- Avoid unbounded frame queues.
- Support configurable inference resolution and FPS.

Do not assume that model initialization on CUDA guarantees all operations are executing on GPU.

### 11.4 Initial GPU Configuration

```yaml
gpu:
  enabled: true
  provider: auto
  max_memory_target_mb: 1200
  allow_cpu_fallback: true
  recognition_priority: low
  max_concurrent_inference: 1
```

The memory target is an operational target, not a guaranteed hard CUDA allocation limit. Enforce resource limits using supported runtime and deployment mechanisms, and verify actual memory consumption.

## 12. Performance and Backpressure

The camera may produce more frames than Face Vision can process.

The service must prioritize recent frames.

Recommended initial configuration:

```yaml
pipeline:
  input_fps: 20
  detection_fps: 5
  tracking_fps: 5
  max_frame_queue: 2
  drop_old_frames: true
  max_active_tracks: 10
```

Tracking initially operates on detector results at 5 FPS. If smoother tracking is required, increase detection frequency or add an optical-flow/motion-based tracking stage. Do not claim 20 FPS tracking when the tracker only receives 5 FPS detections.

The system must:

- Prefer recent frames over stale frames.
- Avoid accumulating seconds of video backlog.
- Keep inference queues bounded.
- Isolate video reception from inference execution.
- Apply rate limits per track.
- Record dropped frames and processing latency.

## 13. Docker Deployment

Suggested directory:

```text
ai-server/
├── docker-compose.yml
├── docs/
│   └── FACE_VISION_SERVICE.md
├── services/
│   └── face-vision/
│       ├── Dockerfile
│       ├── pyproject.toml
│       ├── models/
│       └── src/
│           └── face_vision/
│               ├── receiver/
│               ├── detector/
│               ├── tracker/
│               ├── recognizer/
│               ├── scheduler/
│               ├── identity/
│               ├── repository/
│               ├── grpc_server/
│               ├── events/
│               └── config/
└── proto/
    └── face_vision.proto
```

Suggested Compose service:

```yaml
services:
  rasprover_face_vision:
    build:
      context: ./services/face-vision
    container_name: rasprover_face_vision
    restart: unless-stopped

    environment:
      DATABASE_URL: ${FACE_VISION_DATABASE_URL}
      FACE_VISION_CONFIG: /app/config/config.yaml

    volumes:
      - ./services/face-vision/models:/app/models:ro
      - ./services/face-vision/config:/app/config:ro

    depends_on:
      postgres:
        condition: service_healthy

    networks:
      - rasprover_ai_network

    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
```

Verify NVIDIA Container Toolkit and Compose GPU support on the host.

The service must also be able to start in CPU-only mode when GPU access is unavailable.

Do not expose the Face Vision gRPC port publicly.

## 14. Monitoring

Expose service health and metrics.

Required metrics:

```text
face_vision_frames_received_total
face_vision_frames_processed_total
face_vision_frames_dropped_total
face_vision_detection_latency_ms
face_vision_tracking_latency_ms
face_vision_recognition_latency_ms
face_vision_active_tracks
face_vision_recognition_requests_total
face_vision_unknown_faces_total
face_vision_gpu_memory_mb
face_vision_inference_provider
face_vision_database_errors_total
```

Log operational information without logging raw images or embeddings.

## 15. Privacy and Security

Face data is sensitive biometric information.

Mandatory rules:

1. Do not permanently store unknown-face images or embeddings by default.
2. Do not automatically enroll unknown people.
3. Require appropriate consent before enrollment.
4. Store consent provenance and enrollment metadata.
5. Allow authorized deletion of a person's identity and face samples.
6. Do not transmit embeddings to LangGraph during normal operation.
7. Do not send face images to external services unless separately authorized.
8. Apply configurable retention periods.
9. Protect the database with appropriate access controls.
10. Do not use face recognition as the sole basis for security-sensitive authorization.

Temporary face tracks must expire automatically.

Temporary review data must have a short configurable lifetime and must be deleted if enrollment is not authorized.

## 16. Testing Strategy

### Phase 1 — Offline Detection

- Use sample images.
- Validate bounding boxes.
- Validate landmarks.
- Measure detection latency.
- Test multiple faces.

### Phase 2 — Tracking

- Use prerecorded video.
- Validate track ID consistency.
- Test occlusion.
- Test people entering and leaving the frame.
- Test track expiration.

### Phase 3 — Recognition

- Register authorized test identities.
- Test genuine matches.
- Test unknown people.
- Test different lighting and viewing angles.
- Calibrate similarity thresholds.
- Measure false acceptance and false rejection rates.

### Phase 4 — Database

- Test enrollment.
- Test identity lookup.
- Test deletion.
- Test consent validation.
- Test retention cleanup.

### Phase 5 — gRPC Integration

- Stream camera frames from Raspberry Pi.
- Stream face events to the AI Server.
- Test reconnection.
- Test duplicate event handling.
- Test backpressure.

### Phase 6 — GPU Coexistence

- Run Face Vision while the LLM is loaded.
- Measure VRAM usage.
- Measure inference latency.
- Test CPU fallback.
- Test GPU memory pressure.
- Verify that Face Vision does not destabilize LLM inference.

### Phase 7 — Hardware Validation

Any test that opens the actual camera, captures frames, or streams live camera content must follow the project's Hardware Test Mode approval policy.

Refer to:

`robot/docs/REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md`

Do not start actual camera capture merely because the software test suite passes.

## 17. Implementation Milestones

Recommended implementation order:

1. Project skeleton and Docker environment.
2. gRPC frame receiver.
3. SCRFD detector.
4. ByteTrack integration.
5. Recognition scheduler.
6. ArcFace recognizer.
7. Identity matching.
8. PostgreSQL schema and repository.
9. Explicit enrollment workflow.
10. Face event gRPC API.
11. LangGraph integration.
12. GPU resource management.
13. Performance and reliability testing.

Each milestone must include unit tests and relevant integration tests.

## 18. Acceptance Criteria

The initial release is acceptable when:

- It can receive frames from RaspRover Vision.
- It detects multiple faces.
- It tracks faces across consecutive processed frames.
- It distinguishes temporary track IDs from persistent person IDs.
- It recognizes enrolled test identities under calibrated conditions.
- It returns `unknown` for unmatched faces.
- It does not persist unknown biometric data by default.
- It supports explicit enrollment and deletion.
- It stores enrolled identities in PostgreSQL.
- It publishes structured face events over gRPC.
- LangGraph can consume those events.
- It supports GPU and CPU execution.
- It can run alongside the LLM without destabilizing the AI Server.
- It exposes useful performance and health metrics.
- It follows the project's hardware approval and privacy policies.

---

## 19. Final Design Decisions

The following decisions define the initial RaspRover Face Vision implementation:

| Decision | Selection |
|---|---|
| Deployment location | PC AI Server |
| Service name | `rasprover_face_vision` |
| Detection | SCRFD |
| Tracking | ByteTrack |
| Recognition | ArcFace |
| Runtime | ONNX Runtime |
| GPU acceleration | CUDA with CPU fallback |
| Database | PostgreSQL |
| Vector search | pgvector, optional |
| Communication | gRPC |
| Agent integration | LangGraph |
| Unknown-face persistence | Disabled by default |
| Unknown-face enrollment | Explicit user authorization |
| Raw image retention | Disabled by default |
| GPU priority | Below LLM inference |

The Face Vision Service must remain independent, modular, privacy-conscious, and resource-aware. It must never directly control physical robot actuators.
