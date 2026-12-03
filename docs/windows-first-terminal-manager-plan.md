# Windows-first terminal manager

**Product concept, technical architecture and implementation roadmap**  
Status: proposed engineering specification · 29 November 2026  
Target: Windows first; macOS and Linux later

## 1. Vision

Build a fast, dependable desktop terminal manager for developers and power users that combines the convenience of Tabby, the native Windows compatibility of Windows Terminal and the workspace-oriented experience of a modern IDE.

The primary differentiator is not another terminal theme. It is **predictable shell startup, transparent environment handling, excellent Windows compatibility and actionable diagnostics**. A shell should either start with the intended configuration or explain why it failed and offer a reversible recovery path.

The application is a terminal emulator and session manager, not a new shell. CMD, Windows PowerShell, PowerShell 7, Git Bash, WSL and other shells retain their own syntax, command resolution, startup behavior and exit semantics. We will not pretend that CMD implements `ls`, nor rewrite user commands to make it look like Bash.

### Product principles

- Windows-native behavior first; portability is an architectural boundary, not a compromise in Windows support.
- Preserve the user's environment by default. Never silently truncate, rewrite or globally repair PATH, registry entries or shell profiles.
- Launch the selected shell directly, with an absolute executable path and explicit arguments; no intermediate CMD, Clink, PowerShell or hidden login shell unless the profile explicitly requests it.
- Failure in an optional integration must never prevent opening an unrelated local terminal.
- Responsive under sustained output; no unbounded queues, leaked handles or blocked UI threads.
- Local-first, privacy-conscious, accessible and usable offline.
- Prefer existing mature terminal components over implementing a complete VT emulator or shell from scratch.

### Initial audience and selling points

Developers who switch between Windows tools, Linux tools via WSL, repositories, remote servers and multiple projects. Later, expand to administrators, DevOps and cross-platform users.

The core promise: **one terminal workspace, multiple real shells, zero hidden shell substitutions, and clear explanations when Windows behaves unexpectedly.**

## 2. Scope and release strategy

| Capability | First technical preview | Windows 1.0 | Later |
| --- | --- | --- | --- |
| Local interactive terminal | PowerShell 5.1, PowerShell 7, CMD | Git Bash, WSL, custom executables | Additional shell adapters |
| Tabs and panes | Tabs | Nested splits, drag/reorder, multiple windows | Cross-window moves and advanced layouts |
| Profiles | Built-in detection, custom launch | Profile editor, groups, import/export | Shared/team profiles |
| Environment | Snapshot, explicit launch, diagnostics | Environment diff, per-profile overrides, safe launch | Project environment recipes |
| Workspaces | Basic saved layout | Named projects, restore layouts and directories | Optional persistent broker and remote persistence |
| Shell integration | None required | Optional prompt/CWD/exit-code tracking | Command history and richer integrations |
| Remote access | Not required | Native OpenSSH profile if validated | SSH manager, SFTP, serial and tunnels |
| Platform | Windows x64 | Supported Windows 11 x64; ARM64 if certified | macOS, Linux; other Windows variants only when tested |

### Compatibility policy

- Primary production target: Microsoft-supported Windows 11 releases with ConPTY and WebView2. Test the oldest supported build in the product matrix and the current release, not merely the developer's machine.
- Windows 10 22H2 (19045) x64: optional legacy/ESU compatibility target after validation. ConPTY was introduced in build 17763, but API presence alone does not prove product support. Do not advertise broad Windows 10 compatibility or imply OS security support.
- ARM64: separate build, native shell discovery and test matrix; do not advertise before certification.
- No WinPTY or pre-ConPTY fallback in the MVP. If native APIs are unavailable, report an unsupported OS instead of secretly substituting a shell or pipe-based fake terminal.
- Portable mode and installation without administrator rights are desirable, but no portable persistence of secrets by default.

## 3. Architecture decision record (ADR-001)

### Recommended stack

| Layer | Technology | Why |
| --- | --- | --- |
| Desktop host | Tauri 2 | Rust backend, web frontend, platform adapters; uses system WebView2 on Windows |
| UI | TypeScript, React, Vite | Mature component ecosystem, straightforward workspace UI |
| Terminal renderer | `@xterm/xterm` + compatible fit/search/Unicode/WebGL add-ons | VT parsing, scrollback, selection, input and rendering without writing our own emulator |
| Native core | Rust stable | Ownership of handles, explicit native APIs and portable domain contracts |
| Windows backend | `windows` crate / Win32 ConPTY | Exact control over launch, process handles, environment blocks and shutdown |
| Async and synchronization | Tokio for orchestration; dedicated blocking PTY I/O workers | Do not block executor or UI with synchronous ConPTY pipes |
| UI state | Zustand or equivalent lightweight store | Layout and metadata, not the terminal byte stream |
| Persistence | Versioned JSON settings/workspaces, atomic writes | Simple, inspectable and portable; SQLite only when indexed history or other data merits it |
| Tests | Rust unit/integration tests, Vitest, Playwright for UI, Windows VM smoke tests | Real-shell validation and deterministic domain tests |
| Packaging | Tauri NSIS installer, signed release artifacts, optional portable package | Windows-first distribution and future cross-platform bundling |

Dependency versions must be pinned after the feasibility spike; lockfiles and a reproducible toolchain are required. Evaluate license notices and transitive licenses before distributing. No dependency is assumed to satisfy the launch or security contract without testing.

### Alternatives and rationale

| Option | Advantages | Drawbacks / decision |
| --- | --- | --- |
| Electron + xterm.js + node-pty | Familiar JS ecosystem; mature integration; consistent Chromium | Larger distribution/runtime; native module packaging; less direct control without extending the PTY backend. Strong fallback if WebView2 integration fails. |
| Tauri + `portable-pty` | Fast cross-platform proof of concept; established PTY abstraction | Audit Windows environment serialization, exact executable launch, process lifecycle and shutdown; use only if it meets every required contract. |
| Tauri + custom ConPTY adapter | Native control, minimal platform-specific surface, Rust-based lifecycle | Requires careful Win32 implementation, ownership and tests. **Selected production direction.** |
| C++/WinUI 3 + native renderer | Highest potential control over Windows UI and rendering | More difficult portability and significantly greater rendering implementation cost. Not selected. |
| Fully native Rust renderer (e.g. wgpu) | Cross-platform GPU potential | VT, IME, shaping, accessibility and selection become our responsibility. Defer. |

Tauri is not guaranteed to be faster than Electron or Windows Terminal. Measure input latency, memory and GPU behavior before making comparative claims. The terminal manager must not depend on Node.js or Bun being installed on the user's machine.

### Feasibility gate before committing to Tauri

Build an end-to-end prototype that runs interactive PowerShell, CMD and Git Bash, supports mouse/keyboard/IME, renders a full-screen TUI and streams large output through a bounded IPC pipeline. Benchmark WebView2 versus an Electron reference with the same xterm workload. If WebView2 or IPC cannot meet the acceptance criteria after reasonable optimization, retain the Rust core and replace the desktop host with Electron plus a narrowly scoped native broker.

