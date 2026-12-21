# DVC C# Pipeline Technical Design

**Status:** Proposed technical design aligned to the current Functional Requirements and subsequent approved decisions. Low-level Windows/filesystem and update-trust details marked open require research and testing before implementation.

## 1. Scope and governing decisions

- First usable release: Profile 7 MEL conversion to Profile 8.
- FEL is unavailable until after the WinForms application and update mechanism are operational. Represent it as a known but unimplemented path, producing `Skipped – Unsupported`, not missing-module/dependency failure.
- Profile 8 source input is `Already P8`: no conversion work directory, per-film conversion log, conversion/performance record, extraction, encode, RPU injection, remux, validation or modification. Queue-level Activity/Queue Report records the skip. P8-only queues are valid.
- No general Full Validation or arbitrary-existing-MKV validation service. `Recovery Validation` is restricted to DVC's own interrupted/uncertain conversion artifacts and must be associated through checkpoint facts.
- DVC is video-only and preserves every non-video stream and relevant container information present in source.
- `convert-dv.ps1` remains unchanged and is the exact command/ordering reference for MEL parity. FEL parity is deferred.

## 2. Components and responsibilities

### Application/UI

Owns presentation, user commands, settings and notifications only. It subscribes to engine events and can hide/minimise without stopping the engine. Same-session second launch foregrounds the existing window. Another Windows user/session exits with a generic already-running message; no cross-session signalling. IPC/lock ACLs must prevent access to another user's queue, settings, logs or media paths.

### Queue coordinator

Processes films sequentially. Owns queue ordering, item statuses, queue-level Activity, pause-at-boundary, terminate, retry policy and batch finalisation. Queue creation/addition does not depend on conversion readiness. Each film has independent checkpoint/recovery state.

### Pipeline engine

Executes a typed, versioned graph of stable step IDs and implementation IDs. It is domain-neutral and does not contain Dolby Vision tool commands/profile rules. Sequential execution is default. Modules are statically compiled and registered; registry distinguishes `NotImplemented` from `UnknownImplementation`.

### Modules and services

Modules implement source analysis, extraction, MEL conversion, later FEL conversion, muxing, Conversion Validation and Recovery Validation. Shared services provide process execution, structured logging, checkpoint persistence, file/work directory handling, output publication, configuration/readiness, progress, cancellation and sleep prevention.

## 3. Step and implementation contracts

A step definition declares:
- Stable step ID and display name.
- Implementation ID and implementation version.
- Typed conditions and dependencies.
- Inputs/outputs and path ownership.
- Prerequisites and readiness requirements.
- Execute behavior, normal artifact checks, recovery validation/reuse policy.
- Structured progress/events, failure classification and cancellation behavior.

Pipeline configuration is versioned, constrained and typed. Do not execute arbitrary expressions or implement a general workflow language. Validate all referenced step IDs/dependencies before execution. A FEL implementation mapping is intentionally absent before the FEL phase; a FEL source classification returns the product-level unsupported outcome before trying to resolve a runtime dependency/module.

## 4. Source analysis and path selection

Source analysis first inspects the source video-track inventory. If more
than one video track exists, do not select by order, flags, names or
metadata and do not attempt conversion. Mark the item `Unavailable` with
stable reason code `MultipleVideoTracksUnsupported`, explain the
condition to the user, record a generic unsupported-input event and
continue the queue. Do not create a per-film conversion working
directory or start conversion processes. This applies even if one track
appears to be primary or Dolby Vision-bearing. Record the inventory and
available codec, resolution, frame rate, bit depth/pixel format and Dolby
Vision information, plus inventory-tool/version and detection details.

For a single-video-track source, use the initial PowerShell sample
behavior:

1. `dovi_tool extract-rpu -i <source.mkv> -o <scratch>\RPU_sample.bin -l 1439` (inclusive limit, up to 1,440 frames).
2. `dovi_tool info -i <scratch>\RPU_sample.bin -s`.
3. Match existing expected profile text for P7 FEL, P7 MEL or P8.
4. Fail closed on non-zero exit, missing/malformed/unrecognised output.

Source analysis is classification only. Full RPU and HEVC extraction
begin only after positive MEL/FEL classification. P8 ends after analysis.
The exact supported dovi_tool and inventory-tool version-report
mechanisms must be verified.

## 5. Validation contracts

### Normal Conversion

