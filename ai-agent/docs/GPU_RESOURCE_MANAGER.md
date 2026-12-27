# GPU RESOURCE MANAGER

**Document:** `ai-server/docs/GPU_RESOURCE_MANAGER.md`  
**Project:** RaspRover AI Companion  
**Platform:** PC AI Server with NVIDIA RTX GPU (16GB VRAM)  
**Runtime:** Docker Compose  
**Language:** Python 3.12

---

## 1. Purpose

The GPU Resource Manager coordinates GPU resources across all AI services running on the PC AI Server.

It manages:

- GPU and VRAM monitoring.
- GPU workload admission and scheduling.
- Model loading and unloading coordination.
- Priority-based task execution.
- Dynamic Face Recognition frequency adjustment.
- GPU pressure detection and recovery.
- Service health monitoring.
- Resource usage metrics and event logging.

The Resource Manager is an independent infrastructure service.

It MUST NOT:
- Publish ROS 2 topics.
- Control motors or physical robot hardware.
- Bypass Robot Core safety mechanisms.
- Kill GPU processes without an explicit recovery policy.
- Unload a model while it is processing an active request.

## 2. Architecture

```text
PC AI SERVER
|
+-- GPU Resource Manager
|   |
|   +-- GPU Monitor
|   +-- Resource Scheduler
|   +-- Admission Controller
|   +-- Model Lifecycle Coordinator
|   +-- Face Recognition Controller
|   +-- Metrics and Event Logger
|
+-- LLM Service
|   +-- Gemma
|
+-- Voice Service
|   +-- STT
|   +-- TTS
|
+-- Face Vision Service
|   +-- Face Detection
|   +-- Face Tracking
|   +-- Face Recognition
|
+-- LangGraph AI Agent
|
+-- PostgreSQL
```

All services run as independent Docker containers.

The GPU Resource Manager runs on the PC AI Server, not on Raspberry Pi.

## 3. Technology Stack

| Component | Technology |
|---|---|
| Runtime | Python 3.12 |
| GPU monitoring | NVIDIA Management Library (NVML) |
| GPU metrics | pynvml |
| API | FastAPI |
| Internal communication | gRPC or HTTP |
| Scheduler | asyncio-based priority scheduler |
| Configuration | YAML |
| Metrics | Prometheus-compatible endpoint |
| Logging | Structured JSON |
| Deployment | Docker Compose |

Use the NVIDIA Container Toolkit to expose GPU monitoring capabilities to the container.

Do not expose the Docker socket to the Resource Manager.

## 4. GPU Monitoring

The GPU Monitor MUST collect:

- Total VRAM.
- Used VRAM.
- Free VRAM.
- GPU utilization.
- GPU temperature.
- GPU power consumption, when supported.
- GPU utilization per process, when supported.
- GPU memory usage per process, when supported.

Suggested sampling interval:

```yaml
monitoring:
  interval_seconds: 2
  history_retention_minutes: 30
```

The monitoring service must continue working even if one AI service becomes unavailable.

### 4.1 GPU Pressure Levels

Use both VRAM usage and GPU utilization to estimate system pressure.

Initial policy:

| Level | VRAM Usage | Action |
|---|---:|---|
| NORMAL | Below 75% | Normal scheduling |
| MODERATE | 75–85% | Reduce background workloads |
| HIGH | 85–92% | Strongly throttle Face Recognition |
| CRITICAL | Above 92% | Reject non-essential GPU jobs |
| EMERGENCY | Above 96% | Enter protective mode |

These thresholds are initial configuration values, not hardware guarantees.

Use hysteresis to avoid rapidly switching between pressure levels.

Suggested recovery thresholds:

- HIGH to MODERATE: below 82%.
- MODERATE to NORMAL: below 72%.
- CRITICAL to HIGH: below 88%.
- EMERGENCY to CRITICAL: below 92%.

Require the recovery condition to remain true for at least 10 seconds before lowering the pressure level.

