# Dolby Vision Converter — Architecture

> **Scope:** Target C# architecture and agreed design constraints. This is not a description of current PowerShell behavior or implemented software. `Conversion-Pipeline.md` records the observed PowerShell workflow; the Functional Requirements define product behavior.

## 1. Purpose and release scope

DVC is a Windows desktop application for converting supported Dolby Vision Profile 7 MEL MKV sources to Profile 8. The first usable release is MEL-only. FEL is deliberately deferred until the WinForms application and application update mechanism are operational. Until its implementation phase, FEL is reported as `Skipped – Unsupported` / `Not implemented yet`, not as a missing-dependency failure. Profile 8 source files are recognised and skipped without conversion work, except targeted Recovery Validation for DVC's own interrupted conversion.

DVC is video-only. It replaces the video stream while preserving every non-video stream and relevant container information present in the source: all audio/subtitle tracks, chapters, attachments and associated metadata. It does not select, filter, prepare or transform tracks. The source may already have been prepared before DVC receives it.

HDR10+ support is not established by the current pipeline and must not be implied.

## 2. Technology direction

- C# and .NET 10.
- Windows Forms for the initial desktop and tray interface.
- Windows execution-state API to prevent system sleep during active conversion while allowing display sleep.
- External tools launched as hidden child processes under the standard user account.
- Application binaries in the user-selected installation directory; authoritative writable settings, queue/checkpoint data, history and application logs under `%LOCALAPPDATA%\DolbyVisionConverter`.
- Per-film intermediates under the configured working root. Final and publishable temporary MKVs are alongside the source on the same volume.

Confirm installed SDK/runtime, installer and filesystem/API constraints during technical research; do not hard-code machine-specific paths.

## 3. Logical layers

### Desktop application

Main status/queue window, settings/results views, tray icon/context menu, activity window, notifications and safe shutdown controls. The UI is a client of the engine and does not own conversion lifetime. Same-session second launch foregrounds the existing instance. A launch from another Windows user/session exits with a generic message; no cross-session signalling or data exposure is permitted.

### Pipeline engine

Loads and validates typed/versioned pipeline definitions, resolves dependencies and conditions, selects implemented processing paths, executes sequential steps, coordinates checkpoint/recovery, publishes progress/status, handles pause/terminate/failure and runs cleanup only after successful commit. It is domain-neutral: Dolby Vision rules and tool commands belong in modules/configuration.

### Step modules

Contain source analysis, extraction, Profile 7 demux/RPU preparation, MEL encoding, later FEL encoding, VUI tagging, RPU injection, elementary-stream checks, MKV muxing, Conversion Validation, Recovery Validation and cleanup. Modules are statically compiled initially; dynamic loading is not justified.

### Shared services

Process runner, structured logging/activity, checkpoint and queue persistence, file/work-directory management, output publication, configuration/tool-path resolution, readiness checks, progress, cancellation coordination, sleep prevention, local diagnostic-report export and the user-invoked update service.

## 4. Suggested solution structure

```text
Dvc.sln
src/
  Dvc.App/                 Windows Forms host and presentation
  Dvc.Engine/              Platform-independent domain/orchestration
  Dvc.Infrastructure/      External dependency implementations
tests/
  Dvc.Engine.Tests/        Engine tests without launching the UI
  Dvc.Infrastructure.Tests/Infrastructure tests
  Dvc.TestProcesses/       Synthetic child-process executable
```

The initial scaffold contains no conversion-module project; add one only
when real modules are introduced. `Dvc.Engine` has no project references.
Infrastructure references Engine, App composes Engine and Infrastructure,
and tests reference only the production project they exercise.

## 5. Step contract and validation terminology

A step has a stable ID, display name, implementation ID/version, declared inputs/outputs, prerequisites, dependencies, execution behavior, validation/reuse policy, structured progress/log reporting and safe cancellation behavior. Shared infrastructure must not be reinvented in each module.

The engine distinguishes these operations:

- **Normal Conversion:** executes a new conversion. It uses inexpensive preconditions and process-exit checks; final acceptance requires Conversion Validation.
- **Recovery Validation:** a targeted check of artifacts belonging to DVC's own interrupted/uncertain conversion, driven by its checkpoint and intermediate state. It is not a user-invoked validator for arbitrary MKVs.
- **Conversion Validation:** runs after conversion/muxing against the publishable temporary MKV and compares it with the source. It must not perform a second full video decode. Pass/Warning/Fail results are recorded; Fail prevents publication.

There is no general-purpose Full Validation mode or `ValidateExistingProfile8` entry point. A Profile 8 source is skipped without validation. A DVC recovery may validate a temporary or final Profile 8 output only when checkpoint/intermediate evidence associates it with that conversion attempt.

Illustrative module contract (not a frozen API):

```csharp
public interface IConversionStep
{
    string Id { get; }
    string Name { get; }
    string ImplementationVersion { get; }
    Task<StepResult> ExecuteAsync(ConversionContext context, CancellationToken cancellationToken);
    Task<ValidationResult> ValidateForRecoveryAsync(ConversionContext context, CancellationToken cancellationToken);
}
```