## 4. Logical system architecture

```mermaid
flowchart TD
    UI[React desktop UI] --> BR[Typed Tauri IPC bridge]
    XT[xterm.js terminal views] <--> BR
    BR --> SM[Session manager]
    BR --> PM[Profile and workspace services]
    SM --> LP[Launch planner]
    LP --> EM[Environment manager]
    LP --> SD[Shell discovery and adapters]
    LP --> PB[Platform PTY interface]
    PB --> WIN[Windows ConPTY backend]
    PB -. future .-> UNIX[macOS and Linux PTY backends]
    WIN <--> SHELL[Real selected shell or CLI]
    WIN --> IO[Bounded output pipeline]
    IO --> BR
    SM --> DG[Diagnostics and lifecycle events]
    PM --> DB[Versioned local storage]
```

### Boundaries

- **Terminal renderer**: interprets output and captures input, manages selection, scrollback, search and appearance. It does not spawn processes.
- **Desktop bridge**: validates IPC payloads, associates requests with authorized windows and transports terminal bytes. It does not perform shell parsing.
- **Session manager**: owns process and PTY lifetimes, event ordering, subscriptions, cancellation and resource limits.
- **Launch planner**: turns a profile plus launch context into an immutable executable/arguments/directory/environment plan; no direct UI dependency.
- **Environment manager**: owns platform-specific environment semantics and diagnostics; no mutation of the host process for individual launches.
- **Platform backend**: native process and PTY operations; no React or desktop UI types.
- **Shell adapter**: identifies installed shells, creates appropriate launch specifications and supplies optional integration. No hard dependency on prompt modification.

The first release can host these native services inside the Tauri process. A separate per-user broker is intentionally deferred until live reattachment or process isolation is demonstrably necessary. UI-independent services and a versioned protocol preserve that option.

## 5. Repository structure

```text
terminal-manager/
  apps/
    desktop/                    # React, Vite, Tauri shell
      src/
        features/
          terminal/
          workspaces/
          profiles/
          diagnostics/
          settings/
        bridge/                 # generated/validated IPC types
        components/
        stores/
      src-tauri/                # IPC handlers, windowing, packaging
  crates/
    terminal-core/              # platform-neutral types and contracts
    session-manager/            # state, I/O flow, lifecycle
    launch-planner/             # immutable launch specification
    environment/                # environment models and policies
    platform-windows/           # Win32, ConPTY, registry reads, discovery
    shell-adapters/             # shell-specific launch/integration rules
    persistence/                # versioned settings and migrations
    diagnostics/                # errors, redaction, structured events
    terminal-probe/             # developer diagnostic CLI, no UI dependency
    platform-unix/              # future; not implemented initially
  packages/
    protocol/                   # shared schema/generation inputs
    ui/                         # shared visual components if needed
  resources/
    shell-integration/
    themes/
  tests/
    fixtures/
    windows/
    e2e/
    benchmarks/
  docs/
    adr/
    compatibility/
    security/
    release/
  Cargo.toml
  rust-toolchain.toml
  package.json
  pnpm-lock.yaml
```

Use a Cargo workspace and pnpm workspace. Keep the number of crates pragmatic: combine modules if their public boundary provides no actual value, but preserve the platform and UI separation.

## 6. Native Windows terminal backend

### 6.1 ConPTY lifecycle

Implement a `WindowsPtyBackend` against the documented Windows Pseudoconsole API. Do not replace ConPTY with redirected stdin/stdout: pipes alone are not sufficient for interactive TUI programs, console APIs or terminal dimensions.

1. Resolve a trusted executable and valid initial directory, validate terminal size and build the launch plan.
2. Create two synchronous communication pipes, one per direction. Establish explicit ownership and non-inheritable host handles.
3. Call `CreatePseudoConsole` with the correct pipe ends and initial character-cell dimensions. Avoid optional flags until individually supported and tested.
4. Create `STARTUPINFOEXW`, allocate its attribute list and associate the HPCON via `PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE`.
5. Call `CreateProcessW` with an explicit `lpApplicationName`, correctly encoded mutable command line, `EXTENDED_STARTUPINFO_PRESENT`, `CREATE_UNICODE_ENVIRONMENT` and explicit working directory. Use appropriate handle-inheritance settings (default to no unrelated inherited handles). Do not use `CREATE_NEW_CONSOLE` to launch the attached child.
6. Close temporary child-facing pipe handles in the host after successful setup; clean all resources on every partial failure path. Keep the host input/output ends and child process handle under RAII ownership.
7. Run independent blocking read and write workers. The output worker feeds bounded queues; the input worker serializes writes. Never perform synchronous reads and writes on a shared UI/executor thread.
8. Handle `ResizePseudoConsole` with positive validated dimensions; coalesce resize storms and serialize resize against shutdown.
9. Observe process exit via a process handle, not a PID polling loop. Drain output and report its final boundary separately from process exit.
10. Close the session on a dedicated lifecycle path. Continue draining or explicitly close the output pipe according to the shutdown state. `ClosePseudoConsole` can block on older builds; Windows 11 24H2 changed its behavior. Avoid assuming one shutdown implementation is correct for all releases.

Use explicit Rust RAII wrappers for process/thread handles, pipe handles, HPCON (not a generic HANDLE), and the attribute-list allocation. Build a fault-injection harness for failures at each allocation and creation step. Never call native close twice. Avoid holding a global session lock across native calls or blocking I/O.

### 6.2 Process lifecycle and cleanup

- State machine: `Created → Validating → Starting → Running → Closing → Exited`; errors transition to `Failed` with a recorded stage. A process that starts and exits quickly is not automatically a launch failure.
- Store process handle, PID, start time, session ID, PTY identity and optional job object. Track process exit and output EOF separately.
- Close a tab via documented session teardown; send Ctrl+C as terminal input only when the user requests interruption. Do not equate Ctrl+C with killing a process.
- Evaluate Job Objects with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` for a profile policy that owns its child tree. Assign before execution when supported (e.g. suspended launch, assign, then resume); test nested jobs, already-jobbed launchers, detached processes and WSL. If assignment is impossible, report degraded cleanup capability rather than falsely promising process-tree termination.
- Provide explicit close vs force-close behavior. Do not indiscriminately terminate unrelated process trees or a shared WSL distribution.
- Ensure no orphan workers after normal exit, failed spawn, forced close, cancellation or application shutdown. A detached child can keep output handles alive; bound shutdown time and record incomplete drains.
- MVP: closing the application closes owned sessions; workspace restoration recreates a layout, not the previous running processes. Never rerun prior commands automatically.

### 6.3 Terminal byte transport

ConPTY's terminal channel uses UTF-8 even when legacy console programs use a different code page internally. Treat it as a byte stream carrying text and control sequences, not lines or arbitrary decoded JSON strings.

```text
PTY output -> 16–64 KiB batches -> bounded session queue -> IPC -> xterm.write(Uint8Array, callback)
                                                              <- processed-byte ACK <-