Runs a new conversion. Performs inexpensive preconditions, checks all child-process exit codes, and validates required step artifacts. File existence/non-zero length is insufficient by itself.

### Conversion Validation

Runs after muxing against the publishable temporary MKV and before publication. It compares source/output and verifies:
- Output recognized as Profile 8; output RPU extractable and parseable.
- Source/output frame count equality unless a technically evidenced and explicitly approved exception is later adopted.
- Resolution, frame rate, aspect ratio, bit depth, chroma subsampling and colour characteristics.
- Preservation of every source audio/subtitle stream, chapters, attachments and relevant container metadata. Missing tracks/chapters/attachments, changed codec, audio channel layout or subtitle format are Fail; track order/names/language/default/forced flag changes are Warning unless evidence shows essential playback impact.
- No second full video decode. Bitrate/file size are reporting metrics, not pass/fail criteria.

Results: Pass, Warning or Fail. Fail prevents publication and is not automatically retried when it represents a genuine integrity failure. Exact commands, RPU coverage, frame conventions and tolerances remain open research.

### Recovery Validation

Targeted only at DVC-owned artifacts for an interrupted/uncertain conversion. Inputs are the persisted conversion-attempt identity, checkpoint, source identity, recorded paths, prior trusted stage results, relevant settings/tool/module versions and surviving artifacts. It does not invoke a generic source validator or validate arbitrary P8 media.

Reuse source RPU extracted during conversion where available; extract/parse RPU from the output candidate as needed. Do not perform a second full video decode. Research exact tool commands and what can be established if the source is unavailable. If source identity no longer matches, prior work cannot be reused and fresh conversion is required.

## 6. Source identity and race limitations

Source identity is exactly full absolute path, file size and last-write UTC. Recheck before source analysis, before each major stage reading the source, before Conversion Validation and before publication/final acceptance. Any mismatch stops work and requires fresh conversion from the beginning.

No full-file hash is required. This accepts the limitation that content could change while preserving those metadata values or between a check and a read. Do not claim content-level identity. Research practical Windows file-sharing/read consistency and document the achieved guarantee without changing the agreed fingerprint policy.

## 7. Output staging and publication transaction

### Paths

- Ordinary intermediates: configured per-film working directory under the selected working root.
- Publishable temporary MKV: unique temporary filename in the source directory, same volume and directory as final `<basename>_P8.mkv`.
- Final output: `<source basename>_P8.mkv` beside source.

### Normal transaction

1. Check destination collision before conversion according to Functional Requirements.
2. Before publication, persist attempt identity, unique temporary path, intended final path, source identity, relevant settings/tool versions and validation state in the checkpoint.
3. Mux to the temporary MKV in the source directory. Never write directly to the final path.
4. Run Conversion Validation against the temporary MKV.
5. If Fail, do not publish. Preserve artifacts according to failure policy.
6. If Pass/accepted Warning, publish with a same-directory/same-volume atomic rename that fails if destination exists.
7. Persist Completed status, checkpoint and Conversion History as a distinct commit. Only after this commit is the film Completed.
8. Cleanup intermediates after commit. Cleanup failure leaves Completed with warning and retained leftovers.

### Windows/filesystem guarantees — open technical requirement

Research and test the exact Windows API and semantics for same-volume atomic rename/no-replace, supported filesystems (local NTFS versus network/removable/other volumes), file-handle sharing, flushing file contents and directory metadata, and durability after power loss. Checkpoint, queue and history persistence also need explicit atomic replace/backup and flush semantics. Do not state a universal atomic/durable guarantee until verified. If required semantics cannot be guaranteed on the destination filesystem, fail safely; do not silently copy then delete across volumes.

## 8. Crash recovery around publish/commit

The checkpoint records the conversion-attempt identity and exact temporary/final paths before publication. Candidate association requires checkpoint/path/attempt evidence; a Profile 8 profile match alone is insufficient.

| Files found after restart | Recovery action |
|---|---|
| Temporary only | Verify it belongs to the recorded attempt; run Recovery Validation. If valid, attempt no-overwrite publication without re-encoding. If invalid and positively incomplete/corrupt, quarantine and restart affected stage. If uncertain, preserve and ask user. |
| Final only | Verify association with attempt and run Recovery Validation. If valid, complete commit without re-encoding. If association/validation is uncertain, preserve and ask user. |
| Both | Validate final first. If it passes, complete commit and retain temporary until commit is safely recorded; then cleanup may remove it. If final fails, preserve both and require investigation. |
| Neither | Resume from last trusted checkpoint, validating prior artifacts; rerun only missing/invalid affected stage. |

