# Repository instructions for Codex

## Purpose and authority of project documents

Build DVC, a Windows desktop application that converts supported Dolby Vision Profile 7 MKV sources to Profile 8. The first usable release supports Profile 7 MEL. Profile 7 FEL is deliberately deferred until the WinForms UI and application update mechanism are operational. Profile 8 sources are recognised and skipped, except for targeted recovery of DVC's own interrupted conversion.

Read this file and the relevant project documents before making changes. The README describes scope/status; the Functional Requirements define agreed product behavior; Architecture and the C# technical design define system structure; Conversion-Pipeline.md records observed PowerShell behavior and target C# direction; the current `convert-dv.ps1` is the command/behavior reference. This file sets Codex's working rules and does not silently override those documents. If they conflict or a decision is missing, report it and ask rather than inventing policy.

## Working rules

1. Preserve agreed requirements and proven behavior. The unchanged `convert-dv.ps1` is the exact command/argument/order/output/cleanup reference for initial MEL parity. Assess FEL parity only when FEL is implemented.
2. Inspect the actual script and repository files before documenting or porting. Do not infer command details from old notes.
3. Keep changes small, reviewable and traceable. Explain affected modules, tests and recovery implications.
4. Protect expensive work and user data. Never overwrite outputs, discard recovery state or restart expensive encoding without a requirement-based reason and clear explanation.
5. Never claim a build, test, conversion, audit or validation succeeded unless actually run and observed. Distinguish facts, assumptions and proposed design.
6. Do not implement during review/audit/requirements-analysis tasks. Report findings and wait for authorisation.
7. Keep machine-specific paths, credentials and secrets out of source control. Tool paths and hardware-dependent settings must be configurable/detected.
8. HDR10+ support is not established by the current pipeline; do not imply support.

## Architecture and release scope

- C#/.NET 10 Windows Forms application; domain-neutral pipeline engine; statically compiled modules initially; sequential queue by default.
- UI lifetime is independent of engine lifetime. Hiding/minimising to tray must not interrupt conversion.
- MEL is the first supported conversion path. FEL remains `Not implemented` / `Skipped – Unsupported` until its later phase and must not appear as a missing dependency or block MEL.
- Profile 8 sources are `Already P8` and skipped without conversion, validation or per-film conversion/performance records. Queue Activity and Queue Report still record the skip. Only Recovery Validation for DVC's own interrupted conversion may inspect a P8 artifact.
- DVC is video-only and preserves all non-video streams and relevant container information present in the source. It does not select/filter/transform tracks.
- The initial release supports exactly one video track. More than one video track is unsupported regardless of apparent primary/Dolby Vision track: do not select or convert; mark `Unavailable` with `MultipleVideoTracksUnsupported`, record the generic structured unsupported-input event and continue. Do not create a per-film conversion work directory or start conversion processes for that item.
- Unsupported-input events are local and generic, with stable reason code, timestamp, DVC version/build, detection outcome, technical properties/evidence and relevant tool/version details. Include them in queue Activity and Queue Reports; do not transmit them automatically.

## Validation terminology

Use only:
- **Normal Conversion:** execute new work with inexpensive preconditions and process/step checks.
- **Conversion Validation:** validate the completed conversion against source/output before publication.
- **Recovery Validation:** targeted reuse/acceptance checks for artifacts associated by checkpoint with DVC's own interrupted conversion.

There is no general-purpose Full Validation mode or arbitrary-existing-MKV validator. Do not introduce one in code, UI, examples or docs without an explicit requirements change.

## Output publication and recovery rules

- Ordinary intermediates live under the configured working root.
- The unique publishable temporary MKV is written alongside the source on the same volume as the final output.
- Persist temporary path, final path and conversion-attempt identity before publication.
- Run Conversion Validation against the temporary MKV, then publish with same-directory/same-volume atomic no-overwrite rename. Never replace an existing final file. If required semantics cannot be guaranteed, fail safely; do not silently copy/delete across volumes.
- Completed is committed only after publication and durable Completed/checkpoint/history persistence. Cleanup follows commit.
- On recovery: temporary only -> verify attempt and Recovery Validate, then publish without re-encoding if valid; final only -> verify association and Recovery Validate, then commit if valid; both -> validate final first, commit if valid and retain temporary until commit is recorded; if final fails, preserve both. Uncertain ownership or unexplained differences require user intervention. Never infer ownership from Profile 8 profile alone.
- Source identity is full path, size and last-write UTC. Recheck before source analysis, major source-reading stages, Conversion Validation and publication/final acceptance. Any mismatch requires a fresh conversion and prohibits reuse. Do not add full-file hashing without an approved requirements change; matching metadata is not cryptographic identity.

## Queue and process behavior

