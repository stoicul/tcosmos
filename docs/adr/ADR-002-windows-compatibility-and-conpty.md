# ADR-002: Windows Compatibility Policy and ConPTY Teardown

- Status: Accepted
- Date: 2026-11-29

## Decision

- Primary target: Supported Windows 11 x64 releases with native ConPTY (`CreatePseudoConsole`) and WebView2.
- No WinPTY or redirected-pipe fallback for interactive terminals. If ConPTY is unavailable, fail explicitly with structured native error diagnostics.
- Direct shell launch only: every shell starts via its resolved absolute executable path and explicit arguments without hidden `cmd.exe` / Clink / login-shell intermediaries.
- Teardown: track process exit (`WaitForSingleObject` on the process handle) and output pipe EOF separately; coordinate `ResizePseudoConsole` and `ClosePseudoConsole` with a dedicated synchronization state to prevent deadlocks across pre- and post-Windows 11 24H2 ConPTY behaviors; bound drain wait times when detached child processes inherit pipe handles.
- Job Objects: attempt `CreateJobObjectW` + `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` before resuming a suspended process when policy requests tree ownership; if assignment fails (e.g. restricted nested job), degrade gracefully and record `JobCleanupCapability::Degraded` in session diagnostics.