Never overwrite or silently delete. If final and temporary differ unexpectedly or ownership is uncertain, require user intervention. Crash tests must cover process exit before checkpoint, rename before Completed commit, commit before history/archive persistence, and cleanup after commit.

## 9. Queue Activity, dependencies and retry behavior

Queue-level Activity is stored with queue data under `%LOCALAPPDATA%\DolbyVisionConverter` and appears in Queue Report. P8, unsupported-input and requirements-skip events do not create per-film conversion logs, Conversion History or Performance History.

Unsupported-input recording is generic. An event includes a stable reason
code, timestamp, DVC version/build, detection outcome, relevant technical
properties/evidence and tool/version information. Persist events locally
and include them in applicable queue Activity and Queue Reports. Do not
automatically transmit them. For multiple-video-track input, include the
available track inventory and technical properties.

The `UnsupportedInputEvent` record contains `ReasonCode`, `OccurredAtUtc`,
`DvcVersion`, `BuildId`, `DetectionOutcome`, `TechnicalProperties`,
`DiagnosticEvidence` and `Tools` (tool name/version and relevant
detection details). It is a reusable event shape; multiple-video-track
handling supplies `MultipleVideoTracksUnsupported` and the inventory data
without a separate logging pipeline.

`Export Diagnostic Report` is user-invoked and local. It may include DVC
version/build, Windows/runtime information, relevant dependency
names/versions, diagnostic timestamps/reason codes/messages/process
outcomes and relevant source stream/video-track inventory. Show report
contents/categories for review and confirmation before writing. Exclude
source filenames/full paths, film titles and Windows usernames by
default, including values embedded in messages, command details or tool
output; also exclude unrelated media-library information. Never include
source media, credentials, access tokens or secrets. DVC does not send
email, launch an email client, upload or automatically transmit reports.
The exporter must remove/redact identifying filenames, paths, titles and
usernames from included message, command and process-output fields before
the review/confirmation step.

The application layer exposes separate user commands for release lookup
and installer download. Only **Check for Updates** invokes the lookup;
only **Download Installer** starts the download. The update service may
retrieve project/release information, release notes, a version/download
manifest and installer package after those actions. It has no startup or
polling path. Verify the installer's expected publisher signature before
installation; checksum and manifest trust details remain subject to the
open research listed below.

If a dependency becomes unavailable during a queue, safely finish or interrupt active work according to classification, continue analysing later items, process those whose implemented paths remain available, and mark items requiring the unavailable path `Skipped – Requirements`. P8 remains processable without conversion dependencies. Do not silently switch encoder. Recheck before user-initiated retry/resume.

Pause completes the active step and all its child processes, checkpoints, then pauses before next step. UI says `Pausing after current step`; long steps may take considerable time. Terminate is the active-step stop mechanism: request graceful stop, bounded wait, force terminate if needed, reap all children, persist recovery state.

Before retry, inspect checkpoint/output; reuse only complete valid outputs, quarantine incomplete/corrupt intermediates, restore last trusted checkpoint and restart only affected stage. Two additional attempts for safely restartable transient failures. Genuine Conversion Validation integrity failure is not automatically retried. Recovery Validation may automatically quarantine/restart only when it positively identifies an incomplete/corrupt intermediate; uncertain cause requires user intervention.

## 10. Process runner and persistence

Process runner launches hidden children, drains stdout/stderr asynchronously, records executable/arguments/working directory/process identity/times/exit codes/output, awaits all exits and reaps every child. For future FEL, VSPipe and FFmpeg are independent children; coordinate peer shutdown and inspect both exit codes.

Checkpoint and queue records include schema/pipeline versions, source identity, settings, module/tool versions, step state, command identity, input/output identities, validation and failure/interruption details. Writes use temporary/flush/replace/backup patterns only after their Windows durability semantics are verified. Never infer completion from existence or size alone.

## 11. Build and verification order

1. Domain-neutral engine contracts/common abstractions.
2. Engine/infrastructure: process runner, logging/Activity, checkpoints/recovery, queue orchestration/persistence.
3. Dummy steps and synthetic-process tests, including transaction/crash races.
4. MEL conversion against unchanged PowerShell baseline.
5. MEL Conversion Validation, same-volume publication, commit and cleanup.
6. WinForms UI/tray; FEL shown Not implemented.
7. Update mechanism/service and Outstanding Work Export/import.
8. FEL implementation and FEL-specific validation/recovery.

