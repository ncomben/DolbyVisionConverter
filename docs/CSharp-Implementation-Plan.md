# Dolby Vision Converter — C# Implementation Plan

**Status:** Target implementation sequence; not evidence that any phase is implemented.

## Goal and behavioral reference

Build a Windows Forms application around a reusable, domain-neutral pipeline engine. The existing `script/convert-dv.ps1` remains unchanged and is the behavioral reference for exact commands, arguments, ordering, intermediate outputs and cleanup during the initial MEL implementation. Assess FEL parity only when FEL is implemented. Record intentional C# deviations and do not call them parity.

The first usable release is MEL-only. FEL is deliberately deferred until after the WinForms UI and application update mechanism are operational. Profile 8 sources are skipped without conversion work; only targeted recovery of DVC's own interrupted conversion can validate a Profile 8 output.

## 1. Separate pipeline steps from implementations

A **step** is an orchestration concept with a stable ID, declared inputs/outputs, dependencies, typed conditions, recovery contract and progress lifecycle. An **implementation** supplies the operation. The engine contains no Dolby Vision-specific tool commands or MEL/FEL/Profile 8 rules.

Use statically compiled modules and a registry of implemented implementation IDs. The registry must distinguish an intentionally unimplemented processing path from an unknown/missing module. Before FEL is delivered, a Profile 7 FEL classification returns the product outcome `Skipped – Unsupported` / `Not implemented yet`; it must not be reported as a dependency or module failure and must not block MEL.

## 2. Keep pipeline composition configurable

Use a small, typed, versioned pipeline definition for ordered steps, stable IDs, dependencies, conditions, implementation selection, settings and inputs/outputs. Do not create a general-purpose workflow language or execute arbitrary expressions from configuration.

For the initial MEL release, the pipeline contains source analysis, common extraction, MEL demux/RPU preparation, MEL encoding, VUI tagging, RPU injection, elementary-stream checks, MKV mux, Conversion Validation, output publication/commit and success-gated cleanup. FEL-specific processing is not registered as an available implementation until its later phase.

Source analysis is lightweight and follows the observed PowerShell sample-RPU detection behavior. It must fail closed on command errors or unrecognised output. Profile 8 ends after analysis with `Already P8`; no conversion extraction, encoding, injection, remux, validation or film working directory is created.

## 3. Define recovery and persistence before conversion modules

Each step declares inputs, settings, implementation/tool versions, command identity, outputs, normal checks, Recovery Validation, reuse rules, downstream invalidation and cancellation/failure behavior.

Checkpoints record schema/pipeline versions, source identity, settings, step/implementation identity and version, state, timestamps, command identity, input/output paths and identities, validation results and failure/interruption details. Persist changes using a corruption-safe strategy. Never infer completion from file existence or non-zero length alone.

Source identity is exactly full absolute path, length and last-write timestamp UTC. Recheck before source analysis, every major stage reading the source, Conversion Validation and publication/final acceptance. If any attribute changes, stop, invalidate affected work and require a fresh conversion from the beginning; do not reuse intermediates. The accepted policy does not hash full media files and does not claim cryptographic content identity.

### Output publication transaction

- Keep ordinary intermediates in the configured working directory.
- Write the unique publishable temporary MKV alongside the source, on the same volume as the final destination.
- Persist the temporary and final paths plus conversion-attempt identity in the checkpoint before publication.
- Run Conversion Validation against the temporary MKV.
- Publish with same-directory/same-volume atomic no-overwrite rename. Never overwrite an existing destination. If another process creates the final path, retain the validated temporary file and report `Output Collision`.
- Mark Completed only after publication and durable Completed/checkpoint/history commit. Cleanup follows commit.
- The exact Windows API, filesystem assumptions, flush/durability semantics and crash guarantees require technical research. If atomic no-replace behavior cannot be established, fail safely rather than copy/delete across volumes.

### Crash recovery around publication

Recovery associates files with the attempt using checkpoint facts and recorded paths, not Profile 8 recognition alone.

- Temporary only: verify ownership and Recovery Validate; if valid, publish without re-encoding.
- Final only: verify association and Recovery Validate; if valid, complete commit without re-encoding.
- Both: validate final first. If it passes, commit and retain temporary until commit is safely recorded, then clean up. If final fails, preserve both and request investigation.
- Uncertain ownership, unexpected differences or unexplained failure: preserve evidence and require user intervention.

## 4. Validation contracts

Do not implement a generic Full Validation mode or arbitrary-existing-MKV validator. The product has these operations:

- **Normal Conversion:** execute new work with inexpensive preconditions, child-process exit checks and basic step artifact checks.
- **Conversion Validation:** after muxing and before publication, compare source/output and validate Profile 8/RPU, frame count/video properties and all non-video stream preservation. No second full video decode. Record Pass/Warning/Fail; Fail prevents publication and is not automatically retried when it represents genuine integrity failure.
- **Recovery Validation:** targeted validation of artifacts from DVC's own interrupted/uncertain conversion, based on persisted checkpoint/intermediate state. Not a user-invoked validation service for arbitrary Profile 8 files.

Exact tool commands, RPU coverage, frame-count conventions, metadata tolerances and legitimate remux differences remain research/testing tasks.

## 5. Build shared engine/process/recovery infrastructure with dummy steps

Before real conversion modules, implement the smallest engine that validates the typed pipeline, resolves conditions/dependencies, executes sequential steps, reports progress and persists queue/checkpoint state.

Use dummy modules and synthetic processes to test stdout/stderr draining, exit codes, process coordination, cancellation, pause boundaries, checkpoint commit/recovery, invalidation, crashes after process completion but before checkpoint commit, publication races and the temporary/final/both recovery states. Test atomic/no-replace and durability assumptions on supported filesystems before relying on them.

### Process runner requirements

- Start hidden child processes; continuously drain stdout/stderr asynchronously.
- Record executable, arguments, working directory, process identity, start/end, exit code and relevant output.
- Await process exit and inspect every required exit code before step completion.
- Coordinate child processes, close pipes, stop peers on failure/cancellation, use bounded graceful termination then force if needed, reap children and drain output.
- Distinguish user cancellation, process failure, app shutdown, pause request and environmental interruption.
- FEL VSPipe/FFmpeg dual-process handling is implemented only in the FEL phase, with each process independently observed.

## 6. Implement the initial MEL release in order

1. **Engine contracts/common abstractions:** domain-neutral step, pipeline, state, event, persistence and service contracts only.
2. **Engine/infrastructure:** process runner, logging/queue Activity, checkpoints, recovery, sequential queue orchestration, settings/configuration and persistence.
3. **Dummy-step verification:** synthetic process, cancellation, crash, invalidation, publication transaction and recovery tests.
4. **Source analysis and MEL conversion path:** inspect video-track inventory first; mark any multi-video-track source `Unavailable` with `MultipleVideoTracksUnsupported`, record the generic event and continue without conversion work. For supported single-video-track MEL inputs, implement source analysis and the audited MEL command sequence against the unchanged PowerShell baseline. Do not implement FEL yet.
5. **MEL Conversion Validation/finalization:** source/output checks, temporary MKV beside source, atomic no-overwrite publication, durable commit and success-gated cleanup.
6. **WinForms UI/tray:** deliver a usable MEL application. FEL is clearly shown as `Not implemented` / `Skipped – Unsupported`.
7. **Offline-first update and diagnostics UI/service:** App Information with explicit Check for Updates, separate Download Installer action, publisher-signature verification, local reviewed Export Diagnostic Report, update restrictions and Queue/Outstanding Work Export/Import. No startup check, background polling, telemetry or automatic diagnostic transmission.
8. **FEL processing:** only after the MEL application, UI and update mechanism are operational; implement replaceable FelBaker/VapourSynth path and independent VSPipe/FFmpeg child coordination.
9. **FEL validation/recovery:** research and test against representative FEL sources; do not make FEL parity a gate for MEL release.

## 7. Queue and operational behavior required by implementation

- Queue creation and file addition remain available regardless of conversion readiness. P8-only queues are valid.
- Until FEL implementation, report FEL as `Not implemented`, separately from dependency status. MEL remains usable when MEL requirements pass.
- If a dependency becomes unavailable during a queue, safely finish/interrupt active work, continue analysing subsequent items, process items whose implemented path remains available and mark items requiring the unavailable path `Skipped – Requirements`. P8 still skips normally. Never silently change encoder.
- Persist queue-level Activity under `%LOCALAPPDATA%\DolbyVisionConverter`; P8 and requirements skip events appear there and in Queue Report but do not create per-film conversion logs/history/performance records.
- Inspect video-track inventory before Dolby Vision sample extraction. Multiple-video-track sources are always `Unavailable` with `MultipleVideoTracksUnsupported`; do not select a track or attempt conversion, create no per-film work directory, record a generic structured unsupported-input event and continue the queue. Include track inventory, available technical properties and tool/version in the event.
- Verify that multiple-video-track handling creates no per-film directory and starts no conversion process, records the expected event and Queue Report outcome, and allows the next queue item to proceed.
- Store unsupported-input events locally with stable reason code, timestamp, DVC version/build, detection outcome, evidence, technical properties and relevant tool versions. Include applicable events in queue Activity/Queue Reports; do not transmit them automatically.
- Export Diagnostic Report is user-invoked and local. Present report contents/categories for review and confirmation; exclude source filenames/paths, titles and Windows usernames by default, and never include media, credentials, tokens or secrets. DVC never sends email, opens an email client or uploads reports.
- Verify diagnostic-report review and privacy filtering, offline startup without update-service access, explicit-only release lookup, separate download consent, and update-service failure isolation. Verify publisher-signature rejection/acceptance behavior without assuming an unverified signing implementation.
- Pause finishes the current step and child processes, saves checkpoint and pauses before the next step. Display `Pausing after current step`; Terminate is the explicit active-step stop.
- Before retries, inspect checkpoint/output, reuse only complete valid artifacts, quarantine incomplete/corrupt intermediates and restart only the affected stage. Two additional attempts for safely retryable transient failures. Never automatically retry genuine Conversion Validation integrity failure. If Recovery Validation identifies a corrupt/incomplete intermediate, quarantine and restart that stage; if cause is uncertain, preserve evidence and ask the user.
- Same-session second launch foregrounds existing DVC. Another Windows user/session exits with a generic message; no cross-session signalling or data exposure.
- DVC remains usable offline and performs no telemetry, startup update check, background polling or automatic update metadata retrieval. Check for Updates and Download Installer are separate user actions. Update-service failure cannot block local functionality.
- Verify the expected publisher signature before installer execution. A checksum alone is insufficient; manifest trust, signing identity, key management and hosting remain unresolved research.