Normal step checks and final Conversion Validation may be separate services/contracts where that makes ownership clearer. Do not reintroduce a generic `Full` validation level.

## 6. Execution and lifecycle

1. Resolve configuration and cached readiness; recheck requirements before queue start/resume.
2. Analyse the source using the short RPU sample. Fail closed on command failure or unrecognised output.
3. If Profile 8, record `Already P8` in queue-level Activity/Queue Report and continue. Do not create a film work directory, per-film conversion log, Conversion History or Performance History record.
4. If FEL is identified before FEL is implemented, report `Skipped – Unsupported`. MEL readiness remains independent.
5. For supported MEL, validate source identity and required inputs before each major stage, execute sequentially, await/reap processes and validate artifacts.
6. Run Conversion Validation against a unique temporary MKV in the source directory.
7. Publish using a same-directory, same-volume atomic no-overwrite rename. Persist commit state and history before marking Completed.
8. Cleanup only after commit. Cleanup failure leaves Completed with a warning and retains leftovers.

Pause is boundary-based: finish the current step and its child processes, checkpoint, then pause. UI status while waiting is `Pausing after current step`. Terminate is the explicit way to stop a running/hung step; request graceful stop, wait a bounded period, force terminate if necessary, reap all children and persist recovery state.

## 7. Output publication and recovery transaction

- The configured working root stores ordinary intermediates. The publishable temporary MKV is created alongside the source/final destination so the final rename is same-volume.
- The temporary filename is unique. Checkpoint both the exact temporary path and intended final path before beginning publication.
- Conversion Validation runs against the temporary MKV. A failed validation prevents publication; retain evidence according to failure/recovery policy.
- Publish with an atomic, no-replace operation. Never overwrite an existing final path. If a competing process creates it, retain the validated temporary MKV and report `Output Collision`.
- A film is not Completed until publication and durable Completed/checkpoint/history commit have both succeeded. Cleanup follows commit.
- If DVC crashes after publication but before commit, recovery uses the persisted paths and conversion-attempt checkpoint. It does not associate a file with an attempt merely because it reports Profile 8.
- If only the temporary file exists, verify attempt ownership and run Recovery Validation. If valid, attempt no-overwrite publication without re-encoding.
- If only the final file exists, verify its association with the attempt and run Recovery Validation; if valid, complete the commit without re-encoding.
- If both exist, validate the final file first. If it passes, complete the commit and retain the temporary file until the commit is safely recorded; cleanup may then remove it. If the final fails, preserve both and require investigation.
- If ownership is uncertain, files differ unexpectedly, or validation fails for an unexplained reason, preserve evidence and require user intervention. Never guess, overwrite or silently delete potentially useful artifacts.
- The exact Windows API, filesystem assumptions, flush/durability semantics and crash guarantees for atomic publication/checkpoint writes remain technical research items. If the destination filesystem cannot provide the required no-replace same-volume behavior, fail safely rather than silently falling back to copy-and-delete.

## 8. Source identity and recovery trust

Source identity is exactly full absolute path, file size and last-write timestamp in UTC. No full-file hash or stronger fingerprint is required by the agreed policy. Recheck these attributes before source analysis, before each major processing stage that reads the source, before Conversion Validation and before publication/final acceptance. Any mismatch stops processing, invalidates affected work and requires a fresh conversion from the beginning.

This policy has an accepted limitation: a source can be modified while preserving these attributes or in a race between check and read. Do not claim cryptographic/content identity. Research practical file-sharing/read consistency and document the guarantee; do not silently add hashing.

Recovery uses checkpoint/intermediate facts, not a general source-validation entry point. If the source is unavailable, retain recovery data and do not reanalyse or trust it by guesswork. Only reuse stages whose source identity, settings, tool/module versions, command identity and validation satisfy their reuse contract.

## 9. Process runner, logging and activity

- Launch hidden child processes; continuously drain stdout/stderr asynchronously.
- Record executable, arguments, working directory, process identity, timestamps, exit code and relevant output.
- Await process exit and inspect every relevant exit code before step completion.
- For future FEL, observe VSPipe and FFmpeg independently, coordinate peer stop/failure, close pipes and reap both.
- Distinguish user cancellation, process failure, app shutdown, pause request and environmental interruption.
- Queue-level Activity is persisted with queue data under `%LOCALAPPDATA%\DolbyVisionConverter`. It records queue decisions such as Profile 8 skips and requirements skips. Such events do not create per-film conversion logs or conversion/performance records.
- Unsupported source conditions use a reusable structured event, not condition-specific logging. Record stable reason code, timestamp, DVC version/build, detection outcome, relevant technical properties/evidence and tool/version information. Persist locally and include relevant events in queue-level Activity and Queue Reports. Do not transmit them automatically.
- For multiple-video-track input, record the stream inventory and available codec, resolution, frame rate, bit depth/pixel format and Dolby Vision details, plus inventory-tool/version and detection evidence.
- **Export Diagnostic Report** is an explicit local user action. Show report contents/categories for review and confirmation before writing. Exclude source filenames/full paths, film titles, Windows usernames and unrelated media-library information by default, including identifying values embedded in messages, command details or tool output; never include source media, credentials, access tokens or secrets. DVC does not email, launch an email client, upload or transmit the report.
- Per-film conversion logs and performance measurements are limited to films that actually enter conversion processing, according to the Functional Requirements.