The MEL release is independently useful. FEL parity is not a gate for it.

## 12. Open technical decisions

- Exact Win32/.NET APIs and filesystem compatibility for atomic no-replace rename and durable commit.
- Queue/checkpoint/history atomic write, backup, flush and recovery semantics.
- Whether and how source reads can be protected against concurrent writes without violating the no-hash identity policy.
- Exact Recovery Validation evidence required when source is missing/unavailable.
- Exact validation tool commands, frame-count conventions, tolerances and retry classifications.
- How to treat unsupported filesystem destinations where atomic publication is unavailable.
- Verify video-track inventory tooling and recorded properties on representative MKVs, including multiple Dolby Vision-bearing tracks. The initial-release behavior is fixed: any source with more than one video track is `Unavailable` with `MultipleVideoTracksUnsupported`; do not select or convert a track.
- Verify expected installer publisher-signature handling and establish manifest trust, signing identity, key management and hosting requirements. A checksum alone does not establish authenticity.

## 12A. Offline-first update and About information

DVC has no telemetry, usage analytics, automatic diagnostic upload,
startup update check, background polling, account or registration
requirement. It remains usable offline. Only an explicit user action in
App Information starts **Check for Updates**. Release information and
installer download are separate actions; download begins only after the
user explicitly selects **Download Installer**. Website/update-service
failure cannot prevent local startup or use of queue, conversion,
reporting or history features.

Before installation, verify the installer's expected publisher
signature. A checksum alone is insufficient evidence of authenticity.
Manifest authenticity/trust, signing identity, key management and
hosting details are open research/design matters; do not claim guarantees
until verified. App Information explains DVC's independent operation and
manual diagnostic-report sharing and displays
`[AUTHOR_SUPPORT_EMAIL — to be supplied]` and
`[PROJECT_WEBSITE_URL — to be supplied]` until supplied by the author.

## 13. Agreed lifecycle and persistence refinements

### Pending history store

`Queue History Pending` is part of persistent application data under `%LOCALAPPDATA%\DolbyVisionConverter`, not a child of a per-film working directory. Store it separately from disposable film intermediates. Archive writes are retried and the pending record is retained until the archive copy is verified. Film cleanup and working-root migration must not delete the only pending copy.

### Outstanding Work Export transaction

Export creation and verification do not mutate the source queue or recovery data. Verification checks readability/completeness and required queue/item metadata. The export includes Pending/unprocessed, Failed, Interrupted and Unavailable items; it excludes Cancelled and completed items. After verification, obtain explicit user confirmation to retire the local unfinished batch. Only then may local unfinished queue/checkpoint/intermediate state be retired and the update gate opened. Completed records/history remain preserved. Declining confirmation or any export/persistence uncertainty blocks update and leaves recovery data intact.

### Retry record model

Retry is available for Failed and Unavailable items. The user may correct the source path before retry. A Failed or Unavailable result is immutable history. Path correction and retry are explicit user actions that create a new attempt/queue item linked to the originating batch/item. Revalidate path, size, last-write UTC, dependencies and requirements. Reuse only artifacts associated with a trusted attempt and validated by recovery rules; otherwise restart from the beginning. Do not silently reset the old item.

### Item and queue lifecycle

- Pause: queue-level paused state; current step and children finish, checkpoint is persisted, then processing stops before the next step.
- Terminate: active item becomes `Interrupted`; all child processes are reaped and recovery/checkpoint/diagnostics are preserved.
- Cancel: applies to the active film only. Mark it `Cancelled`; durably commit the cancellation report, diagnostics and historical status/reason; then clean disposable intermediates and continue with the next queue item. It is not resumable and is excluded from Outstanding Work Export.
- Abnormal shutdown: detect on next launch, preserve state and offer review/resume; never auto-resume.
- `Interrupted – Insufficient Storage` remains the specific storage interruption outcome.

### Profile 8 analysis activity

Profile 8 source classification records dovi_tool command identity, timing, exit status and relevant stdout/stderr in persistent queue-level Activity, including malformed/unrecognised output and fail-closed decisions. It creates no per-film conversion log or film working directory and remains a no-conversion skip.

