# RaspRover API v1: Protobuf Build Integration

The source of truth is `robot/proto/rasprover/v1/*.proto`. Generated files belong in build directories or image build stages, not Git. This README defines the PC-first deployment workflow: build Linux ARM64 robot images on the development PC (WSL Red Hat), transfer images to Raspberry Pi 5, and run them there. The Pi is a runtime/deployment target, not the normal build host.

## Build ownership and execution environments

| Component | Where build runs | Protobuf/gRPC responsibility |
| --- | --- | --- |
| `rasprover_ros_base` | Docker build on development PC, target `linux/arm64` | Provide common C++ build dependencies; do not generate application bindings in the shared base. |
| `rasprover_core` | Docker build on PC, target `linux/arm64` | Generate and compile C++ protobuf/gRPC bindings in its build stage. |
| `rasprover_vision` | Docker build on PC, target `linux/arm64` | Generate and compile C++ protobuf/gRPC bindings in its build stage. |
| `rasprover_lidar` | Docker build on PC, target `linux/arm64` | No Gateway gRPC bindings by default; ROS 2 `/scan` and diagnostics only. |
| `rasprover_ai_gateway` | Docker build on PC, target `linux/arm64` | Generate Python protobuf/gRPC bindings in its build stage and package them for runtime. No ROS 2/rclpy by default. |
| `ai-agent` (external PC) | Native PC Python virtual environment | Generate/install Python bindings using the same versioned `.proto` sources; no AI application Docker image. |

**Rule:** Running `protoc`, CMake or `generate_protos.sh` manually on the WSL host is optional for development checks, **not a prerequisite** for building production robot images. Do not copy host-built C++ libraries into ARM64 images. The Dockerfile/build stages must own code generation and compilation from the version-controlled `.proto` inputs. The Pi must not generate bindings at container startup.

The table is the target build policy. Existing Dockerfiles and scripts must be inspected and adapted to implement it; this README does not imply those stages already exist.

## Prerequisites

- CMake 3.20+ and a C++17 compiler for Core/Vision **inside the ARM64 Docker build environment** (ROS 2 Jazzy).
- Protobuf compiler, headers and CMake package; gRPC C++ library, CMake package and `grpc_cpp_plugin`.
- Python 3.12 with `protobuf`, `grpcio`, `grpcio-tools` in the Gateway image build stage; a separate Python 3.12 virtual environment on the PC for AI Server.
- Use pinned, compatible Protobuf/gRPC toolchain versions in build and runtime environments. Avoid global dependency installation on the PC host.
- Docker Engine with Buildx configured to build `linux/arm64` on the PC. Verify builder capabilities and use supported emulation or cross-compilation when the PC is not ARM64.

## CMake: standalone protocol library (optional development check)

From repository root, **inside a compatible development container or intentionally prepared host toolchain**, not as a required pre-deployment step:

```bash
cmake -S robot/proto -B robot/build/proto -DCMAKE_BUILD_TYPE=Release
cmake --build robot/build/proto --parallel
```

This produces `rasprover_proto`, with public alias `rasprover::proto` and generated C++ headers in the build directory. To integrate into an existing Core/Vision CMake project, use `add_subdirectory(<absolute-or-relative-path-to-robot/proto> <binary-dir>)` and `target_link_libraries(your_target PRIVATE rasprover::proto)`. Avoid adding the same subdirectory twice; in an ament/colcon workspace, use a single shared proto package/target or a dedicated dependency rather than duplicating code generation in every ROS package.

## protoc CLI (optional development check)

The following commands are useful for local contract validation. Production robot Dockerfiles must perform their own code generation in build stages; do not use the output below as an implicit image build input.

```bash
cd robot/proto
mkdir -p ../build/generated/cpp ../build/generated/python
protoc -I . --cpp_out=../build/generated/cpp rasprover/v1/*.proto
protoc -I . --grpc_out=../build/generated/cpp \
  --plugin=protoc-gen-grpc="$(command -v grpc_cpp_plugin)" \
  rasprover/v1/media.proto rasprover/v1/robot.proto rasprover/v1/ai_session.proto
python -m grpc_tools.protoc -I . \
  --python_out=../build/generated/python \
  --grpc_python_out=../build/generated/python rasprover/v1/*.proto
```