A sudden CUDA out-of-memory error must trigger protective handling regardless of the current pressure level.

## 5. Workload Priority

Initial scheduling priorities:

| Priority | Workload | Behavior |
|---|---|---|
| P0 | Active voice interaction | Highest scheduling priority |
| P1 | LLM response generation | High priority |
| P2 | Voice TTS playback preparation | High priority |
| P3 | Face Detection and Tracking | Medium priority |
| P4 | Face Recognition | Adaptive background priority |
| P5 | Optional background tasks | Lowest priority |

Priority controls admission and scheduling decisions. It does not guarantee CUDA kernel preemption.

An active GPU operation may not be interrupted immediately.

The scheduler must support:
- Request deadlines.
- Bounded queues.
- Request cancellation.
- Per-service concurrency limits.
- Resource reservations.
- Queue timeout.
- Graceful degradation.

## 6. Resource Admission Control

Every GPU workload must declare its resource requirements before execution.

Example:

```yaml
workloads:
  llm:
    priority: 1
    reserved_vram_mb: 0
    max_concurrency: 1
    required: true

  voice_stt:
    priority: 0
    max_concurrency: 1
    required: true

  voice_tts:
    priority: 2
    max_concurrency: 1
    required: false

  face_detection:
    priority: 3
    max_concurrency: 1
    required: false

  face_recognition:
    priority: 4
    max_concurrency: 1
    required: false
```

VRAM reservations are logical scheduling budgets, not physical CUDA memory partitions.

The Resource Manager must use actual free VRAM and configured safety margins before admitting a workload.

A model that is already loaded should not be repeatedly loaded and unloaded for individual requests.

## 7. Dynamic Face Recognition Frequency Controller

This is a mandatory feature.

Face Detection and Tracking must remain independent from Face Recognition.

Face Detection and Tracking should continue operating at their configured rates whenever system resources permit.

Face Recognition must be adaptive.

### 7.1 Default Configuration

```yaml
face_recognition:
  enabled: true

  normal_interval_ms: 1000
  moderate_interval_ms: 2000
  high_interval_ms: 5000
  critical_interval_ms: 10000

  minimum_interval_ms: 500
  maximum_interval_ms: 30000

  max_faces_per_batch: 5
  max_concurrent_requests: 1

  skip_if_gpu_busy: true
  skip_if_track_already_recognized: true

  recognition_cooldown_seconds: 10
  track_result_cache_seconds: 30
```

These are initial policy values and must be tuned after profiling.

### 7.2 Frequency Policy

| GPU Pressure | Recognition Interval | Behavior |
|---|---:|---|
| NORMAL | 1 second | Normal recognition |
| MODERATE | 2 seconds | Reduced frequency |
| HIGH | 5 seconds | Strong throttling |
| CRITICAL | 10 seconds | Minimal recognition |
| EMERGENCY | Paused | Stop new recognition jobs |

The interval represents the minimum time between recognition attempts for the same eligible track, not a guaranteed global FPS.

The scheduler must also consider:
- Number of active face tracks.
- Number of unrecognized tracks.
- Face crop quality.
- Previous recognition results.
- Recognition confidence.
- GPU queue length.
- Available VRAM.

### 7.3 Recognition Event Logic

Face Recognition should be event-driven.

A recognition request can be created when:

1. A new face track becomes eligible.
2. A track has not been recognized before.
3. A previously recognized track has changed sufficiently.
4. A recognition result has expired and refresh is necessary.

Do not repeatedly recognize an unchanged face every frame.

Each track must maintain:

```python
class FaceRecognitionState:
    track_id: int
    last_attempt_timestamp: float
    last_success_timestamp: float | None
    last_identity_id: str | None
    last_confidence: float | None
    next_eligible_timestamp: float
    recognition_pending: bool
```

The Face Vision service owns this per-track state.

The Resource Manager controls the global recognition policy and sends configuration updates to Face Vision.