keyboard/paste -> xterm input event -> validated byte batch -> serialized PTY input worker
```

- Initial tuning proposals: 1 MiB output high-water mark, 256 KiB low-water mark per active session, 64 KiB max IPC chunk, a global memory budget, monotonically increasing byte offsets. Tune with benchmarks.
- Use Tauri channels for ordered output notification and evaluate binary/raw IPC transport; a base64 fallback is acceptable only if measured. Avoid one IPC event per byte, per character or per line.
- ACK bytes after xterm has processed them, not merely after JavaScript received them. Apply backpressure when the renderer is slow. Child output may block under backpressure; keep input and lifecycle control responsive.
- When hidden, either continue feeding xterm at a bounded rate or use a defined bounded buffer/backpressure policy. Never silently discard arbitrary VT sequences: this can corrupt terminal state.
- Explicitly handle renderer disconnect: close the session or retain a short bounded grace period with backpressure. Do not advertise reattachment without a tested terminal snapshot/replay mechanism.
- Preserve byte order, partial UTF-8 and fragmented escape sequences. If decoding is necessary, use a stateful streaming decoder. Resize and exit events carry their own ordering semantics.
- Support cancellation during pending writes and full queues. Test rapid open/close, window destruction and application shutdown while output is saturated.

## 7. Environment manager — primary differentiator

### 7.1 Problem statement

The motivating failure was Windows PowerShell starting inside a terminal and immediately reporting `Environment variable name or value is too long`, even with `-NoProfile`. This is consistent with an environment/startup issue, but the offending variable and exact origin were not established. A missing optional SSH config and a failed post-exit working-directory query are not proof of the root cause.

A robust terminal cannot guarantee that every arbitrary shell configuration starts. It can guarantee transparent launch inputs, accurate diagnostics, safe alternatives and no hidden environment corruption introduced by the manager itself.

### 7.2 Environment sources and modes

Define immutable snapshots and retain source/provenance per variable where known.

| Mode | Behavior |
| --- | --- |
| Inherit (default) | Capture the app's actual environment using native APIs; preserve project/dev-tool variables and apply explicit profile overrides only. |
| Fresh Windows login environment | Obtain a separate environment block for the current user's token with `CreateEnvironmentBlock(..., FALSE)` and `DestroyEnvironmentBlock`; explain differences from app inheritance. Validate profile loading and token permissions; never substitute another user's token. |
| Minimal diagnostic | Start a disposable child with an explicitly constructed minimum viable environment based on the current Windows installation and user. Show which keys are retained/removed. |
| Custom/project | Apply a named, declarative overlay on the selected base mode. Never load or execute `.env` scripts implicitly. |

Support refresh of the fresh snapshot after Windows environment-change notifications or explicit user action. Do not mutate already-running shells or silently change the inherited mode. A fresh environment can differ materially from an IDE-launched developer environment; it is an intentional choice, not a universal fix.

Read HKLM/HKCU environment definitions for diagnostics (including REG_EXPAND_SZ metadata) rather than treating a simplistic registry merge as equivalent to the actual user login environment. Avoid uncontrolled expansion cycles. An optional registry repair tool is out of scope for 1.0.

### 7.3 Native environment representation and launch

- Read the wide-character process block via `GetEnvironmentStringsW`, then free with `FreeEnvironmentStringsW`. Avoid using CMD's `set` output as ground truth.
- Preserve Windows strings as `OsString`/UTF-16-compatible values until display or IPC requires conversion. Never let a lossy display representation modify actual launch values.
- Environment keys are case-insensitive on Windows. Use Windows-compatible ordinal case-insensitive comparison (e.g. `CompareStringOrdinal`) rather than assuming ASCII lowercasing or Unicode locale rules are equivalent. Preserve canonical spelling and provenance.
- Handle `Path` vs `PATH` collisions deterministically; overlay keys replace case-equivalent keys rather than creating duplicates. Record collision warnings and original spellings. Preserve native hidden drive-current-directory entries such as `=C:` with a special parser; do not allow arbitrary user-defined names beginning with `=`.
- Reject NULs and invalid names. Distinguish an absent key from a present empty value in the internal model. Overlay operations: set, remove, prepend or append structured path entries; no implicit concatenation of all matching values.
- Serialize a sorted double-NUL-terminated wide environment block for `CreateProcessW`; use `CREATE_UNICODE_ENVIRONMENT`. Treat the empty-block representation and hidden drive entries as regression cases.
- Use a separate block per child; never change the app process environment as an intermediate step. This prevents concurrent launches from leaking into one another.
- Do not introduce manager-specific Node/Electron/debug variables into shells. Filter only our own explicitly identified internal variables; preserve the user's other variables by default.

### 7.4 Size and compatibility diagnostics

Modern Windows does not impose the old 32,767-character aggregate environment-block ceiling; individual variable limits and consumer-specific restrictions still matter. CMD has a documented 8,191-character command-line limit and limitations on inherited variables. Windows PowerShell 5.1 and PowerShell 7 construct module search paths differently. Therefore do not use one magic length threshold as a guarantee of compatibility.

Measure UTF-16 code units, including separator/terminator accounting where relevant. Record:

- Per-variable name length, value length and source, plus total block size.
- Maximum variable length and names of unusually long values; no raw values in logs or exported reports.
- Shell-specific warning thresholds (e.g. near 8,191 for CMD consumers; near documented individual Win32 limits). Warnings are not automatic deletions. Test boundaries empirically per shell/build.
- PATH entry count, duplicate candidates, missing directories, empty entries, unresolved placeholders, malformed quoting, expansion growth and network paths with a non-blocking validation timeout.
- `PSModulePath` lengths and provenance, shell version mismatches, and repeated growth over successive launches.
- `COMSPEC`, `SystemRoot`, `WINDIR`, `USERPROFILE`, `TEMP`, `TMP`, `PATHEXT` and architecture-specific resolution as relevant. Preserve custom valid values unless the user selects a specific override.

PATH handling must respect order, empty segments, relative entries, quoted segments, per-drive paths, junctions and case-insensitive comparisons. Some apparently duplicate paths may not be equivalent. Provide an optional previewed deduplication proposal, never a silent cleanup. Use absolute shell paths even when PATH is invalid. Do not use `setx` to repair PATH; it has truncation and expansion behavior that can destroy user configuration.

### 7.5 Recovery launch options

Expose a recovery panel with these independent modes, always applied to a new session only:

1. Retry original shell unchanged.
2. PowerShell: `-NoProfile` (disable profile scripts, not all startup logic); CMD: `/D` (disable AutoRun); Bash: `--noprofile --norc -i` (diagnostic, not normal login behavior).
3. Fresh Windows login environment with same shell.
4. Same inherited environment except selected overrides, e.g. remove `PSModulePath`, or use a known minimal PATH including the appropriate system and shell directories.
5. Minimal diagnostic environment.
6. Choose a different installed shell; disclose that this is not the same shell or semantics.

Construct the minimal environment from Win32/user APIs, not hard-coded `C:\Windows` or a particular username. Include required Windows and user identity/temp/profile variables; allow a shell-specific essential PATH. Validate against real shells. Show exactly what changes and what software may become unavailable. Never overwrite user/machine variables, registry or shell profiles.

### 7.6 Diagnostics UI

A launch failure panel should display:

```text
Shell: Windows PowerShell 5.1
Executable: C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe
Stage: Process started; shell exited during startup
Exit code: <observed value>
Startup output: Environment variable name or value is too long.
Environment findings: <measured, not guessed>

