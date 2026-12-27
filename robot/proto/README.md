# RaspRover API v1: Protobuf Build Integration

The source of truth is `robot/proto/rasprover/v1/*.proto`. Generated files belong in build directories, not Git.

## Prerequisites

- CMake 3.20+ and a C++17 compiler for Core/Vision (ROS 2 Jazzy host/container).
- Protobuf compiler, headers and CMake package; gRPC C++ library, CMake package and `grpc_cpp_plugin`.
- Python 3.12 virtual environment with `protobuf`, `grpcio`, `grpcio-tools` for Gateway and AI Server.
- Use matching, compatible Protobuf/gRPC toolchain versions in build and runtime environments. Do not install dependencies globally as part of the build.

## CMake: standalone protocol library

From repository root:

```bash
cmake -S robot/proto -B robot/build/proto -DCMAKE_BUILD_TYPE=Release
cmake --build robot/build/proto --parallel
```

This produces `rasprover_proto`, with public alias `rasprover::proto` and generated C++ headers in the build directory. To integrate into an existing Core/Vision CMake project, use `add_subdirectory(<absolute-or-relative-path-to-robot/proto> <binary-dir>)` and `target_link_libraries(your_target PRIVATE rasprover::proto)`. Avoid adding the same subdirectory twice; in an ament/colcon workspace, use a single shared proto package/target or a dedicated dependency rather than duplicating code generation in every ROS package.

## protoc CLI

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

## Safety and rollout

- `VoiceDirectionEvent` is **future-only**. The currently installed onboard microphone provides audio, not verified DoA. Do not emit synthetic directions or require ReSpeaker for startup.
- `ExpressionIntent` is a high-level request, never direct PWM or servo control. Core owns validation, arbitration, and safety.
- `ExpressionResult` travels Gateway -> AI Server in `GatewayMessage.expression_result` (field 9). This corrects the direction of the earlier draft's AIMessage example; keep documentation synchronized.
- Physical tests require explicit approval. Validate firmware-dependent LED and pan-tilt limits before enabling gestures.
- Do not commit generated bindings, secrets, model weights or build artifacts.

## Validation

After installing toolchains, run both CMake and Python generation, then import generated Python modules and build/link a small Core/Vision test. Confirm service RPC stubs for `VisionService`, `RobotService`, `RobotCommandService`, and `AISessionService`.