## 8. Preserve behavior while recording intentional deviations

Compare MEL command construction, arguments, ordering and conversion content with the script. Explicitly document intentional C# differences:

- Profile 8 source short-circuit rather than PowerShell's observed processing path.
- Stronger Conversion Validation and non-video stream preservation requirements.
- Unique temporary output and same-volume atomic no-overwrite publication rather than direct final-path writes.
- Recovery based on checkpoint-attempt association and Recovery Validation; no output overwrite.
- Independent child-process exit handling where applicable.
- Pause/terminate, queue Activity and update/export behavior.

Do not change the PowerShell script to resemble the C# design. Do not claim FEL parity or FEL support before its phase.

## 9. Remaining technical research before dependent implementation

- Exact Windows API and filesystem requirements for same-volume atomic no-replace rename; flush/durability and crash behavior for output, checkpoint, queue and history commits.
- Recovery behavior on supported filesystems, including process crash/power loss at each publication/commit boundary.
- Exact Conversion/Recovery Validation commands, RPU coverage, frame-count conventions, metadata tolerances and track-preservation comparisons.
- Source file read consistency/race limits under the accepted path/size/last-write identity policy; do not add hashing without approval.
- Stage-specific transient/permanent/environmental error classification and safe retry-delay policy.
- Tool versions, version detection, executable discovery and installer/update authenticity/integrity.
- Video-track inventory behavior and properties on representative MKVs, including multiple Dolby Vision-bearing tracks. Initial-release unsupported behavior is fixed and must not be changed by this research.
- Expected installer publisher signature, manifest trust, signing identity, key management and hosting; do not invent cryptographic implementation details.
- Per-volume storage measurement/estimation and temporary output space requirements.
- Pipeline/checkpoint/data schema versioning and compatibility/migration window.

These are technical research tasks, not permission to invent product policy.

## 13. Agreed workflow implementation requirements

Implement and test these behaviors as part of queue/persistence, recovery, reporting and update work:

1. Store pending Queue History in persistent Local AppData outside disposable film work directories; test that film cleanup and working-root migration cannot delete the only unarchived copy.
2. Make Outstanding Work Export a verified, non-destructive operation. Require explicit confirmation before retiring local unfinished queue/recovery data; keep update blocked until that retirement is complete. Preserve completed history.
3. Keep Failed/Unavailable historical outcomes immutable. Implement explicit path correction/retry as a new traceable attempt; recheck source identity and requirements, and reuse only trusted recovery artifacts. Outstanding Work Export includes Pending/unprocessed, Failed, Interrupted and Unavailable; excludes Cancelled and completed items.
4. Model Pause, Terminate/Interrupted, Cancel and abnormal shutdown distinctly. Cancel applies to the active film only; durably commit its cancellation report/diagnostics, clean disposable intermediates, then continue the queue. Cancelled items are not resumable or exported. Test that Terminate preserves recovery, Cancel does not, and pause occurs only between completed steps.
5. Persist Profile 8 source-analysis diagnostics in queue-level Activity, including command outcome and malformed/unrecognised output, without creating a per-film conversion log or work directory.
6. Treat any multiple-video-track source as `Unavailable` with `MultipleVideoTracksUnsupported`; record generic unsupported-input events, do not create per-film work data or run conversion processes, and continue the queue.
7. Provide local user-reviewed Export Diagnostic Report and offline-first, explicit update checking/download with installer publisher-signature verification. Never transmit reports automatically.