[Retry without profile] [Try fresh environment] [Compare environment]
[Try minimal environment] [Copy redacted report] [Edit profile]
```

Distinguish `CreateProcessW` failure, invalid CWD, executable missing, process start and immediate exit, PTY failure, renderer disconnect and optional integration failure. Fast successful commands can exit immediately, so use known shell context, exit status and captured startup output; avoid claiming an exact cause solely from timing or an error substring.

Do not automatically scan arbitrary variable subsets or repeatedly launch shells without consent: profile scripts may have side effects. A future supervised diagnostic isolation tool may perform controlled launches with profiles disabled and user-selected variables.

## 8. Shell discovery and profile system

### Discovery

| Shell | Discovery and launch strategy |
| --- | --- |
| Windows PowerShell 5.1 | Resolve OS system directory with native APIs; `WindowsPowerShell\\v1.0\\powershell.exe`. Account for WOW64/file-system redirection if shipping non-native builds. |
| PowerShell 7 | Probe registered installs and known installation paths, then validated PATH candidates for `pwsh.exe`. Treat stable and preview versions as separate profiles. |
| CMD | Resolve trusted native `cmd.exe`; preserve normal AutoRun behavior unless user explicitly requests `/D`. Clink is optional, never silently injected. |
| Git Bash | Discover Git for Windows via trusted installation records/known paths and validated candidates. Use `bin\\bash.exe` with `--login -i` for normal interactive sessions. Do not start `git-bash.exe` (a separate GUI launcher) as the PTY shell. |
| WSL | Use native `wsl.exe`; asynchronously enumerate installed distros with `--list --quiet` and version/status as needed. Detect no distributions, unavailable components, encoding differences and timeout. Never install or start a distro solely for discovery. |
| Custom | User chooses a concrete executable and argument array. Show the effective executable and launch context. Scripts require explicit shell adapters, not generic implicit evaluation. |
| Developer environments | Later: Visual Studio Developer Command Prompt, MSYS2, Cygwin, Nushell, Python and other CLI programs via dedicated adapters and tests. |

Discovery must not execute every executable on PATH. Probe versions only for validated candidates with bounded subprocess timeouts. Do not block application launch on WSL, network paths or optional integrations. Keep a cached result and expose refresh. For ambiguous or untrusted PATH candidates, require explicit user selection. Do not elevate for discovery.

### Profile schema (illustrative)

```json
{
  "schemaVersion": 1,
  "id": "local.pwsh7",
  "name": "PowerShell 7",
  "kind": "local",
  "shell": "pwsh",
  "executable": { "type": "discovered", "provider": "pwsh-stable" },
  "args": [],
  "cwd": { "type": "home" },
  "environment": {
    "base": "inherit",
    "overrides": [
      { "op": "set", "name": "EDITOR", "value": "code" }
    ]
  },
  "integration": "off",
  "appearance": { "theme": "default" },
  "closePolicy": "confirm-if-active"
}
```

Store user overrides independently of generated profiles, with stable discovery identities. Distinguish a missing executable from a deleted profile. Never silently substitute PowerShell 7 for 5.1, or vice versa. Keep default profile choice visible; for first run prefer installed stable PowerShell 7, then Windows PowerShell, then CMD, with explicit explanation.

### Launch quoting and argument safety

- `LaunchSpec` contains an absolute executable and ordered arguments, never a concatenated generic shell string.
- Windows still requires a command-line string for `CreateProcessW`. Use a tested MS CRT-style quoting encoder for conventional executables and dedicated rules for CMD/batch/PowerShell script modes, which can parse arguments differently.
- Do not use `ShellExecute` for routine PTY launch. Reserve it for explicit external link/file/elevation operations under separate policy.
- Test spaces, empty arguments, trailing backslashes, embedded quotes, Romanian characters, emoji, metacharacters and very long argument lists.
- Do not pass paths or user-supplied arguments through `/c`, `-Command` or Bash `-c` unless a specific user-selected shell command mode requires it. Treat command text as executable code; do not claim generic escaping makes arbitrary shell scripts safe.

## 9. Windows filesystem and current-directory behavior

- Use native paths without assuming a `C:` drive; handle drive roots, drive-relative paths, UNC, extended-length paths, spaces, non-ASCII characters, junctions, symlinks and network mounts.
- Resolve the current user's actual home and known folders (including OneDrive/redirected Documents). Avoid reconstructing them from username.
- Validate the initial directory with bounded asynchronous checks. If unavailable, show explicit fallback to home or prompt the user; do not hang on offline UNC paths.
- Support long paths where Windows manifest, OS policy, APIs and selected shell allow them. Do not blindly add `\\?\\` prefixes to shell commands.
- CMD does not normally support UNC directories as its current directory; support a clearly explained alternative (PowerShell or explicit CMD `pushd` behavior) without automatically creating mapped drives.
- WSL paths are not interchangeable with Windows paths. Use a typed directory reference (`WindowsPath`, `WslPath { distro, path }`, future `UnixPath`/`RemotePath`) and explicit conversion where supported. Test `wsl.exe --cd` options against installed WSL versions and avoid arbitrary command interpolation.
- For Git Bash and MSYS2, pass the native startup directory to the process and let the shell resolve its own view; do not globally change MSYS path conversion variables.

### Tracking the live working directory

Prefer optional shell integration (OSC 7, shell-specific cwd events). Treat terminal-output metadata as advisory, not authorization. Track `cwd`, `source`, `confidence`, `updatedAt` and platform context. If there is no reliable observation, label it as the launch directory or last known directory. Avoid brittle cross-process PEB reads as the primary mechanism. In particular, a failed working-directory query after a child exits is normal lifecycle information, not a fatal application error.

New tab/split behavior: inherit the selected pane's confirmed or last-known directory if compatible; otherwise use profile/project default with a visible indication. Do not treat arbitrary remote OSC output as permission to access local files.

## 10. Desktop UX and workspace manager

### Main window

```text
┌───────────────────────────────────────────────────────────────────┐
│ Workspace: Backend project      [Search / command palette]  [+]  │
├─────────────┬─────────────────────────────────────────────────────┤
│ Workspaces  │ PowerShell 7 | Git Bash | WSL Ubuntu | + v         │
│  Backend    ├───────────────────────────┬─────────────────────────┤
│  Frontend   │ PowerShell 7              │ WSL Ubuntu              │
│ Profiles    │                           │                         │
│  PowerShell │ PS D:\projects\api>      │ alex@host:/mnt/d/...$   │
│  CMD        │                           │                         │
│  Git Bash   ├───────────────────────────┴─────────────────────────┤
│  WSL        │ Shell, path, status, environment mode, diagnostics   │
└─────────────┴─────────────────────────────────────────────────────┘
```

- Optional collapsible sidebar, terminal tabs, split panes, full-screen and focus mode.
- Drag/reorder tabs and panes, duplicate profile or launch into a new pane, resize splits, rename/color tabs, pin sessions and show unread activity.
- Command palette for new shell, open workspace, change layout, search, edit profiles, environment diagnostics and appearance.
- Show actual shell identity prominently, including PowerShell 5.1 vs 7 and WSL distribution. On first run, explain why shell commands differ (`ls -la` is Bash syntax; CMD has `dir`).
- Profile editor includes executable/arguments, cwd, environment mode, override preview, appearance, optional shell integration and startup diagnostics.
- Workspace contains a layout tree, ordered tabs, profile IDs, preferred directories, last-known cwd and display settings. Provide project shortcuts and opening from Explorer later.
- Closing an active terminal or whole workspace prompts according to the close policy; when process activity cannot be observed reliably, do not falsely classify a session as idle.
- Settings changes apply to presentation immediately where possible and to new launches for process environment changes. Clearly indicate restart requirements.

### Terminal UX requirements

Use xterm.js for terminal content, with explicit font configuration and an optional WebGL renderer (fallback to supported non-WebGL rendering). Preserve each tab's instance across ordinary React updates; do not route output through React state. Keep scrollback bounded and configurable. Test GPU context loss, DPI changes, font fallback and resizing across monitors.

Support copy/paste, select-all, search, mouse reporting, bracketed paste, Unicode/emoji, combining characters, wide characters, IME, dead keys, AltGr, Ctrl+C interrupt versus copy, Ctrl+V paste versus shell semantics, Ctrl+Shift+C/V, application cursor mode and alternate screen. Respect OS keyboard layouts and screen readers; use xterm's accessible mode and keyboard-accessible UI. Avoid capturing common shell shortcuts as global application shortcuts unless configurable.

Use clipboard text only on explicit paste. For multiline paste, offer configurable confirmation and do not automatically append Enter. Bracketed paste must follow the application's negotiated terminal mode; it is not a guarantee that commands cannot run. Support selection-copy only when enabled by the user.

## 11. Optional shell integration

Build integration after raw terminal behavior is correct. Standard output remains a real terminal byte stream with or without integration.

- Support common shell-integration sequences such as OSC 133 prompt/command markers, OSC 7 directory metadata, and selected OSC 633 semantics where appropriate. Parse only bounded, recognized formats.
- Adapter-specific scripts for PowerShell, Bash, and eventually CMD/Clink if opted in. Prefer temporary/session-scoped injection when practical, but avoid replacing the user's startup scripts or changing shell semantics. Some shells require explicit installation of integration scripts; show the exact change and an uninstall method.
- Never bypass Windows PowerShell execution policy to activate optional integration. Respect existing PSReadLine, prompt customizations, conda/venv, Oh My Posh and other startup tools.
- Mark metadata as unsupported, partial or active; do not infer exact exit codes or command text from arbitrary screen output.
- Use authenticated session-scoped control channels for privileged operations. OSC metadata (even with a nonce) is not a trust boundary against a process running as the same user. Do not trigger sensitive actions on prompt marks.
- Command history indexing, searchable output and replay are opt-in future features. Do not capture keystrokes or passwords as history. Shell-provided history and terminal transcript are distinct data sources.

## 12. Domain contracts and IPC protocol

Illustrative Rust contract; exact lifetimes and async interfaces to be finalized in the prototype.

```rust
pub trait PtyBackend: Send + Sync {
    fn capabilities(&self) -> PlatformCapabilities;
    fn spawn(&self, spec: LaunchSpec) -> Result<Box<dyn PtySession>, LaunchError>;
}

