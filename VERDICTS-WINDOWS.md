# Windows tools: verdict for the Linux OS (goal of 01/12/2026, step 7)

Every tool the operator uses under Windows with Claude has ONE verdict here: « ported » (works under Linux, proof cited) or
« stays under Windows » (with its reason). Dual boot keeps Windows intact: a tool that stays under Windows stays
usable by restarting into it.

| Tool | Verdict | Proof or reason |
|---|---|---|
| Claude Code, rules, memory, skills, hooks | ported | 45/45 hooks alive, logged-in session that answers (01/12, Linux user) |
| ctxroute (Rust binary + daemon) | ported | `doctor` healthy under Linux; Linux and macOS CI green since 27/11; systemd user daemon set up by `repliquer.sh` |
| The 15 MCP servers of the switchboard | ported | real call of each one under Linux on 01/12 (`outils/prouver-mcp.mjs`); browser: identities to log in again once (DPAPI) |
| stripe (remote MCP) | ported | same OAuth done by Claude Code; nothing local |
| Nekora | ported (code) | Linux CI green (`nekora/.github/workflows/ci.yml`, windows + ubuntu); interface LAUNCHED on screen under Linux: not proven |
| Local AI (llama-local, 24 `.ps1` scripts) | stays under Windows | PowerShell scripts and binaries built for Windows; Linux version (llama.cpp on ROCm/Vulkan) = separate project, not measured |
| Local image and video generation (`sd-cli`, `generer-*.ps1`) | stays under Windows | same PowerShell chain as the local AI; not measured under Linux |
| R: disk (Arsenal RAM disk) | stays under Windows | under Linux, memory is already a native disk (`/dev/shm`, `XDG_RUNTIME_DIR`): no tool to port |
| gardien-ssd (service 127.0.0.1:47811) | stays under Windows | it watches the writes of the Windows SSD; under Linux, its hook finds no service and blocks nothing (declared in the replication doc) |
| reaper (harvest of zombie node processes, scheduled task) | stays under Windows | it lives on the Task Scheduler and CIM; under Linux its startup check says « not applicable » (01/12, d6681a8); hook zombies under Linux: not measured |