Or use `bash robot/scripts/generate_protos.sh` from the repository root. The script defaults to `robot/build/generated`; optionally pass an output directory as its first argument. Run it in the intended Python virtual environment.

The Python output directory must be importable (`PYTHONPATH` or packaged). For example, use `PYTHONPATH=robot/build/generated/python` when launching a development service from the repository root.

## PC-to-Pi image build and deployment

From the repository root on the development PC (WSL Red Hat), first verify the builder:

```bash
docker buildx inspect --bootstrap
```

Ensure the builder supports `linux/arm64`. The following is an **illustrative** Core build invocation, assuming `robot/docker/core/Dockerfile` exists and its build context is the repository root:

```bash
docker buildx build --platform linux/arm64 \
  -f robot/docker/core/Dockerfile \
  -t rasprover_core:dev --load .
```

Build the shared `rasprover_ros_base` first, then Core, Vision, LiDAR and AI Gateway, using each actual Dockerfile and a consistent `linux/arm64` target. Ensure the shared base tag used by child Dockerfiles matches the locally built base image. `--load` loads a single-platform result into the PC's Docker image store; registry push/pull is an alternative. Validate build contexts, `COPY` paths and Dockerfile contents before using these examples. Do not assume the current Dockerfiles already implement protobuf generation.

**Required image build behavior:**

1. C++ Core/Vision builder stages copy the canonical `robot/proto/` sources, run CMake/protoc with the selected compatible C++ gRPC toolchain, and link the resulting library to the applications. Avoid generating the same target twice inside one CMake/colcon build graph.
2. AI Gateway builder stage generates Python protobuf and gRPC modules from the same `.proto` sources and installs/packages them into an importable application path.
3. Runtime stages include only required executables, generated Python modules and runtime libraries. They must not require `protoc`, compilers or generation scripts at startup. Use multi-stage builds where appropriate.
4. AI Server separately generates/packages Python bindings in its native PC virtual environment. Keep the `.proto` revision compatible with the robot images and validate the protocol version before deployment.
5. Do not commit generated bindings or build artifacts. Do not copy WSL-host compiled C++ objects into the ARM64 runtime image.

After building, transfer versioned ARM64 images to the Pi using a container registry or a controlled image archive. For example, **only after configuring and authorizing the target SSH endpoint**:

```bash
docker save rasprover_core:dev | ssh <pi-user>@<pi-host> 'docker load'
```

Transfer all required robot application images and any locally required base images. On the Pi, verify image architecture and Docker Compose configuration, then start the prebuilt images using a deployment Compose file that does **not** rebuild from source. Starting services and performing non-invasive diagnostics are separate from hardware testing; physical motor, gimbal, LED and other hardware operations require explicit approval.

## Validation by environment

- **PC build:** Validate `.proto` syntax/imports, C++ compilation/linking, generated Python imports, RPC stubs, and ARM64 image metadata. Check that `VisionService`, `RobotService`, `RobotCommandService`, and `AISessionService` bindings exist where required.
- **PC integration:** Verify that Core, Vision, Gateway and native AI Server use matching protocol revisions; test serialization, timeouts, cancellation and error handling with mocks.
- **Pi deployment:** Verify container startup, ARM64 architecture, DDS discovery, gRPC reachability and device mappings. Do not claim LiDAR scans or physical motion are validated without actual authorized hardware tests.

## Safety and rollout

- `VoiceDirectionEvent` is **future-only**. The currently installed onboard microphone provides audio, not verified DoA. Do not emit synthetic directions or require ReSpeaker for startup.
- `ExpressionIntent` is a high-level request, never direct PWM or servo control. Core owns validation, arbitration, and safety.
- `ExpressionResult` travels Gateway -> AI Server in `GatewayMessage.expression_result` (field 9). This corrects the direction of the earlier draft's AIMessage example; keep documentation synchronized.
- Physical tests require explicit approval. Validate firmware-dependent LED and pan-tilt limits before enabling gestures.
- Do not commit generated bindings, secrets, model weights or build artifacts.

## Validation

The standalone commands above are optional developer checks. For release readiness, use the PC build and validation gates above and verify that the final ARM64 images contain the required bindings without generating code at runtime.