pub trait PtySession: Send + Sync {
    fn take_reader(&self) -> Result<Box<dyn std::io::Read + Send>, SessionError>;
    fn take_writer(&self) -> Result<Box<dyn std::io::Write + Send>, SessionError>;
    fn resize(&self, size: TerminalSize) -> Result<(), SessionError>;
    fn wait_for_exit(&self) -> Result<ExitStatus, SessionError>;
    fn close(&self, mode: CloseMode) -> Result<(), SessionError>;
}

pub struct LaunchSpec {
    pub executable: std::path::PathBuf,
    pub arguments: Vec<std::ffi::OsString>,
    pub host_cwd: std::path::PathBuf,
    pub environment: EnvironmentSnapshot,
    pub size: TerminalSize,
    pub session_policy: SessionPolicy,
}
```

Blocking methods are called only from managed workers. The production design must define safe cancellation for independently owned readers/writers, single-consumer ownership, and platform-specific wait/close races. Shell-specific guest directory information belongs to the launch planner, not to generic PTY methods.

### IPC v1

| UI → core | Purpose |
| --- | --- |
| `profiles.list`, `profiles.refresh` | Cached discovery and explicit refresh |
| `profiles.save`, `profiles.delete` | Validated configuration changes |
| `sessions.create` | Profile ID, optional structured overrides and initial dimensions |
| `sessions.subscribe` | Authorize output subscription for the calling window; initialize before spawn or buffer a bounded startup prefix |
| `sessions.input` | Bounded input bytes |
| `sessions.resize` | Validated columns/rows |
| `sessions.ack` | Highest contiguous processed output byte offset |
| `sessions.close` | Requested graceful or force-close policy |
| `diagnostics.inspectEnvironment` | Redacted preview of effective launch environment |
| `diagnostics.retry` | Explicitly selected recovery mode, new session |
| `workspaces.load/save` | Versioned layout and metadata |

Core → UI events: `session.state`, `session.output`, `session.processExited`, `session.outputClosed`, `session.error`, `session.metadata`, `profiles.changed`, `diagnostics.updated`.

Use opaque session IDs, protocol version, bounded payloads, structured error codes and request IDs. Authorize ownership of each session against the calling desktop window; do not rely on session ID secrecy. Reject writes to ended sessions. Define duplicate ACK and resize handling. Native errors include operation name, Win32/HRESULT/OS error code where available and redacted contextual fields. A failed request must not crash the UI.

## 13. Persistence, configuration and workspaces

- Store configuration under platform app-data locations, with separate cache, logs and user settings. Provide a portable mode only after deciding how paths and credentials work.
- Example files: `settings.json`, `profiles.json`, `workspaces.json`, `themes/`, `logs/`.
- Version each document. Provide migration tests, previous-version backup, schema validation and safe recovery for corrupt JSON. Atomic replacement must handle Windows file locks and crash recovery; never delete the only good copy before a replacement succeeds.
- Store logical layout trees (`split` nodes with ratios, `terminal` leaves with profile references), not serialized React objects.
- Restore the workspace only on request or explicit preference. Do not persist process IDs as resumable process identities. Show missing shell or directory errors per pane; other panes still open.
- Preserve unknown fields when compatible; reject unsupported major versions without overwriting them.
- Environment override values can be sensitive. Store secret references in Windows Credential Manager or an OS-backed secret store rather than plaintext where practical. Warn before exporting literal values. Secrets passed to a shell can still be exposed to processes, output and OS-level inspection; do not promise secrecy from the shell itself.
- Do not persist raw inherited environment snapshots, session output, command input or clipboard by default.

## 14. Security and privacy threat model

A terminal intentionally executes programs with the user's privileges. The security goal is to prevent unexpected privilege amplification, terminal-output-triggered actions, unsafe UI bridges and accidental data disclosure—not to sandbox arbitrary commands that the user deliberately runs.

| Threat | Control |
| --- | --- |
| Malicious OSC sequences (clipboard, hyperlinks, titles) | Disable remote clipboard writes/reads by default, bound control sequence sizes, sanitize title text, allow only approved URL schemes and require deliberate link activation. |
| Terminal output rendered as HTML | Render exclusively through the terminal renderer or escaped plain text; never use `innerHTML` with shell output. |
| Compromised webview content invoking native functions | Local bundled assets only, restrictive CSP, minimal Tauri capabilities, no remote page access to IPC, schema and ownership validation. |
| Executable hijacking through PATH/current directory | Absolute trusted shell paths, safe discovery and explicit approval of ambiguous custom executables; do not silently execute binaries found in cwd. |
| Shell argument injection | Structured arguments, explicit shell-script modes, tested Windows-specific quoting; no generic string interpolation. |
| Cross-session environment contamination | Immutable per-child snapshots and explicit native environment blocks. |
| Unintentional secret capture | Redact environment values and command text from logs; no default recording; explicit export preview. |
| Elevation | Run normal app non-elevated. Admin sessions in separate explicitly elevated app/window/process context; do not mix privileged and standard tabs through a shared uncontrolled IPC bridge. Defer integrated elevation until reviewed. |
| Supply chain | Pin dependencies, review licenses, CI vulnerability scanning, SBOM, signed installers and verified signed updates. |
| Resource exhaustion | Bound scrollback, queues, IPC messages and session counts; cancel workers; validate resize/input/metadata payload sizes. |

Optional SSH integration must honor OpenSSH host-key verification and user configuration. Never automatically accept unknown host keys, disable verification or save plaintext private-key passphrases. Missing `.ssh/config` is a valid normal state; permission errors and malformed files are localized warnings. Do not create files or directories simply to silence a missing optional configuration warning.

No cloud account, telemetry, crash upload or AI assistant is required. If introduced, telemetry and diagnostic upload must be explicit opt-in with clear disclosure of collected fields.

## 15. Diagnostics and observability

### Structured event categories

`app.start`, `shell.discovery`, `environment.snapshot`, `launch.plan`, `pty.create`, `process.spawn`, `session.running`, `process.exit`, `pty.drain`, `session.close`, `integration.warning`, `renderer.backpressure`, `settings.migration`.

Log bounded event records with timestamps, correlation/session ID, stage, shell family/version when available, Windows build, elapsed time and native error code. No environment values, command contents or output transcripts in standard logging. Paths and variable names can themselves reveal private information; make exports explicitly reviewable and redact home-directory prefixes and sensitive names where possible. Captured startup output may contain secrets: display only in the user's terminal by default and include in support reports only with explicit approval.

### Native terminal probe CLI

Build `terminal-probe.exe` before the full UI to exercise core functionality independently of WebView2. Proposed commands:

```text
terminal-probe env inspect --lengths-only
terminal-probe env compare --base inherit --against fresh
terminal-probe shells list
terminal-probe launch --profile powershell-5.1 --mode inherit
terminal-probe launch --profile powershell-5.1 --mode no-profile
terminal-probe launch --profile powershell-5.1 --mode minimal
terminal-probe doctor --redacted
```

These are proposed product commands, not existing executables. The probe should verify direct launch, environment block size, exact shell selection, output capture and exit status; diagnostic launches use the same core as the desktop app. Add an argument/environment echo fixture that outputs only expected sentinel values or lengths, not arbitrary secrets.

Expose a UI 'Doctor' page with app version, OS build, architecture, WebView2 version, ConPTY availability, installed profiles, missing optional integrations, recent launch failures and redacted export. Doctor checks must not modify OS state.

## 16. Compatibility and quality assurance

Real Windows execution is mandatory. Unit tests alone cannot establish shell behavior. Use a mix of hosted Windows CI, controlled Windows VM images and manual testing on physical hardware for IME, DPI, GPU and UAC. Pin OS/runtime details for each run.

### Test matrix

| Area | Required cases |
| --- | --- |
| Shells | Windows PowerShell 5.1, stable PowerShell 7, CMD with/without AutoRun, CMD with opt-in Clink, Git Bash, installed WSL distributions, custom console app |
| OS | Oldest/newest declared Windows 11 builds, including pre-/post-24H2 teardown behavior if supported; optional Windows 10 19045; ARM64 later |
| Environments | Normal inherited/fresh/minimal; duplicate `Path`/`PATH`; malformed entries; path lengths around 1K, 8,191, 8,192 and 32K; oversized total block of small variables; long `PSModulePath`; empty and missing keys; Unicode; hidden drive entries; concurrent independent overrides |
| Shell startup | Broken profile, module-path contamination across PowerShell versions, missing executable, invalid cwd, startup exit before prompt, optional SSH config absent, slow/unresponsive discovery |
| Paths | Spaces, Romanian and other non-ASCII characters, emoji, long paths, UNC, inaccessible/deleted folders, redirected home, OneDrive, non-C drive, WSL guest paths |
| I/O | Fragmented UTF-8/VT, sustained output, long lines, output with no newlines, rapid input, multiline paste, binary-like control traffic, alternate screen |
| Programs | `git`, `npm`, `node`, `bun` when installed, Python REPL, interactive `fzf`, `vim`/`nvim`, WSL `top`, `ssh`, interactive password prompt |
| Lifecycle | Repeated launch/close, fast exit, close during spawn, child processes, saturated queues, resize during close, detached children, renderer crash, app shutdown |
| UX | Multiple tabs/splits, inactive sessions, keyboard shortcuts, IME, AltGr, high DPI, multi-monitor, screen reader, GPU loss, workspace restore |
| Security | Malicious OSC/links, invalid IPC, cross-window session access, oversized messages, malformed config, secret redaction, update-signature rejection |

### Regression scenario: the original PowerShell failure

1. Build a disposable Windows test fixture with controlled long environment variables, a polluted `PSModulePath`, PATH overlays and a shell profile that emits a distinct sentinel. Do not alter the real user's registry or profiles.
2. Spawn 5.1 and 7 directly through ConPTY, with controlled startup modes and exact environment snapshot IDs.
3. Compare results with a native reference launcher and Windows Terminal on the same VM. Reproduce the exact startup message if possible; otherwise record which synthetic cases exercise the failure class.
4. Assert no hidden CMD/Clink intermediary, no mutation of parent environment, correct startup failure classification, captured exit code and available recovery choices.
5. Verify a successful clean/minimal retry where the shell supports it, while retaining the original profile and environment for future launches.
6. Assert that a missing `.ssh/config` never blocks PowerShell discovery or launch and post-exit CWD lookup is not treated as a fatal error.

### Automated tests

- Rust unit tests: environment comparator/parser/serializer, overlay precedence, quoting vectors, launch validation, state machine, migration and redaction.
- Property/fuzz tests: Windows argument encoding with a native argv fixture, environment parsing, arbitrary Unicode and malformed input; terminal metadata parsers; no panics on invalid IPC.
- Native integration tests: ConPTY fixture, real shells, exit/drain ordering, fault injection and handle cleanup. Use timeouts and preserve logs for failures.
- UI tests: tabs, splits, settings, diagnostics, keyboard interaction, simulated lifecycle events and schema migration. Run DOM tests in browser and a separate desktop end-to-end harness for actual Tauri behavior.
- Performance tests: output throughput, input latency, startup and memory; compare against a reference terminal with equivalent workload.

## 17. Performance objectives and release gates

These are proposed budgets, not measured performance. Establish a baseline on a named reference machine (e.g. Windows 11 x64, modern 8-core CPU, 16 GB RAM, SSD, WebView2) and disclose OS/runtime/build, display settings, shell profile and workload. Report p50/p95 where relevant.

| Metric | Initial target |
| --- | --- |
| Cold app startup to interactive UI | p95 ≤ 2.0 s on reference machine |
| Warm PowerShell 7 / CMD spawn | p95 ≤ 1.5 s to first usable prompt on clean local profile; distinguish shell and app overhead |
| Input-to-visible echo | p95 ≤ 35 ms for normal interactive workloads |
| Throughput | Sustain ≥ 5 MiB/s of representative output without growing queues indefinitely; tune against renderer limits |
| Rapid resize | No deadlocks, crashes or terminal state corruption |
| 100 sequential open/close cycles | No leaked session handles/workers; stable post-GC/settled memory trend |
| 10 active local sessions | Responsive UI; per-session bounded queues and configurable scrollback |
| Failed launch | Structured error and recoverable UI, never app crash |
| Startup independence | Optional missing SSH/WSL configuration cannot block local terminals |

Measure steady-state resident memory across app/webview/child processes separately, queue high-water marks, GPU usage and renderer processing time. Establish memory budgets during the spike; do not promise a fixed total memory footprint before observing shell/runtime overhead. Measure first usable prompt via fixture markers rather than assuming first output equals readiness.

Windows 1.0 is blocked until all must-have shell/OS combinations pass and no critical lifecycle, environment corruption, security or keyboard-input defects remain. Performance misses require documented trade-offs or optimization, not quietly weakened claims.

## 18. Implementation roadmap

Use milestone exit criteria, not fixed dates. Estimates depend on the feasibility spike, native Windows experience and hardware availability. The following order deliberately prioritizes the backend before advanced UI.

| Phase | Deliverables | Exit criteria |
| --- | --- | --- |
| P0 — Feasibility | Rust ConPTY probe, Tauri/xterm demo, IPC/load test, comparison with portable-pty and Electron | Direct 5.1/7/CMD spawn, interactive input/resize, clean shutdown, measured transport and IME behavior |
| P1 — Native foundation | RAII handles, process launch, environment blocks, lifecycle, typed errors and fixtures | Windows shell and environment regression suite passes; no silent fallback or leaks |
| P2 — Environment doctor | Discovery, immutable overlays, fresh/minimal/no-profile modes, redacted compare | Reproducible diagnostic scenarios and safe retries; optional integration failures isolated |
| P3 — Terminal UI | xterm renderer, tabs, bounded streaming, clipboard/search, shortcuts, accessible controls | Multi-shell use and full-screen TUIs work; responsive under pressure |
| P4 — Windows product | Splits, workspaces, profile editor, WSL/Git Bash, theme, diagnostics UX, config migration | Core workflow test suite passes, real Windows VM matrix complete |
| P5 — Release hardening | Installer, signed builds/updates, compatibility docs, crash handling, threat review and beta | Release gates met; documented known limitations and recovery steps |
| P6 — Cross-platform | macOS PTY/discovery/paths, then Linux PTY/discovery/paths, packaging and platform matrix | Same core contracts pass with platform-specific conformance tests; no Windows regression |
| P7 — Extensions | SSH manager/SFTP, persistent sessions, serial, command indexing, automation and optional extensions | Separate security/architecture review and product validation |

### Initial backlog (P0–P2)

| ID | Task | Depends on | Priority |
| --- | --- | --- | --- |
| WTM-001 | Initialize Cargo/pnpm workspace, pinned Rust/Node toolchains, lint and CI | — | P0 |
| WTM-002 | Write architecture and OS compatibility ADRs | 001 | P0 |
| WTM-003 | Implement Win32 RAII and native error mapping | 001 | P0 |
| WTM-004 | Build ConPTY spawn/read/write/resize/exit probe | 003 | P0 |
| WTM-005 | Implement native argument fixture and Windows quoting tests | 003 | P0 |
| WTM-006 | Implement native environment snapshot and UTF-16 block serialization | 003 | P0 |
| WTM-007 | Add real Windows 5.1/7/CMD integration tests | 004–006 | P0 |
| WTM-008 | Prototype Tauri/xterm byte stream with ACKs and bounded buffering | 004 | P0 |
| WTM-009 | Benchmark and verify WebView2 renderer/IME; record stack decision | 008 | P0 |
| WTM-010 | Implement lifecycle state machine, independent workers, cancellation | 004 | P0 |
| WTM-011 | Test shutdown, output drain, handle ownership and Job Object policy | 010 | P0 |
| WTM-012 | Implement trusted shell discovery and profile identities | 005 | P0 |
| WTM-013 | Implement environment overlay rules, case collisions and provenance | 006 | P0 |
| WTM-014 | Implement fresh environment mode and validation | 013 | P0 |
| WTM-015 | Implement minimal/no-profile recovery modes | 012–014 | P0 |
| WTM-016 | Build original failure-class regression fixtures | 007, 015 | P0 |
| WTM-017 | Implement redacted diagnostic error/event contract | 010, 013 | P0 |
| WTM-018 | Implement typed IPC and per-window session authorization | 009, 010, 017 | P0 |
| WTM-019 | Build diagnostic CLI and first UI launch failure panel | 015, 017, 018 | P0 |
| WTM-020 | Document limitations and run compatibility gate | 007, 011, 016, 019 | P0 |

### Definition of done for every task

- Clear behavior and explicit failure paths; tests for success and relevant edge cases.
- No global environment/profile changes unless a separately approved feature explicitly performs them (not in MVP).
- Code review of native ownership, privilege boundaries, errors and cancellation as appropriate.
- Reproducible commands, lint/format checks and passing CI.
- Compatibility assumptions documented; unsupported behavior is visible to the user.

## 19. Cross-platform expansion

Prepare portability from day one, but implement only the Windows adapter initially. Keep native handles, registry access, UTF-16 environment blocks, CMD quoting and ConPTY flags out of shared public UI state.

| Capability | Windows | macOS | Linux |
| --- | --- | --- | --- |
| PTY | ConPTY | POSIX PTY via mature crate or native adapter | POSIX PTY via mature crate or native adapter |
| Environment | Case-insensitive, UTF-16, Windows login environment | Case-sensitive, OS strings, GUI vs login-shell environment differences | Case-sensitive, OS strings, desktop vs login environment differences |
| Default shells | PowerShell/CMD | zsh, configured user shell | User's configured shell, Bash/zsh/fish |
| Lifecycle | Process handles, ConPTY, optional jobs | Process groups, signals, terminal foreground group | Process groups, signals, terminal foreground group |
| Paths | Drives, UNC, WSL | POSIX paths, APFS behavior | POSIX paths, mounts, symlinks |
| Desktop renderer host | WebView2 | WKWebView | WebKitGTK |
| Packaging | NSIS, Authenticode signing | Signed/notarized app bundle | AppImage/deb/rpm according to target distros |

A Unix backend must correctly establish a controlling terminal, session/process groups, window-size changes and signals such as SIGWINCH; do not simply spawn a child with pipes. GUI apps may inherit different environments from login shells, especially on macOS. Provide explicit login-shell behavior rather than globally executing shell startup scripts to reconstruct an environment. Handle non-UTF-8 OS strings without corrupting executable paths or environment values.

Use common backend conformance tests plus native OS-specific suites. Treat platform capabilities as data (e.g. available launch modes, elevation, cwd support). WSL running on Windows is not evidence that the app supports native Linux.

## 20. Later features and product boundaries

After Windows 1.0, prioritize based on actual user demand:

- SSH connection manager, saved hosts, host-key verification, agent support, optional SFTP browser and remote workspace profiles. Native OpenSSH passthrough may arrive earlier without a custom SSH implementation.
- Persistent terminal broker, authenticated local IPC and live session reattachment. This is a separate architecture milestone: session process ownership, terminal state snapshot/replay, crash recovery and bounded retained output must all be resolved.
- Command palette snippets and reusable tasks, with visible target session and preview before execution. No automatic broadcasting of password input or destructive commands to multiple sessions.
- Project environment sets, task runner, repository-aware workspace metadata and per-project default profiles. No implicit execution of untrusted project configuration.
- Port forwarding and serial terminal, with explicitly selected interfaces and permissions.
- Encrypted configuration synchronization and optional team sharing, excluding secrets and transcripts by default.
- Optional AI assistant for explaining errors, proposing commands and summarizing user-approved output. Do not auto-execute proposals or upload terminal contents without explicit consent.
- Plugin API only after the native/security contract stabilizes; capability-scoped extensions with trust and revocation controls.

Avoid building a new shell, a full IDE, Docker runtime, SSH protocol implementation or GPU terminal renderer prematurely. The first product succeeds if local shells and workspaces are dependable.

## 21. Key risks and mitigations

| Risk | Mitigation |
| --- | --- |
| ConPTY quirks vary across Windows builds | Pin compatibility matrix; native conformance suite; stage-specific diagnostics; version-gate optional APIs |
| WebView2/IME/rendering performance insufficient | Feasibility gate, benchmark renderer alternatives, keep Rust core host-independent |
| Shell startup depends on user profile and inherited environment | Preserve default behavior; explicit diagnostic retries and environment comparison; no claims of universal repair |
| Custom environment handling creates corruption | Native APIs, UTF-16 round-trip fixture, case-insensitive semantics, per-child immutable blocks and no registry writes |
| Shutdown deadlocks and orphan processes | Separate I/O workers, explicit handle ownership, cancellation and build-specific teardown tests |
| Remote or terminal output reaches privileged APIs | Isolated renderer, scoped IPC, bounded metadata parsing and user-mediated actions |
| Scope expands before reliability is proven | Local shell core first, SSH and persistence later, milestone exit gates |
| Cross-platform abstraction becomes Windows-centric | Keep process, path, environment and shell semantics behind distinct platform interfaces; conformance tests before adding OS support |

## 22. Primary engineering references

Consult the official documentation during implementation; pin actual dependency versions and supported Windows builds in the repository. The architecture above is a proposed design, not an assertion that all combinations have already been tested.

- Microsoft: [Creating a Pseudoconsole session](https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session), [CreatePseudoConsole](https://learn.microsoft.com/en-us/windows/console/createpseudoconsole), [ClosePseudoConsole](https://learn.microsoft.com/en-us/windows/console/closepseudoconsole), [Pseudoconsoles](https://learn.microsoft.com/en-us/windows/console/pseudoconsoles).
- Microsoft: [CreateProcessW](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessw), [Environment variables](https://learn.microsoft.com/en-us/windows/win32/procthread/environment-variables), [GetEnvironmentVariableW](https://learn.microsoft.com/en-us/windows/win32/api/processenv/nf-processenv-getenvironmentvariablew), [CreateEnvironmentBlock](https://learn.microsoft.com/en-us/windows/win32/api/userenv/nf-userenv-createenvironmentblock), [CMD command-line length limitations](https://learn.microsoft.com/en-us/troubleshoot/windows-client/shell-experience/command-line-string-limitation), [setx caveats](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/setx).
- Microsoft: [Windows PowerShell 5.1 PSModulePath](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_psmodulepath?view=powershell-5.1), [Migrating to PowerShell 7](https://learn.microsoft.com/en-us/powershell/scripting/whats-new/migrating-from-windows-powershell-51-to-powershell-7), [WSL commands](https://learn.microsoft.com/en-us/windows/wsl/basic-commands), [Windows Terminal FAQ](https://learn.microsoft.com/en-us/windows/terminal/faq), [Windows Terminal shell integration](https://learn.microsoft.com/en-us/windows/terminal/tutorials/shell-integration), [VS Code shell integration](https://code.visualstudio.com/docs/terminal/shell-integration).
- Tauri: [Architecture](https://v2.tauri.app/concept/architecture/), [Process model](https://v2.tauri.app/concept/process-model/), [Documentation](https://v2.tauri.app/).
- xterm.js: [Documentation](https://xtermjs.org/), [Flow control](https://xtermjs.org/docs/guides/flowcontrol/), [Security](https://xtermjs.org/docs/guides/security/).
- Reference implementations for comparison: [Windows Terminal](https://github.com/microsoft/terminal), [Tabby](https://github.com/Eugeny/tabby), [node-pty](https://github.com/microsoft/node-pty), [WezTerm](https://github.com/wez/wezterm), [portable-pty crate](https://docs.rs/portable-pty/).

## 23. Decisions requiring validation

The plan assumes a developer-oriented, local-first desktop app, a Rust/TypeScript stack, Windows 11 as the primary support target and a reliability-focused first release. These are engineering choices, not constraints explicitly supplied by the product owner. Validate them during P0. Product name, license, monetization, final Windows version policy, ARM64 timeline and remote-session priority remain open. No implementation, benchmark or real Windows test has been completed as part of this planning document. The precise cause of the motivating Tabby/PowerShell failure remains undiagnosed.

**First implementation action:** create the Rust workspace and native `terminal-probe` CLI. Prove that the launch planner and ConPTY backend can start a selected shell with a deliberately controlled Windows environment, stream input/output, resize and terminate reliably. Only then build the production terminal interface.