### 7.4 Adaptive Interval Algorithm

Start with the interval associated with the current GPU pressure level.

Then apply workload adjustments:

- If GPU utilization remains above 90%, increase the interval.
- If free VRAM falls below the configured safety margin, reject new recognition jobs.
- If recognition queue length exceeds its limit, discard stale recognition jobs.
- If there are no eligible tracks, do not submit recognition work.
- If a track has a stable identity result, apply its recognition cooldown.
- If GPU pressure remains NORMAL for a sustained period, gradually restore the normal interval.

Do not increase recognition frequency solely because GPU utilization is low.

Face recognition is useful only when there are eligible tracks and sufficiently good face crops.

### 7.5 Face Vision Configuration API

The Resource Manager must call:

```text
FaceVisionService.SetRecognitionConfig
```

Example:

```json
{
  "enabled": true,
  "interval_ms": 5000,
  "max_faces_per_batch": 3,
  "max_concurrent_requests": 1,
  "reason": "GPU_PRESSURE_HIGH"
}
```

Face Vision must acknowledge configuration changes.

Configuration changes must not interrupt an active inference operation.

When pressure reaches EMERGENCY, Face Vision must stop admitting new recognition jobs and preserve active detection/tracking where possible.

## 8. Model Lifecycle Management

The Resource Manager coordinates model lifecycle operations.

Supported operations:

- Request model load.
- Request model unload.
- Query model status.
- Reserve logical resource budget.
- Release logical resource budget.
- Request graceful model degradation.

Model lifecycle must be implemented through service-specific APIs.

Do not use `docker kill`, `kill -9`, or arbitrary process termination as a normal model management mechanism.

### 8.1 Model States

```text
UNLOADED
   |
   v
LOADING
   |
   v
READY
   |
   v
BUSY
   |
   v
READY
   |
   v
UNLOADING
   |
   v
UNLOADED
```

Failure state:

```text
LOADING / BUSY
       |
       v
      ERROR
       |
       v
  RECOVERY_PENDING
```

Model unload requests must wait until active requests finish or time out safely.

The LLM model should remain loaded during normal operation unless the operator explicitly changes the policy.

## 9. GPU Emergency Handling

When an emergency condition occurs:

1. Stop admitting new optional GPU jobs.
2. Pause Face Recognition.
3. Preserve active LLM and Voice requests where possible.
4. Notify all registered services.
5. Record GPU metrics and the triggering event.
6. Wait for memory pressure to recover.
7. Resume workloads gradually.
8. Report unrecoverable errors to the AI Agent and monitoring system.

The Resource Manager must not automatically restart every container after an OOM event.

Use service-specific health checks and recovery policies.

## 10. API

Expose an internal API.

Suggested endpoints:

```text
GET  /health
GET  /gpu/status
GET  /gpu/history
GET  /scheduler/status
GET  /scheduler/queue
GET  /models/status

POST /scheduler/submit
POST /scheduler/cancel

POST /models/load
POST /models/unload

POST /face-recognition/policy
GET  /face-recognition/policy
```

All endpoints must be internal to the Docker network or protected by authentication.

Do not expose the management API directly to the public internet.

## 11. Docker Deployment

Suggested directory:

```text
ai-server/
├── gpu-resource-manager/
│   ├── Dockerfile
│   ├── requirements.txt
│   ├── config/
│   │   └── gpu_policy.yaml
│   └── src/
│       ├── main.py
│       ├── gpu_monitor.py
│       ├── scheduler.py
│       ├── admission_controller.py
│       ├── model_manager.py
│       ├── face_controller.py
│       ├── service_registry.py
│       └── metrics.py
├── llm/
├── voice/
├── face-vision/
└── docker-compose.yml
```

Docker Compose service:

```yaml
gpu-resource-manager:
  build:
    context: ./gpu-resource-manager
  container_name: rasprover_gpu_manager
  restart: unless-stopped

  environment:
    - NVIDIA_VISIBLE_DEVICES=all
    - NVIDIA_DRIVER_CAPABILITIES=compute,utility

  deploy:
    resources:
      reservations:
        devices:
          - driver: nvidia
            count: 1
            capabilities: [gpu]

  volumes:
    - ./gpu-resource-manager/config:/app/config:ro

  ports:
    - "127.0.0.1:8090:8090"

  networks:
    - ai_network
```

Verify NVIDIA Container Toolkit compatibility with the installed Docker Compose version.

Use the NVIDIA runtime configuration supported by the target host.

The Resource Manager should initially use read-only GPU monitoring permissions.

## 12. Configuration Ownership

The Resource Manager owns:
- Global GPU pressure state.
- Global workload priorities.
- Admission decisions.
- Face Recognition frequency policy.
- Model lifecycle coordination.

Individual services own:
- Their CUDA contexts.
- Model execution.
- Inference queues.
- Active request cancellation.
- Model-specific memory management.

Face Vision owns per-track recognition state.

Voice Service owns audio request state.

LLM Service owns active generation state.

## 13. Observability

Expose metrics:

```text
rasprover_gpu_memory_used_bytes
rasprover_gpu_memory_free_bytes
rasprover_gpu_utilization_percent
rasprover_gpu_temperature_celsius
rasprover_gpu_pressure_level

rasprover_gpu_queue_length
rasprover_gpu_rejected_jobs_total
rasprover_gpu_oom_events_total

rasprover_face_recognition_interval_ms
rasprover_face_recognition_jobs_total
rasprover_face_recognition_skipped_total
rasprover_face_recognition_queue_length
```

Log every pressure transition and policy adjustment.

Example:

```json
{
  "event": "FACE_RECOGNITION_THROTTLED",
  "pressure": "HIGH",
  "interval_ms": 5000,
  "reason": "GPU_UTILIZATION_HIGH",
  "timestamp": "2026-01-01T12:00:00Z"
}
```

## 14. Security

- Keep all APIs private to the AI Server network.
- Validate every service registration.
- Apply request timeouts.
- Reject malformed resource requests.
- Never accept arbitrary shell commands.
- Never expose the Docker socket.
- Never permit the AI Agent to bypass scheduler policies.
- Log administrative model lifecycle actions.

## 15. Testing

### Unit Tests

- GPU pressure classification.
- Hysteresis behavior.
- Priority scheduling.
- Queue expiration.
- Admission control.
- Recognition interval calculation.
- Emergency mode transitions.
- Model lifecycle state transitions.

### Integration Tests

- GPU Manager with LLM Service.
- GPU Manager with Voice Service.
- GPU Manager with Face Vision.
- Face Recognition policy updates.
- Service disconnection and reconnection.
- CUDA out-of-memory recovery behavior.

### Load Tests

Simulate:
- LLM generation while STT is active.
- LLM generation while TTS is active.
- Face Detection with multiple tracks.
- Face Recognition under increasing GPU pressure.
- Multiple simultaneous requests.

Measure actual VRAM usage and latency before tuning production thresholds.

## 16. Acceptance Criteria

The implementation is complete when:

- [ ] GPU metrics are available through the API.
- [ ] Pressure levels change with hysteresis.
- [ ] Workload priorities are enforced.
- [ ] GPU jobs can be queued, rejected, and cancelled.
- [ ] Model lifecycle requests are coordinated safely.
- [ ] Face Recognition interval changes automatically.
- [ ] Face Recognition pauses during emergency pressure.
- [ ] Face Detection and Tracking remain independent of recognition throttling.
- [ ] Recognition resumes gradually after recovery.
- [ ] OOM events are logged and handled.
- [ ] All services recover from Resource Manager disconnection safely.
- [ ] No physical robot control is performed by this service.

---

**Implementation principle:** Start with monitoring and policy enforcement, then enable service-level scheduling and model lifecycle coordination. Never assume that logical VRAM reservations physically isolate GPU memory.