- Queue creation/addition remains available regardless of readiness; P8-only queues are valid.
- Queue-level Activity is persisted under `%LOCALAPPDATA%\DolbyVisionConverter`; P8/requirements skip decisions appear there and in Queue Report, but do not create per-film conversion logs or Conversion/Performance History.
- **Export Diagnostic Report** is a user-invoked local export. Show its contents/categories for review and confirmation. Exclude identifying source filenames/paths, film titles and Windows usernames by default, including values embedded in diagnostic text/tool output; never include media or secrets. Never send email, open an email client, upload or automatically transmit diagnostic reports.
- If a dependency becomes unavailable mid-queue, safely finish/interrupt active work, continue analysing later items, process items whose implemented path is available and mark affected items `Skipped – Requirements`. P8 remains skippable without conversion tools. Do not silently switch encoders.
- Pause finishes the current step and child processes, saves checkpoint and pauses before the next step. UI says `Pausing after current step`. Terminate is the explicit active-step stop.
- Before retry, inspect checkpoint and artifacts; reuse only complete valid outputs, quarantine incomplete/corrupt intermediates and restart only the affected stage. Allow two additional attempts for safely retryable transient failures. Genuine Conversion Validation integrity failures are not automatically retried. Recovery Validation may auto-restart only when it positively identifies an incomplete/corrupt intermediate; otherwise preserve evidence and ask the user.
- Same-session second launch foregrounds the existing instance. A launch from another Windows user/session exits with a generic message and performs no cross-session signalling or data exposure. A global mutex alone does not define the required ACL/privacy boundary.
- Keep DVC offline-first: no telemetry, usage analytics, account requirement, startup update check, background update polling or automatic diagnostic upload. Only explicit **Check for Updates** initiates release lookup; **Download Installer** is a separate explicit action. Update-service failure cannot block local functionality. Verify the expected publisher signature before installation; a checksum alone is insufficient. Manifest trust/signing details remain research.

## Shared infrastructure

- Drain child stdout/stderr asynchronously; record executable, arguments, working directory, times, exit codes and relevant output; await/reap every process before step completion.
- Checkpoints and queue state must be versioned and corruption-safe. Never treat file existence/size alone as proof of completion.
- Keep cleanup a separate auditable stage after successful commit. Preserve useful intermediates on failure/interruption.
- The exact Windows API/filesystem semantics and durability guarantees for atomic rename and checkpoint/queue/history persistence require technical research and tests; do not overstate guarantees.

## Development sequence

Follow the staged order in the Functional Requirements and C# Implementation Plan:
1. Engine contracts/common abstractions.
2. Engine/infrastructure: process runner, logging, checkpoint/recovery, queue/persistence.
3. Dummy-step and synthetic-process testing.
4. MEL conversion against unchanged PowerShell baseline.
5. MEL Conversion Validation, same-volume publication, commit and cleanup.
6. WinForms UI/tray.
7. Update mechanism and Outstanding Work Export/import.
8. FEL implementation and validation only after the MEL application/UI/update mechanism are operational.

## Workflow and open technical questions

Read the docs and inspect the repository before editing. Reconcile the pipeline doc against the current script. Report conflicts and open questions; do not silently settle product policy. Research exact validation commands/frame-count/tolerances, Windows atomic publication and persistence semantics, source read race limits under accepted metadata identity, video-track inventory properties (including multiple Dolby Vision-bearing tracks), tool versions, retry classification, per-volume storage, installer/update integrity and schema compatibility. Test only the authorized scope and report what actually ran and what remains untested.

## Agreed workflow rules (authoritative details in Functional Requirements)

- Store Queue History Pending in persistent Local AppData, outside disposable per-film working directories. Film cleanup must never delete the only unarchived batch history copy.
- Outstanding Work Export is non-destructive until successfully verified and the user explicitly confirms retirement of local unfinished queue/recovery data. Block update while unfinished recovery state remains; preserve completed history.
- Failed and Unavailable records remain historical. Explicit correction/retry creates a new traceable attempt, rechecks source identity/requirements, and reuses only trusted recovery data. Outstanding Work Export includes Pending, Failed, Interrupted and Unavailable; excludes Cancelled and completed items.
- Distinguish Pause, Terminate/Interrupted, Cancel and abnormal shutdown. Terminate preserves resumable recovery; Cancel applies only to the active film, commits its report/diagnostics, cleans disposable intermediates and continues the queue; Cancelled is not resumable or exported. Pause occurs between completed steps.
- Record Profile 8 dovi_tool source-analysis outcomes and unrecognised output in persistent queue-level Activity, not per-film conversion logs or working directories.
- Do not alter the open technical research questions listed in the Functional Requirements without evidence and explicit agreement.

