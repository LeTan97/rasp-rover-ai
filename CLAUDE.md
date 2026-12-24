# CLAUDE.md — RaspRover Project

## 1. Project Overview

RaspRover is a distributed, privacy-oriented AI companion robot built on the Waveshare RaspRover PT Pi 5 platform.

The system consists of two major subsystems:

- `robot/`: Onboard robotic software running on Raspberry Pi 5.
- `ai-agent/`: External AI inference and orchestration server running on a GPU-equipped PC.

The robot communicates with the AI server over a local network using bidirectional gRPC streaming.

The primary goal is to build a robot capable of natural Vietnamese voice interaction, visual perception, person recognition, long-term memory, and safe physical interaction with its environment.

The project prioritizes modularity, reliability, local inference, hardware safety, maintainability, and extensibility.

## 2. Repository Structure

```text
.
├── CLAUDE.md
├── .claude/
│   ├── rules/
│   ├── skills/
│   └── settings.json
├── ai-agent/
│   ├── CLAUDE.md
│   ├── .claude/
│   └── [AI server source code]
└── robot/
    ├── CLAUDE.md
    ├── .claude/
    └── [Onboard robot source code]
```

## 3. System Architecture

### Onboard Robot

- Hardware: Waveshare RaspRover PT Pi 5 AI Kit.
- Compute: Raspberry Pi 5, 4 GB RAM.
- Operating system: Ubuntu Server 24.04 LTS ARM64.
- Middleware: ROS 2 Jazzy.
- Hardware abstraction: Stock Waveshare ESP32 firmware over UART JSON.
- Deployment: Docker Compose.
- Robotics implementation: C++17 with `rclcpp`.
- AI gateway implementation: Python 3.12 with `rclpy` and `grpcio`.

### External AI Server

- Hardware: PC with NVIDIA RTX 5060 Ti 16 GB.
- LLM: Gemma-4-26B-A4B-it, `UD-IQ3_XXS`, served through llama.cpp on port 8080.
- STT: PhoWhisper-medium through faster-whisper on port 8001.
- TTS: VieNeu-TTS v3 Turbo on port 8002.
- Communication: Bidirectional gRPC streaming.
- Primary interaction language: Vietnamese.

## 4. Architecture Boundaries

Maintain a strict separation of responsibilities:

- `robot/` owns physical hardware, motor control, sensors, onboard safety, ROS 2 communication, and local hardware interfaces.
- `ai-agent/` owns AI inference, speech processing, conversational reasoning, memory, perception orchestration, and high-level behavior planning.
- The AI server must never access the ESP32 UART or physical robot hardware directly.
- The robot must remain capable of entering a safe state without the AI server or network connection.
- All physical actions requested by the AI server must pass through the onboard safety layer.
- Do not bypass ROS 2 safety nodes to publish directly to protected hardware interfaces.
- Shared communication contracts must remain synchronized between both subsystems.

## 5. Development Principles

- Prefer simple, explicit, modular designs over unnecessary abstractions.
- Do not overengineer speculative features.
- Preserve existing architecture unless there is a documented technical reason to change it.
- Do not introduce a new framework, database, middleware, or inference engine without evaluating its impact and obtaining approval when it changes the architecture.
- Prefer configuration-driven behavior over hardcoded hardware parameters.
- Keep source code, configuration, documentation, and generated artifacts clearly separated.
- Avoid committing model weights, secrets, build outputs, recordings, personal data, or hardware-specific credentials.
- Never fabricate hardware test results or claim that physical behavior has been verified without an actual hardware test.

## 6. Communication Contract

The canonical robot-to-AI-server contract is defined in:

```text
robot/proto/
```

Before modifying gRPC messages or service definitions:

1. Identify all affected producers and consumers.
2. Preserve backward compatibility where practical.
3. Update both robot and AI server implementations.
4. Regenerate language bindings using the project's documented build process.
5. Update contract documentation and relevant tests.

Do not silently introduce incompatible protocol changes.

ROS 2 messages and services used exclusively onboard are defined under:

```text
robot/ros2_ws/src/rasprover_msgs/
```

## 7. Safety-Critical Rules

Physical safety takes priority over conversational quality, latency, convenience, and AI autonomy.

- Never allow an LLM to directly control motor PWM, UART, or ESP32 commands.
- Never bypass velocity limits, deadman timeouts, E-Stop, or battery protection.
- A stale, malformed, unauthorized, or expired motion command must fail safely.
- Network loss must not cause continued autonomous motion.
- Hardware limits must be configurable and validated against the actual robot.
- Do not modify stock ESP32 firmware unless explicitly approved.
- Do not implement autonomous movement in uncontrolled environments without adequate obstacle sensing.
- Treat low-level motion, battery shutdown, and E-Stop changes as safety-critical changes requiring explicit review and hardware validation.

## 8. AI and Data Privacy

- Prefer local inference and local network communication.
- Do not send audio, images, identity information, or conversation history to external cloud services without explicit approval.
- Do not commit personal data, face embeddings, recordings, or conversation databases.
- Design memory and identity features around consent, deletion, access control, and data minimization.
- Treat AI-generated actions as untrusted input requiring validation.
- Do not allow prompt injection to override hardware safety or authorization rules.

## 9. Coding Standards

### General

- Use meaningful names and small, cohesive modules.
- Avoid unnecessary global mutable state.
- Add type annotations to Python code.
- Use modern C++17 conventions and RAII.
- Handle errors explicitly.
- Avoid blocking calls in asynchronous or safety-sensitive execution paths.
- Use structured logging where practical.
- Do not silently swallow exceptions.
- Document public interfaces and non-obvious architectural decisions.

### Configuration

- Use environment variables for deployment-specific endpoints and secrets.
- Use YAML for robot and service configuration where appropriate.
- Do not hardcode IP addresses, credentials, serial devices, or model paths unless they are documented defaults and configurable.
- Validate configuration at startup.

## 10. Claude Code Workflow

Before implementing a task:

1. Read the relevant subsystem `CLAUDE.md`.
2. Inspect the existing source code and configuration.
3. Identify affected interfaces, dependencies, and safety constraints.
4. Prefer the smallest coherent change that satisfies the task.
5. Ask for clarification when hardware behavior or requirements are ambiguous.

During implementation:

- Keep changes focused on the requested task.
- Do not rewrite unrelated modules.
- Preserve established naming and directory conventions.
- Do not install dependencies globally.
- Do not modify Docker, hardware permissions, or system services unnecessarily.
- Explain significant architectural trade-offs before implementing them.

After implementation:

- Run the relevant build, lint, and tests when available.
- Distinguish static validation, simulation, and physical hardware testing.
- Report what was changed and what remains unverified.
- Update documentation when public interfaces or behavior change.

## 11. Commands and Environment Safety

Do not execute destructive commands, flash firmware, change boot configuration, control physical motors, or shut down a host without explicit user approval.

Do not use `sudo`, privileged containers, or broad device permissions unless required and justified.

Never assume that a development environment has access to the actual robot or GPU server.

## 12. Documentation Policy

Use English for:

- Source code and identifiers.
- Technical documentation.
- Code comments and docstrings.
- Commit messages.
- Architecture decisions.
- Configuration descriptions.

Keep `CLAUDE.md` concise and actionable. Detailed specifications belong in dedicated documentation files.

When an implementation differs from the documented architecture, explicitly identify the discrepancy instead of silently treating the documentation as incorrect.

## 13. Project Priorities

1. Hardware and human safety.
2. System correctness and reliability.
3. Stable subsystem communication.
4. Resource efficiency.
5. Maintainability and testability.
6. Natural AI interaction.
7. Feature expansion.

Always prefer a safe, explainable system over an opaque autonomous system.


## 14. Operations & Developer CLI (`Makefile`)

To simplify daily operation, debugging, and hardware testing over SSH, Claude Code MUST generate a root `Makefile` exposing intuitive target commands. All targets should wrap `docker compose` and ROS 2 CLI utilities cleanly.