## 10. Readiness and queue behavior

Queue creation/file addition is available regardless of readiness. At processing time, inspect the video-track inventory before Dolby Vision sample extraction, then classify the source and decide its path. The initial release supports exactly one video track. More than one video track is unsupported regardless of order, flags or metadata: do not select a track or convert; mark the item `Unavailable` with reason code `MultipleVideoTracksUnsupported`, record the structured unsupported-input event, create no per-film conversion working directory and continue the queue. Profile 8 items remain processable without conversion dependencies. FEL is displayed as `Not implemented` until its implementation phase and is not reported as missing/incompatible. Once FEL exists, evaluate MEL/FEL readiness independently.

If a dependency becomes unavailable during a queue, safely finish or interrupt the active step according to its failure class, then continue analysing subsequent items. Process films whose implemented path remains available; when a film requires the unavailable path, mark `Skipped – Requirements`, record the missing dependency and continue. Profile 8 remains `Already P8`. Do not silently switch encoders. User recheck/resume behavior follows the Functional Requirements.

## 11. Persistence, settings and platform safety

Checkpoints and queue state are versioned and corruption-safe. Record pipeline/schema versions, source identity, settings, module/tool versions, step state, command identity, input/output paths/identities, validation results and failure/interruption details. Do not reuse incompatible state. Use atomic temp/flush/replace/backup patterns only with verified Windows/filesystem semantics; the exact durability mechanism is an open technical research item.

Settings include CQ 22 and NVENC P7 as current defaults; VapourSynth threads default to the detected logical processor count at first launch and are persisted, with user selection from 1 through the detected maximum. These are settings, not hard-coded machine assumptions.

Same-session second launch foregrounds the existing instance. Another Windows user/session receives only a generic already-running message and exits. Do not use cross-session signalling or expose another user's data. The implementation must enforce appropriate per-user/session ACLs; a global mutex alone is not sufficient.

### Offline-first update and About information

DVC performs no telemetry, usage analytics, automatic diagnostic upload,
startup update check or background update polling. It has no account or
registration requirement and remains usable offline. The user may select
**Check for Updates** in App Information; release lookup and **Download
Installer** are separate explicit actions. Update-service failure cannot
block local startup or application features. Verify the expected
publisher signature before installation; a checksum alone is not
authenticity evidence. Manifest trust, signing identity, key management
and hosting remain research/design questions. App Information states
DVC's independent operation and manual diagnostic-report sharing, and
shows `[AUTHOR_SUPPORT_EMAIL — to be supplied]` and
`[PROJECT_WEBSITE_URL — to be supplied]` until final details are provided.
The project website/hosting may provide project and release information,
release notes, a current-version/download manifest and installer
packages; no user account is required.

## 12. Testing and parity

Test pipeline ordering/conditions, MEL-first unsupported-FEL handling, P8 short-circuit, multiple-video-track unsupported handling and event contents, queue-only P8 behavior, dependency changes, process stdout/stderr and exit handling, pause/terminate, checkpoint corruption/invalidation, source identity mutation, publication races, crashes at each transaction boundary, Recovery Validation, cleanup failure, diagnostic-report privacy/review, offline/update-service failure behavior, UI minimisation, single-instance isolation and sleep-prevention lifecycle.

Compare the initial MEL conversion content/commands with the unchanged PowerShell baseline on representative MEL samples. FEL parity is not a gate for the MEL release and is assessed only when FEL is implemented. Record intentional deviations, especially Profile 8 skip behavior and safer output publication. Historical PowerShell behavior must not be rewritten to match the C# design.

## 13. Agreed operational clarifications

- Queue History Pending is persistent application data under Local AppData, outside disposable per-film working directories. Film cleanup and working-root migration cannot remove the only unarchived batch history copy. Retain pending data until archive persistence is verified.
- Outstanding Work Export is non-destructive through write and verification. Only after verification and explicit user confirmation may the unfinished local queue/recovery state be retired for an update. Update is blocked while any unfinished recovery state remains; completed history is preserved.
- Failed and Unavailable outcomes remain immutable historical records. Explicit retry/path correction creates a new attempt linked to the prior item; validate source identity and requirements, and reuse only trusted recovery artifacts. Outstanding Work Export includes Pending/unprocessed, Failed, Interrupted and Unavailable items; excludes Cancelled and completed items.
- Distinguish Pause (queue-level state), Terminate (active item becomes Interrupted and remains recoverable), Cancel (active film only; mark Cancelled, commit report/diagnostics, clean disposable intermediates, then continue queue), and abnormal shutdown (recovery offered on next launch). Cancelled items are not resumable and excluded from Outstanding Work Export. Keep `Interrupted – Insufficient Storage` as the specific storage interruption.
- Profile 8 source-analysis diagnostics belong in persistent queue-level Activity, including dovi_tool command outcome and unrecognised/failure output. No per-film conversion log or film working directory is created for Profile 8 classification.

