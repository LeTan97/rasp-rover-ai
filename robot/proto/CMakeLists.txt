cmake_minimum_required(VERSION 3.20)
project(rasprover_proto LANGUAGES CXX)

# Standalone: cmake -S robot/proto -B build/proto && cmake --build build/proto
# Or from an existing CMake project: add_subdirectory(robot/proto)
find_package(Protobuf CONFIG REQUIRED)
find_package(gRPC CONFIG REQUIRED)

set(PROTO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}")
set(GEN_ROOT "${CMAKE_CURRENT_BINARY_DIR}/generated")
set(PROTO_NAMES common media robot expression audio_perception ai_session)
set(GRPC_NAMES media robot ai_session) # Only these files define services.

set(PROTO_SRCS)
set(GRPC_SRCS)
set(ALL_PROTO_INPUTS)
foreach(name IN LISTS PROTO_NAMES)
  list(APPEND ALL_PROTO_INPUTS "${PROTO_ROOT}/rasprover/v1/${name}.proto")
endforeach()

foreach(name IN LISTS PROTO_NAMES)
  set(input "${PROTO_ROOT}/rasprover/v1/${name}.proto")
  set(pb_cc "${GEN_ROOT}/rasprover/v1/${name}.pb.cc")
  set(pb_h  "${GEN_ROOT}/rasprover/v1/${name}.pb.h")
  list(APPEND PROTO_SRCS "${pb_cc}")
  add_custom_command(
    OUTPUT "${pb_cc}" "${pb_h}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${GEN_ROOT}"
    COMMAND "$<TARGET_FILE:protobuf::protoc>"
      "--proto_path=${PROTO_ROOT}"
      "--cpp_out=${GEN_ROOT}"
      "${input}"
    DEPENDS ${ALL_PROTO_INPUTS} protobuf::protoc
    COMMENT "Protobuf C++: ${name}.proto"
    VERBATIM)
endforeach()

foreach(name IN LISTS GRPC_NAMES)
  set(input "${PROTO_ROOT}/rasprover/v1/${name}.proto")
  set(grpc_cc "${GEN_ROOT}/rasprover/v1/${name}.grpc.pb.cc")
  set(grpc_h  "${GEN_ROOT}/rasprover/v1/${name}.grpc.pb.h")
  list(APPEND GRPC_SRCS "${grpc_cc}")
  add_custom_command(
    OUTPUT "${grpc_cc}" "${grpc_h}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${GEN_ROOT}"
    COMMAND "$<TARGET_FILE:protobuf::protoc>"
      "--proto_path=${PROTO_ROOT}"
      "--grpc_out=${GEN_ROOT}"
      "--plugin=protoc-gen-grpc=$<TARGET_FILE:gRPC::grpc_cpp_plugin>"
      "${input}"
    DEPENDS ${ALL_PROTO_INPUTS} protobuf::protoc gRPC::grpc_cpp_plugin
    COMMENT "gRPC C++: ${name}.proto"
    VERBATIM)
endforeach()

add_library(rasprover_proto STATIC ${PROTO_SRCS} ${GRPC_SRCS})
target_compile_features(rasprover_proto PUBLIC cxx_std_17)
target_include_directories(rasprover_proto PUBLIC "$<BUILD_INTERFACE:${GEN_ROOT}>")
target_link_libraries(rasprover_proto PUBLIC protobuf::libprotobuf gRPC::grpc++)
add_library(rasprover::proto ALIAS rasprover_proto)
