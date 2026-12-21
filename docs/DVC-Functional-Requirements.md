# Dolby Vision Converter (DVC)

## Functional Requirements --- Working Specification

**Status:** Working draft for review\
**Purpose:** Consolidate the functional requirements and decisions
agreed during planning.\
**Scope:** Product behaviour, user experience and operational
requirements. This is not an implementation design and does not
authorise coding.

------------------------------------------------------------------------

## 1. Product purpose and principles

DVC is a Windows desktop application that converts supported Dolby Vision Profile 7 MEL sources into Profile 8 output in its first usable release. FEL support is planned after the WinForms application and update mechanism are operational. Profile 8 sources are recognised and skipped.

Principles:
- Modular, maintainable, reliable for long-running conversions and recoverable after interruption.
- Quiet during normal operation; important failures must be clearly surfaced.
- Private and low-impact, with no telemetry or unnecessary background activity.
- Runs as a standard Windows user.
- Distributed through a conventional Windows installer.
- The existing PowerShell conversion script remains unchanged and is the behavioural reference for MEL parity. FEL parity is assessed when FEL is implemented.
- Document deviations from the PowerShell behaviour.
- Complete and review requirements and obtain a Codex audit before implementation. The audit must not implement anything.

## 2. Source profiles and conversion behaviour

### 2.1 Profile 7 MEL/FEL

- Profile 7 MEL follows the MEL conversion path and is the first supported conversion path.
- Profile 7 FEL follows the planned FEL conversion path, implemented only after the WinForms UI and update mechanism are operational.
- Both paths target Profile 8.
- Until FEL implementation is complete, FEL sources are reported as **Skipped – Unsupported** / **Not implemented yet**, not as missing-dependency failures. MEL processing remains available.
- The pipeline engine is domain-neutral: it orchestrates generic steps and selected implementations; Dolby Vision-specific behaviour belongs in modules/implementations.

### 2.2 Profile 8

Profile 8 is the target format, not an input conversion mode. When source analysis identifies Profile 8:
- Mark **Already P8** / **Skipped**.
- Do not encode, extract conversion intermediates, inject RPU, remux, validate or modify the source.
- Do not create a conversion working directory or output.
- Do not create a per-film conversion log, Conversion History record or Performance History measurement.
- Include the item and outcome in the Queue Report and relevant queue Activity, but do not include it in conversion/performance log data collection.
- Continue to the next queue item.
- This applies regardless of installed tools or conversion-path readiness.
- A queue containing only Profile 8 items is valid and completes normally without conversion work.
- The only exception is recovery of a conversion for which checkpoint and intermediate data already exist. In that case, Recovery Validation must establish whether the expected Profile 8 output is valid before DVC can mark the conversion Completed.
- There is no general-purpose Full Validation operation for arbitrary Profile 8 inputs.

### 2.3 Output

- Final output sits alongside the source.
- Name: `<source basename>_P8.mkv`, matching the existing PowerShell pattern.
- Intermediates and working data live under the configured working root.
- Never modify or delete the source.

### 2.4 Existing output collision

If the expected `_P8.mkv` already exists:
- Inspect its Dolby Vision profile using the same fail-closed profile-detection principle as source analysis.
- If it is Profile 8, do not overwrite or treat it as a conversion performed by the current queue. Report **Already P8 – Output Exists**; do not run conversion or validation against it.
- If it is not Profile 8, or detection fails/is inconclusive, report **Output Collision** and require user resolution. Never automatically overwrite.
- For a new conversion, write to a unique temporary output. Run Conversion Validation against that temporary output, then publish it to the final name using an atomic/no-overwrite operation.
- If another process creates the final path before publication, publication must fail safely. Retain the validated temporary output and report **Output Collision**; never replace the competing file.
- Existing-output profile detection does not imply validation and does not make the existing file a Completed conversion.

## 3. Source analysis

Source analysis is lightweight classification, not Conversion Validation or Recovery Validation.
Initially reproduce the existing PowerShell behaviour:

1.  `dovi_tool extract-rpu -i <source.mkv> -o <scratch>\RPU_sample.bin -l 1439`
2.  `-l 1439` is inclusive: up to 1,440 frames.
3.  `dovi_tool info -i <scratch>\RPU_sample.bin -s`
4.  Recognise using the existing regex-style output:
    -   `Profile: 7 (FEL)` → FEL
    -   `Profile: 7 (MEL)` → MEL
    -   `Profile: 8` → already target format
5.  Failed command, missing/malformed/unrecognised output must fail
    closed; never guess.

The analyzer must also:

- Preserve the existing regex-based profile parsing approach initially.
- Record the dovi_tool version and test recognised formats, malformed/unexpected output and command failures.
- Begin full RPU and HEVC extraction only after positive Profile 7 MEL/FEL identification.
- Verify the supported dovi_tool build's version-report mechanism during implementation.
- Treat source analysis as classification only; it does not prove the entire source is valid.

Before Dolby Vision sample extraction, inspect the container's video
track inventory. The initial release supports source MKVs with exactly
one video track. If more than one video track is present, do not select
one by order, flags, name or metadata and do not attempt conversion.
Mark the item **Unavailable** with reason code
`MultipleVideoTracksUnsupported`, show a clear explanation, record a
structured unsupported-input event, and continue with the next queue
item. Do not create a per-film conversion working directory or start
conversion processes for this item. This applies even if one track
appears to be the obvious primary or Dolby Vision track. The item remains
eligible for Outstanding Work Export and may be retried as a new linked
attempt by a future version.

The unsupported-input event is a reusable local record, not a
multiple-track-specific logging path. It includes a stable reason code,
timestamp, DVC version/build, detection outcome, relevant technical
properties and diagnostic evidence, and relevant tool/version
information. For `MultipleVideoTracksUnsupported`, record the detected
video-track inventory and available codec, resolution, frame rate, bit
depth/pixel format and Dolby Vision information, plus inventory
tool/version and detection details. Store it in persistent application
data and include it in queue-level Activity and the Queue Report. Do not
transmit it automatically.

## 4. Application readiness and dependencies

### 4.1 Readiness lifecycle

- Run local dependency readiness checks automatically at application startup.
- Queue creation and file/folder addition are always available, independently of dependency readiness. Profile detection and the relevant path decision occur when each item reaches processing.
- Recheck dependencies immediately before starting or resuming a queue. If a dependency version changed but remains compatible, notify the user without requiring confirmation. If it is no longer compatible, block only the affected conversion path.
- A queue containing only Profile 8 items can complete even if no conversion path is ready.
- Provide **Re-check Requirements** to rerun all checks.
- Cache successful readiness for the current application session; do not repeat checks before every film.
- A new app launch checks local dependency readiness again. After an application update, recheck local dependencies on next launch; this does not perform an update-service request.
- External tool changes while DVC is closed are detected at next startup.
- Update-service unavailability must not block startup or local dependency checks.
- If a dependency becomes unavailable during a queue, safely finish or interrupt the active step according to its failure classification. Continue analysing subsequent queue items. Process films whose implemented conversion path remains available; when an item requires the unavailable path, mark it **Skipped – Requirements**, record the missing dependency in queue Activity, and continue. Profile 8 items remain processable as Already P8 without conversion dependencies. Do not silently switch encoder or processing method. Recheck requirements before a later user-initiated retry/resume.

### 4.2 Requirements and App Information

The Requirements view/overlay shows each dependency's name, functional category, purpose, detected installation path/status/version, minimum required version, official download/author link, and separate MEL/FEL applicability/status. Use a tick for installed, executable and compatible; red cross for required but missing/incompatible/unable to execute; neutral dash when not required for that path. Before FEL implementation, its path is explicitly **Not implemented** (a distinct state), not missing/incompatible/not required; it must not block MEL. Provide concise MEL/FEL explanations.

A separate **App Information** view shows:
- DVC application version and update status.
- Registered third-party tool versions and compatibility status.
- Distinct states for compatible, newer/untested, incompatible, missing and unable to determine version.
- A user-invoked **Check for Updates** action. No update check or update metadata retrieval occurs automatically at startup or in the background.
- A clear statement that DVC operates independently and does not automatically transmit telemetry, usage information or diagnostic reports. Users may export a diagnostic report and email it manually to the author.
- Support email: `[AUTHOR_SUPPORT_EMAIL — to be supplied]`.
- Project website: `[PROJECT_WEBSITE_URL — to be supplied]`.
- If an explicitly requested update check cannot retrieve release information, show an explanatory status in App Information. Update-service failure must not affect local startup, requirements checks, queue management, conversion, reporting or access to local history.
- Release information and installer download are separate actions. After the user selects **Check for Updates**, show available version/release information and notes. Download begins only after the user explicitly selects **Download Installer**. Do not automatically launch an email client or installer.
- App Information is read-only apart from explicit update checking, installer download and relevant local requirements recheck actions. DVC does not install or update third-party tools.

### 4.3 MEL/FEL readiness rules

- Evaluate requirements separately for MEL and FEL.
- Shared dependency failures can affect both paths.
- MEL can be used when its own requirements pass, regardless of FEL readiness.
- Profile 7 MEL proceeds only if MEL requirements pass.
- Once implemented, Profile 7 FEL proceeds only if FEL requirements pass. Before FEL implementation, it is reported as **Skipped – Unsupported**, not as a dependency failure.
- If an implemented path is unavailable, skip that film with an explanatory Activity warning; record missing dependency details for later retry. Status: **Skipped – Requirements**. Continue queue.
- Profile 8 is always skipped as Already P8, regardless of dependency readiness.

### 4.4 Dependencies and version policy

Dependencies include dovi_tool, FFmpeg/FFprobe, VapourSynth/VSPipe, FelBaker and MKVToolNix/mkvmerge. FEL-only dependencies are not a release blocker for the initial MEL application.

Exact executable locations, minimum versions and official URLs must be established. Distinguish supported versions, newer untested versions (warn unless unsafe), older/incompatible versions (block affected path where correctness is at risk), and missing/non-executable tools. Record detected paths and versions. DVC does not install or automatically update third-party tools.

## 5. Pipeline architecture and execution

### 5.1 Architecture

-   .NET 10 Windows desktop app, Windows Forms UI and tray.
-   UI independent of engine internals.
-   Domain-neutral pipeline engine.
-   Typed, constrained, versioned pipeline definition: ordered steps,
    stable IDs, dependencies, conditions, implementation selection,
    per-instance settings/inputs/outputs. Not a general-purpose workflow
    language.
-   Static modules initially; no dynamic plugin loading unless
    justified.
-   Layers: application/UI, pipeline engine, step modules,
    infrastructure.

Infrastructure includes process runner, logging, checkpoints/recovery,
file/work-directory services, configuration, progress, cancellation and
sleep prevention.

### 5.2 External processes

-   Run tools as hidden child processes.
-   Drain stdout/stderr asynchronously.
-   Persist timestamped diagnostics.
-   Record executable, arguments, working directory, process identity,
    start/end times and exit code.
-   Await actual process exit; never infer completion from console
    disappearance or file existence.
-   A step is not complete until process exit and required artifact
    validation.
-   FEL VSPipe and FFmpeg may run as independent child processes
    connected by Y4M. Coordinate failure/cancellation, close pipes, stop
    peer and reap both.
-   Distinguish cancellation, process failure and application shutdown.
-   Prevent system sleep during conversion using Windows execution-state
    API; allow display to turn off; restore normal sleep behaviour
    afterwards.

## 6. Global settings

All settings are global; no per-film overrides.

| Setting | Default |
|---|---|
| NVENC CQ | 22 |
| NVENC preset | P7 |
| VapourSynth threads | Detected logical processor count at first launch |
| Automatic retries | 2 additional attempts |
| Shutdown countdown | 10 seconds |
| Working root | User-selected; initial default is a `Conversion` subfolder under the configured working location |

- Detect the number of logical processors (hardware threads) on first launch and persist that detected value as the initial VapourSynth thread setting. Do not silently recalculate the saved setting on later launches.
- The VapourSynth thread rocker permits integer values from 1 through the detected logical-processor count, inclusive. Users cannot set more than the detected maximum. Display the detected count alongside the selected value.
- Settings changes affecting pipeline outputs invalidate affected stages and downstream dependants during recovery; unaffected valid stages may be reused only when compatibility is positively established.
- Settings are available while constructing a queue, but inaccessible during processing, including between films. Settings return when the queue finishes or is safely terminated and the application returns idle.

## 7. Working storage

### 7.1 Installation, application data and working root

- Application binaries live in the user-selected installation directory.
- All authoritative writable application data lives under `%LOCALAPPDATA%\DolbyVisionConverter\`, independent of the installation directory and writable by the standard user.
- Local AppData contains Configuration, active Queue state/backups/checkpoints/recovery metadata, application Logs, Diagnostics, Conversion History, Performance History and update state.
- The conversion working directory is user-selected and may be on a different volume from the source and installation. It contains conversion intermediates and temporary processing artefacts.
- The default working location must be writable by a standard user; it must not depend on writing beneath a protected installation directory.
- Final MKV output remains beside its source.

### 7.2 Film working directories

Each film has an isolated subdirectory beneath the configured working root containing conversion intermediates and temporary processing artefacts. Authoritative queue/checkpoint/recovery metadata and `Queue History Pending` remain in persistent Local AppData, independent of the configured working root. Per-film transient conversion logs and temporary diagnostics may be held with that film's working data. Failed and interrupted work retains the recovery artifacts needed for its defined recovery path; cancelled work follows the separate cancellation-retention rule in §7.3.

### 7.3 Cleanup

After Conversion Validation passes, the output is safely published and the completion record is durably committed, delete the film's disposable working directory, including intermediates and transient per-film logs. Never delete source or final output. If cleanup fails, the film remains **Completed** with a separate cleanup warning; retain leftover files for later cleanup and continue the queue.

Failed and interrupted work retains the intermediates and diagnostics required for investigation or recovery. Cancelled work is not resumable: retain its final cancellation report, item/queue diagnostics and historical status/reason. Once those records are durably committed, its intermediate media files and temporary working data may be deleted. Profile 8 creates no conversion working directory.

### 7.4 Changing working root

- Only allowed while constructing a queue, before processing starts; not allowed while running or paused.
- Pre-scan destination for all potential folder/file collisions and present them for user resolution. DVC must not automatically overwrite, merge, reuse or rename destination content.
- Use staged cross-volume migration: copy required data to a destination staging area; verify copied files and checkpoint integrity; only then commit queue path changes. Retain original data until the destination is confirmed authoritative and usable.
- Revalidate destination immediately before migration. If any stage fails, original arrangement remains authoritative. If a crash occurs, a migration journal/commit marker must allow safe completion or rollback without guessing.
- Cross-volume rollback limitations must be handled explicitly; never delete the original copy before verified commit. Report incomplete rollback/cleanup clearly.
- `Queue History Pending` is persistent Local AppData and is not moved when the conversion working root changes. Working-root migration must not move, delete or invalidate pending Queue History.

## 8. Storage capacity

### 8.1 Per-volume estimates

- Do not use a single aggregate free-space allowance as proof that all required volumes have sufficient capacity.
- Calculate capacity independently for every volume required for conversion writes: source/output volume and conversion working volume. Queue History/archive storage is assessed separately and is not a conversion pre-flight blocker because it has a non-fatal local pending-history fallback.
- The initial release's estimates are MEL-only. FEL storage estimates are deferred until FEL implementation and representative FEL measurement.
- Do not finalise multipliers or fixed safety margins from source MKV size alone. Audit the unchanged PowerShell MEL workflow to identify intermediate files and lifetimes, then perform a controlled representative MEL conversion while measuring peak additional usage and which files coexist.
- Derive per-volume estimates and safety margins from measured peak usage. Keep the policy centralised in source code, not user-configurable, and document its assumptions.
- Recalculate when queue contents or locations change and as successful films complete. Do not retain capacity allowance for work already completed.
- Show required and available capacity for each relevant volume. Estimates are conservative planning values, not guarantees; runtime monitoring remains mandatory.

### 8.2 Insufficient space before processing or when adding

- Before a film starts, refuse to start it if any volume required for that film lacks its calculated headroom.
- Show estimated requirement, available space and shortfall for each affected volume. Leave the film queued and untouched; do not automatically skip it or move to the next film.
- When a proposed folder addition exceeds capacity, cancel the entire proposed addition; never partially add it. Show required, available and shortfall, and offer a working-directory change where applicable or cancellation so the user can adjust the queue.
- A working-root change is only allowed before processing and must safely migrate/retain required data.

### 8.3 Insufficient space during processing

- Monitor actual free space during processing and before major file-producing operations. Polling interval and predictive thresholds must be verified against measured MEL write patterns; polling alone is not a guarantee.
- If the source/output or conversion working volume breaches its safety threshold, do not start another step; safely stop the active writer with bounded grace then force termination if necessary; reap all children; save checkpoint/diagnostics; mark **Interrupted – Insufficient Storage**; preserve intermediates; pause the remaining queue.
- Do not automatically skip remaining films. Require sufficient space and explicit user Resume; revalidate interrupted work and reuse only trustworthy artifacts.
- If a required source/output or working drive disconnects, safely stop affected processes, preserve valid checkpoints/work and pause. Monitor for availability but never resume automatically.
- Queue History archive storage failure is non-fatal to conversion. Save pending reports/Activity under `Queue History Pending` in persistent Local AppData, outside the working directory, and retry archive persistence. If both archive and fallback storage are unavailable/full, warn prominently and retain what can be safely retained; do not silently discard history or jeopardise conversion.

## 9. Queue management

### 9.1 Adding and discovery

- One Add/Convert action; selected items determine files/folders. Add individual MKVs or recursively scan selected folders, including children.
- One MKV adds immediately. Multiple MKVs show count and ask confirmation; cancellation leaves queue unchanged.
- Queue creation and addition are independent of dependency readiness; files can be queued before profile/path suitability is known.
- Folder scan creates a snapshot. Files subsequently added to or removed from the source folder do not silently alter the queue. A new scan is required to discover additions. A queued file that is moved/renamed/deleted remains queued and becomes **Unavailable** when its turn arrives until corrected.
- Folder selection uses an expandable/collapsible folder tree. Root/folder checkboxes select/deselect eligible descendants; individual MKV checkboxes select files; parent checkboxes show checked, unchecked or indeterminate. Eligible MKVs are initially selected. Expansion/collapse does not change selection.
- Already queued files remain visible as Already queued with disabled checkboxes. Scan summary reports discovered MKVs, eligible files, already queued files, unsupported file types and inaccessible files/folders.
- Scanning does not assess Dolby Vision profile or dependency readiness; those are processing-time decisions.
- Duplicate detection normalises absolute Windows paths case-insensitively and resolves relative paths. Where supported, use filesystem identity to recognise aliases such as mapped-drive/UNC paths, junctions and symbolic links. Do not hash file contents. If identity cannot be established, handle possible duplicates conservatively and visibly rather than silently assuming they are distinct.

### 9.2 Editing and order

| Action | Before start | While running |
|---|---|---|
| Add files/folders | Yes | Yes; append to end |
| Remove pending item | Yes | Yes |
| Change pending source | Yes | Yes |
| Reorder | No | No |
| Reset | Yes | No |
| Modify active item | N/A | No |
| Change working root | Yes | No |
| Change settings | Yes | No |

- Folder selection order defaults alphabetical; queue processes displayed order. New items append to end.
- Only pending films may be removed or have their source paths corrected while processing. Active, completed, failed, skipped and unavailable entries cannot be edited or removed from the active batch.
- Convert button changes to **Add More** while queue runs.

### 9.3 Starting

- One item: **Start Conversion**. Two or more: **Start Queue**.
- Start opens a non-blocking 10-second countdown overlay. Disable underlying input; only Stop remains interactive. No external processes or partial outputs before expiry.
- Queue may contain only Profile 8 items and may start even if no conversion dependencies are ready.

## 10. Processing, outcomes, retries and controls

### 10.1 Processing and statuses

- Process films sequentially to avoid GPU contention. Maintain independent checkpoint/recovery metadata per film in Local AppData.
- Queue may be extended while running. Active film cannot be removed or changed.
- Terminal and working statuses include Pending, Analysing, Converting, Validating, Completed, Already P8, Already P8 – Output Exists, Skipped – Unsupported, Skipped – Requirements, Unavailable, Output Collision, Failed, Cancelled, Interrupted and Interrupted – Insufficient Storage.
- Transient conditions such as Retrying, Pausing – Finishing Current Step, Waiting for User and cleanup warnings are shown as Activity/contextual indicators rather than adding unnecessary terminal statuses.

### 10.2 Conversion completion and commit

A film is not Completed until all of the following have occurred:
1. Conversion and muxing steps finish.
2. Conversion Validation passes (or returns an explicitly accepted Warning outcome).
3. The unique publishable temporary MKV is located in the source directory, on the same volume as the final destination. It is published to the final output path using a same-directory/same-volume atomic no-overwrite rename.
4. Completed status, checkpoint and Conversion History record are durably committed.

This is the conversion commit point. Before it, the film is unfinished; after it, it is Completed. Before publication begins, persist the exact unique temporary path, intended final path and conversion-attempt identity in the checkpoint. Never overwrite an existing final path. If another process creates the destination before publication, retain the validated temporary MKV and report Output Collision. Cleanup happens after commit. Cleanup failure leaves the film Completed with a cleanup warning; retain leftovers and continue. The exact Windows API, filesystem assumptions, flush/durability semantics and crash guarantees for atomic publication and persistence remain technical research; if required same-volume no-replace semantics cannot be guaranteed, fail safely rather than silently copy/delete across volumes.

Already P8 is immediately reported and skipped with no conversion work or conversion/performance log data. Skipped – Unsupported, Skipped – Requirements, Unavailable and Output Collision are reported in the Queue Report but do not contribute to Conversion History or Performance History. Queue-level Activity may record these decisions without creating per-film conversion logs or performance measurements.

### 10.3 Retry and failure classification

- Default: two automatic retries after the initial attempt, for safely restartable transient failures.
- Retry delay is an internal, centralised, context-sensitive policy, not a user setting. Codex researches appropriate backoff and tool-specific classifications.
- **Transient:** temporary file/network access or I/O failure, unexpected external-process exit without evidence of invalid input, or other recoverable failure. Retry up to the configured count if the step can safely restart.
- **Permanent:** structurally invalid/corrupt source, unusable video, invalid command/parameters, source identity change, or genuine Conversion Validation failure. Do not retry automatically.
- **Environmental/queue-level:** required source/working drive unavailable or insufficient storage requires safe interruption, preservation of recovery data and queue pause for user intervention. If a conversion dependency becomes unavailable, follow §4.1: continue analysing later items, skip only items requiring that unavailable path as Skipped – Requirements, and continue unaffected paths. A GPU/driver failure that prevents the active encode from safely continuing is handled as an environmental failure; do not silently switch to software encoding.
- Before retry: stop and reap failed processes and peers; inspect the failed step's checkpoint and outputs; reuse only outputs demonstrably complete and valid; quarantine incomplete/corrupt intermediates; restore the last trusted checkpoint; verify inputs; restart only the affected stage when safe. Never blindly reuse partial output. A genuine Conversion Validation integrity failure is not automatically retried. If Recovery Validation positively identifies an incomplete/corrupt intermediate, quarantine it and restart the affected stage. If the cause is uncertain, preserve evidence and require user intervention.
- After retries exhausted, mark Failed and continue where the queue can safely proceed. Preserve attempt diagnostics even if a later retry succeeds.
- Manual retry rechecks source and requirements, validates/reuses only trustworthy completed work and retains prior diagnostics.
- If a source is missing/moved/renamed when its turn arrives, mark **Unavailable**, record the reason, continue to the next film and retain the entry for later path correction and retry.

### 10.4 Pause and terminate

**Pause:** Never interrupts or requests cancellation of a running process. Allow the current pipeline step and its processes to finish naturally, save checkpoint, then pause before starting the next step. If between steps, pause immediately. While waiting, show **Pausing after current step** and make clear that a long-running step may take considerable time to finish. Terminate remains available as the explicit way to stop a hung or unwanted active step.

**Terminate:** Requires confirmation showing film, step, elapsed time and ETA where known. Request graceful cancellation, wait a bounded period, then force termination if necessary. Reap all child processes, save recovery state, preserve intermediates/diagnostics and leave the queue resumable. Never mark partial output complete. The app cannot exit until children are reaped and state is saved.

Pause/Resume and Terminate are available from both main window and system tray when appropriate.

## 11. Recovery and persistence

### 11.1 Checkpoints and source identity

- Authoritative queue, checkpoint and recovery metadata is stored in `%LOCALAPPDATA%\DolbyVisionConverter\Queue`.
- Persist atomically: schema/pipeline versions, source identity, settings and relevant module/tool versions, step state, commands/arguments, input/output identities, validation results, failure/interruption details and timestamps.
- Source identity is exactly full absolute path, file size and last-modified timestamp in UTC. All three must match. Do not calculate content hashes or use stronger fingerprinting.
- Open source files read-only. Do not unnecessarily lock them against ordinary access.
- Recheck the same identity attributes before source analysis, before each major pipeline stage that reads the source, before Conversion Validation and before publication/final acceptance. If any attribute changes during processing, stop and invalidate affected work; require a fresh conversion and do not reuse potentially contaminated intermediates.

### 11.2 Recovery

- On recovery, all three source identity attributes must match before prior work can be reused. If any differs, require a fresh conversion from the beginning.
- Validate completed steps and their artifacts before reuse; never trust existence or size alone.
- If a process completed but its checkpoint commit did not, treat the step as uncertain and validate its output. Recovery is driven by persisted checkpoint/intermediate facts and recorded conversion-attempt identity, not by a general source-validation entry point. A Profile 8 profile match alone is not proof that a file belongs to the interrupted attempt.
- If checkpoint and intermediate files indicate a conversion had reached/created a Profile 8 output, perform targeted **Recovery Validation** against the expected checkpoint/conversion state before marking Completed. This exception applies only to DVC's own interrupted conversion recovery; it is not a general Profile 8 validation feature. The checkpoint records the unique temporary output path and intended final path before publication. If only the temporary file exists, verify attempt ownership and Recovery Validate it; if valid, attempt no-overwrite publication without re-encoding. If only the final file exists, verify its association with the attempt and Recovery Validate it; if valid, complete the commit without re-encoding. If both exist, validate the final file first; if it passes, complete the commit and retain the temporary file until the commit is safely recorded, after which cleanup may remove it. If the final file fails, preserve both files and require investigation. If ownership is uncertain, files differ unexpectedly or validation fails for an unexplained reason, preserve evidence and require user intervention. Never guess, overwrite or silently delete potentially useful artifacts.
- Settings changes invalidate affected steps and downstream dependants; preserve unaffected valid work only when compatibility is positively established.
- Missing/corrupt checkpoint: report and offer safe recovery or fresh start; never guess. Corrupt active queue: try last known-good backup; do not silently start fresh.
- Queue writes are atomic (temporary file, flush, replace, backup). Save on every meaningful change.

### 11.3 Unexpected shutdown

- No auto-start with Windows; no startup task/service.
- Next manual launch detects crash/power-loss abnormal termination and offers a recovery summary with completed, failed, interrupted and pending counts plus interrupted step.
- Offer Review/Resume, Remind Me Later and Discard Unfinished Batch (confirmation). Never resume automatically.
- Intentional pause/termination restores paused/stopped state, not abnormal warning.

### 11.4 Single instance

- Enforce one DVC instance machine-wide across all Windows user accounts and sessions.
- A second launch must not start another conversion engine or queue processor. If the existing instance is in the same interactive session, bring it forward.
- If launched from another Windows user/session, exit with a generic already-running message. Do not signal, message or otherwise communicate with the other session.
- Do not expose one Windows user's queue, settings, paths, logs or media information to another user. Machine-wide exclusivity must not imply cross-user data access. Enforce appropriate per-user/session ACLs; a global mutex alone does not define the privacy boundary.

## 12. Progress and performance estimates

### 12.1 Current progress

Show film, step number/total, step elapsed time, estimated total and remaining time where known. Estimated progress is elapsed/estimated duration. If FFmpeg frame progress is available, use it as primary; historical estimate secondary. Clearly label estimates. With no useful history, show elapsed time and indeterminate progress, not an invented ETA.

### 12.2 Queue duration

Estimate total queue duration before start and during processing, including active remaining time and pending films. Recalculate asynchronously when queue changes; keep previous estimate with **Recalculating…** and discard stale calculations. If a film lacks history, mark total provisional/incomplete.

Use a fallback hierarchy: sufficiently sampled exact match across relevant factors; closest comparable group while progressively relaxing less important factors; broader path/resolution group; otherwise no ETA. Define minimum sample counts and matching/interpolation rules during implementation rather than inventing precision.

### 12.3 Performance history

- Store successful completed step timings only. Failed, cancelled, interrupted, skipped and unavailable items do not contribute.
- Group by duration, MEL/FEL path, resolution, step, CQ, NVENC preset, VapourSynth threads, GPU model and relevant application/module/tool versions.
- Maximum 10 observations per category using the agreed smoothing concept. The exact calculation must be written as an explicit equation and example before implementation; do not interpret it as a conventional rolling average without confirming the intended recurrence.
- Performance History is separate from queue/checkpoint state and is not a processed-file database.

## 13. Main application experience

### 13.1 Main views and layout

The main window provides four primary views: **Queue**, **Settings**, **Results** and **App Information**. Queue is the default working view. The layout remains compact and context-sensitive; show only controls relevant to the current view and queue state.

Queue is collapsible and shows count/current status when collapsed. Activity is a separate movable modeless window, automatically shown when a film begins processing, with the active event at the top and prior events below. Closing it hides it without affecting processing; the active queue item's Activity View reopens it. It reappears for the next film at its remembered position. Historical Activity opens as a modal overlay over the main window. Main-window close/minimise and tray behaviour must not interrupt processing.

Settings is a view within the main window, with vertically scrollable sections and all settings visible (no accordions). Unsaved changes are highlighted; saved values remain visible; Save/Revert appear when needed. Navigating away must not silently discard changes. Save validates and commits atomically.

Results contains Last Queue Report, Conversion History and Performance History. App Information contains application version/update status and registered third-party tool versions/compatibility as defined in Section 4.2.

### 13.2 Quiet operation and status

- Past Activity events are monochrome; current operation is highlighted with pipeline-step colour.
- White indicates idle/finished; red indicates alert/failure; active step uses its step colour; paused uses a muted current-step colour.
- No Windows notifications, popups or sounds for normal activity or completion.
- Important failure when a film cannot be processed generates a Windows notification, a prominent main-window alert, a prominent Activity alert where visible and a red tray indicator, including while minimised. Windows notifications can be muted independently from the in-app/tray alert.
- A failure notification identifies the film, reason and whether the queue is continuing or paused. Clicking it restores DVC and the relevant film.
- The red tray indicator remains until the user acknowledges the alert. Multiple unacknowledged failures are retained; a later failure reactivates the alert. Normal events do not clear failure alerts. Acknowledgement clears the alert state, not history or diagnostics.
- No repeated routine step notifications. Text accompanies colour; never rely on colour alone.
- Queue outcomes including Already P8, Skipped – Unsupported, Skipped – Requirements, Unavailable and Output Collision remain visible in reports, but only actual successful conversions contribute to conversion/performance data.

### 13.3 Tray

- Same status colour as main window; simple icon recognisable at small sizes.
- Single-click and double-click restore the main window where session permissions allow.
- Right-click quick menu: Open, Pause/Resume, Terminate, Re-check Requirements when appropriate, Settings when available, Exit when safe.
- Tooltip: current film, step number/total, estimated progress and queue position.
- No flashing/attention animation during normal operation.
- Machine-wide single-instance enforcement does not permit one Windows user to inspect another user's DVC session or data.

### 13.4 Window and shortcuts

- Idle X closes normally. With an unstarted queue, X confirms before discarding.
- During the start countdown, Stop must be used first; underlying close/input is disabled.
- During processing, X hides to tray. Explicit Terminate is required to stop processing.
- `Ctrl+A`: Add files/folders. `Ctrl+,`: Settings. `Esc`: close expanded panel or dismiss non-critical overlay.
- Pause/Terminate are explicit controls, not keyboard shortcuts.
- During countdown all underlying input is disabled.

### 13.5 Display and theme

- Support Windows scaling at 100–200% and beyond.
- Resizable; remember window size/position and section sizes; maintain minimum usable dimensions.
- Keyboard navigation and visible focus.
- Light theme default; Light/Dark/Windows appearance preference applies across main window, overlays, dialogs, Activity and tray menus.
- Maintain contrast/status colours in both themes.

### 13.6 Identity

- Full name: Dolby Vision Converter.
- Short name: DVC for compact areas.
- Icon concept: stylised optical disc with DVC lettering; simplified for tray.
- App Information displays the independent-operation and no-automatic-transmission statements, diagnostic-report export explanation, support email placeholder and project website placeholder specified in §4.2.

## 14. Results, reports and history

The Results view contains Last Queue Report, Conversion History and Performance History.

**Last Queue Report** contains every item/outcome from the most recently completed batch, including Completed, Already P8, Already P8 – Output Exists, Skipped – Unsupported, Skipped – Requirements, Unavailable, Output Collision, Failed, Cancelled and Interrupted where applicable. A batch containing only skipped/unavailable items still produces a normal Queue Report. It remains available until a subsequent batch completes.

**Conversion History** contains successful DVC conversions only, newest first. It is not a media library. Records include source profile, date, source/output sizes, reduction, duration, validation result/warnings, processing settings, successful step timings and relevant tool versions. It remains after temporary working data is cleaned up.

**Performance History** stores successful conversion step timings only. Skipped, unavailable, failed, cancelled or interrupted items do not contribute.

### 14.1 Queue History

Queue History stores complete batch reports and per-film Activity history, including outcomes, validation details, warnings, timings, relevant settings, tool versions and diagnostics useful for later analysis. It does not retain large video intermediates.

Retention modes: retain all, or retain the last X complete batches; default last 3. Retention applies to whole batches. Active, paused, interrupted or otherwise unfinished batches and pending-to-archive history are never removed by retention cleanup.

Queue History has a separate configurable local or network/NAS archive location. Archive unavailability is non-fatal to conversion. Save unsaved reports and Activity in persistent `Queue History Pending` under Local AppData, outside disposable per-film working directories; retry archive persistence when available and retain the local copy until destination save is verified. If both locations are unavailable/full, warn prominently, preserve what is possible and never silently discard history. `Queue History Pending` is independent of the working directory and is excluded from working-directory migration.

### 14.2 Export

Exports are user-initiated and non-destructive.

| Data | Formats | Scope |
|---|---|---|
| Queue Report | HTML, CSV | One selected batch or all archived batches |
| Conversion History | CSV, JSON | All records or selected completion-date range |
| Performance History | CSV, JSON | All records or selected date range |

Queue Reports are intended to be human-readable; no JSON Queue Report export is required. Conversion and Performance JSON use versioned schemas. CSV exports use stable documented column names. Exporting does not modify source records.

### 14.3 Queue export/import

Unstarted Queue Export/Import is distinct from configuration backup and from the unfinished-work export required for application updates. It supports an unstarted queue only and includes source paths, queue order and relevant queue settings; excludes checkpoints, intermediates, per-film logs and recovery state. Import previews the queue and rechecks source availability and requirements.

### 14.4 Completed batch finalisation

When every item reaches a terminal outcome, finalise the batch, persist the Queue Report and relevant history, archive Queue History (or retain it in Queue History Pending), and make the queue available for a new batch. A batch containing only Already P8, Skipped, Unavailable or collision outcomes still gets a Queue Report. Those outcomes do not contribute to conversion/performance logs. Do not overwrite the previous report when a new batch is merely started.

## 15. Updates

- DVC performs no startup update check, background update polling, automatic update metadata retrieval, telemetry, usage analytics or diagnostic upload. It requires no account or registration and remains fully usable offline.
- Update checking occurs only when the user explicitly selects **Check for Updates** in App Information. Checking release information and downloading the installer are separate actions. No installer download begins until the user explicitly selects **Download Installer**.
- The project website/hosting may provide project and release information, release notes, a current-version/download manifest and installer packages. No user account is required. Hosting does not authorize telemetry or diagnostic transmission.
- Update-service or website failure never blocks local application startup, dependency readiness checks, queue creation/management, conversion, reporting or access to local history. Show the failure only as update-service status; do not confuse it with dependency readiness.
- App Information shows DVC version, manually retrieved update status, registered tool versions and compatibility. No update-related notification or network activity is initiated on a later launch unless the user asks for it.
- No forced or silent installation. Downloading does not close DVC; the user closes DVC and runs the installer.
- Never install/apply an update while a queue is running, paused or interrupted, or while unfinished recovery data exists.
- For an unstarted queue, use the normal unstarted Queue Export/Import facility before updating.
- For an unfinished queue, offer an **Outstanding Work Export** containing Pending/unprocessed, Failed, Interrupted and Unavailable items, preserving source paths, original order and relevant queue settings. Exclude Cancelled items and completed items. On import into the new version, every exported item is treated as fresh work and reprocessed from the beginning; no checkpoint, intermediate, partial output or prior attempt state is migrated.
- Exclude completed films from Outstanding Work Export. Before permitting update, persist completed-film Conversion History, Performance History, Queue Report and Queue History as usual. Completed records remain in the existing data and are preserved by the update.
- The user may decline the update export and continue troubleshooting/retrying with the current version. Alternatively, create and verify the Outstanding Work Export, explicitly confirm retirement of local unfinished queue/recovery data, then update and reprocess exported items with the new version.
- Do not alter/delete the original queue or recovery data until the export is successfully created and verified and completed-film records are safely persisted. If export or persistence fails, block update and preserve original data.
- The update may proceed only after the user has resolved the unfinished queue through the defined export path (or explicitly discarded the unfinished batch after clear confirmation). Never silently discard recovery data. Export categories are exactly Pending/unprocessed, Failed, Interrupted and Unavailable; Cancelled and completed items are excluded.
- In-place upgrade preserves Local AppData settings, completed history, Queue History, diagnostics and pending data. Recheck dependencies on next launch.
- Verify the expected publisher signature on the installer before installation. A checksum alone is insufficient to establish authenticity. Manifest authenticity/trust, signing identity, key management and hosting details remain technical design/research matters; do not claim unverified guarantees. Service timeout, proxy and offline behaviour must be non-blocking.
- Define application/data/checkpoint version compatibility; never silently reuse incompatible work. Do not promise cross-version checkpoint migration.

## 16. Installer and third-party tools

- Conventional Windows installer/uninstaller.
- Default installation directory `C:\Apps\DolbyVisionConverter`, user-selectable. Binaries only; user data is separate in Local AppData.
- Start Menu shortcut by default; optional desktop shortcut.
- No Windows auto-start, service or scheduled task.
- Standard user for normal operation; installer may elevate only if selected location requires it.
- Installer checks ordinary-user write access to user data locations.
- Uninstaller preserves Local AppData and working/recovery data by default and asks explicitly before deleting user data.
- In-place upgrades preserve user data.
- Third-party tools installed independently; DVC detects/reports, does not bundle or automatically update them.

## 17. Logging and diagnostics

- Application logs: persistent timestamped startup, readiness, settings, queue, update, error and version events, stored under `%LOCALAPPDATA%\DolbyVisionConverter\Logs`.
- Authoritative queue/checkpoint/recovery metadata and diagnostic exports live under `%LOCALAPPDATA%\DolbyVisionConverter`.
- Per-film transient conversion logs and intermediates live with that film's working data. Retain failure/interruption diagnostics; remove them after successful commit/cleanup, subject to cleanup warnings.
- Queue-level Activity/report data includes queue decisions and outcomes. Profile 8, unsupported, requirements-skipped and unavailable films do not create per-film conversion logs or performance measurements.
- User-facing errors are concise; raw tool output is in diagnostics. Important failures remain visible when minimised; ordinary completion remains quiet.
- **Export Diagnostic Report** is user-invoked and local. Before writing it, show its contents or categories for review and confirmation. It may contain DVC version/build, Windows/runtime information, relevant dependency names/versions, diagnostic timestamps/reason codes/messages/process outcomes and relevant stream/video-track inventory. Exclude source filenames/full paths, film titles and Windows usernames by default, including identifying values embedded in diagnostic messages, command details or tool output; exclude unrelated media-library information. Never include source media, credentials, access tokens or secrets. Any future identifying-information option must be separate, explicit and visible. The user may manually attach and email the report; DVC never sends email, launches an email client, uploads or otherwise transmits it.
- Application logs have fixed 30-day retention. Failed/interrupted working data and recovery information are retained independently until safely discarded. Queue History retention is configured separately.

## 18. Data layout

Application binaries are in the installation directory. All authoritative writable application data is in `%LOCALAPPDATA%\DolbyVisionConverter`:

```text
%LOCALAPPDATA%\DolbyVisionConverter\
├── Configuration\
│   ├── Settings.json
│   └── UpdateState.json
├── Queue\
│   ├── ActiveQueue.json
│   ├── Checkpoints\
│   └── Backup\
├── Logs\Application\
├── Diagnostics\
└── History\
    ├── ConversionHistory.json
    └── PerformanceHistory.json
```

The user-selected conversion working directory contains film-specific intermediate/temp files only. `Queue History Pending` and checkpoints/recovery metadata remain in persistent Local AppData, independent of the working root. Final `_P8.mkv` files remain alongside source MKVs. Queue History's configured archive can be local or network/NAS; pending records remain local until archive writes are verified. Intermediates referenced by checkpoints remain in the working directory and must be verified together during recovery.

## 19. Configuration backup/export and import

Configuration backup is separate from unstarted Queue Export/Import and Outstanding Work Export for updates.

- Create a portable, compressed `.dvcbackup` archive with a manifest, application version, individual data-schema versions, content inventory and integrity checks.
- Include settings/preferences, dependency path overrides, update preferences, Queue History configuration/retention preferences, Conversion History, Performance History and completed Queue Report records. Large Queue History archives may be backed up separately rather than embedded by default.
- Exclude active/unstarted queue state, unfinished recovery/checkpoints, conversion intermediates, per-film working logs and large diagnostics by default. Never imply that recovery state is portable.
- Restore is prohibited while an active, paused or interrupted/unfinished queue exists.
- Restore preview shows source version, included data, settings changes and path differences. Backup settings take precedence after user confirmation. Paths unavailable on the destination must be flagged and corrected; rediscover dependencies rather than blindly copying machine-specific executable paths.
- Design for cross-PC Windows portability. Validate hardware-dependent settings on destination; constrain VapourSynth threads to its detected logical-processor count (1..detected maximum).
- Merge Conversion History and Performance History with destination records, using stable record IDs for duplicate detection; do not deduplicate by film name alone. Preserve existing records and original timestamps/settings/tool versions; report added, already-present and rejected records. Recalculate derived estimates/statistics as needed.
- Use semantic versioning: major increments indicate incompatible changes; minor increments are backward-compatible feature/schema changes; patch increments are compatible fixes. Keep application version separate from each data-schema version. Older supported backup schemas migrate forward; a backup from a newer incompatible schema is rejected with explanation. Define supported migration window; never silently drop unknown data.
- Before restore, create an automatic complete pre-restore backup of current configuration/history. Validate and apply transactionally; on failure, roll back and retain the original. Successful pre-restore backups remain available for user review/deletion. Never automatically delete the only known-good recovery backup.

## 20. Privacy and resource impact

-   No telemetry, usage tracking, diagnostic uploads, accounts or cloud dependencies.
-   No startup update check, background polling or automatic metadata retrieval. Network access for release information and installer download occurs only after the user's separate explicit actions.
-   Logs/diagnostics local unless user chooses to share.
-   No sharing without explicit user action.
-   No admin privileges for normal operation.
-   No service, auto-start or unnecessary background activity.
-   External tools run as same standard user.

## 21. Shutdown after queue

Options: Never; shut down only if all films succeed; or shut down when the queue reaches a terminal state regardless of individual failures.

- Completed and Already P8 count as successful outcomes for the all-succeed policy.
- Skipped – Unsupported, Skipped – Requirements, Unavailable, Output Collision, Failed and Cancelled do not count as success.
- A paused or interrupted queue, or any queue with work still outstanding, never triggers shutdown under either policy.
- Show selected policy before batch starts.
- After genuine queue completion, child processes exited and reports/history persisted, show a separate always-visible topmost countdown, even if main app is minimised. Default 10 seconds; configurable 10/30/60. User can cancel. If queue is extended or the dialog cannot be shown, do not silently shut down.

## 21A. Conversion Validation and Recovery Validation

There is no general-purpose Full Validation operation for arbitrary Profile 8 files. Profile 8 source inputs are skipped without validation. Validation is performed only to establish the success or recoverability of DVC's own conversion.

**Conversion Validation** runs after normal conversion and before publication/commit. It must not perform a second full video decode. Use metadata/container inspection, source/output comparison, track inventory and output RPU extraction/parsing as technically supported.

Mandatory principles:
- Output is recognised as Profile 8.
- Output RPU is extractable and parses successfully. Missing, corrupt or unexplained discontinuous RPU data is Fail.
- Source/output frame counts must match. Any discrepancy is Fail unless technical research establishes a specific, safe, explicitly approved exception. An unexplained discrepancy is always Fail, even if duration appears unchanged.
- Resolution, frame rate, aspect ratio, bit depth, chroma subsampling and colour characteristics (primaries, transfer, matrix) must be preserved. Unintended crop, resize, frame-rate or colour/HDR changes are Fail.
- All source non-video streams are preserved: every audio and subtitle track, chapters, attachments and relevant container metadata. DVC is a video-only operation and must not filter/select/transform non-video streams. The user may already have prepared the source before DVC receives it; DVC preserves what is present.
- Missing audio/subtitle tracks, chapters or attachments that existed in source are Fail. Changed codec, audio channel layout or subtitle format is Fail. Track order, names, language tags and default/forced flags differing are Warning unless technical evidence shows essential playback behaviour is compromised.
- Bitrate and file size are expected to change and are reporting metrics only; they do not affect validation or create warnings.
- Duration and metadata tolerances, legitimate remux rewrites, exact RPU/frame-count conventions and precise tool commands require Codex technical research and representative testing before implementation.
- Record validation result as Pass, Warning or Fail. Fail prevents publication/acceptance and is not automatically retried when it represents a genuine integrity failure.

**Recovery Validation** is a targeted check used only when DVC recovers an interrupted/uncertain conversion with checkpoint and intermediate state. It establishes whether the existing output/artifacts match the expected conversion state and are safe to accept or reuse. It is not a user-invoked validation service for arbitrary Profile 8 files.

Reuse the source RPU already extracted during conversion where available. Extract and parse RPU from the output MKV. Do not trigger a second full video decode. Codex must verify exact commands/fields, whether RPU extraction scans the complete stream, practical runtime and the correct treatment of RPU/frame-count conventions using representative MEL samples. FEL validation research is deferred until FEL implementation.

## 21B. Agreed output transaction and queue-operational decisions

The following decisions supplement the requirements above and are binding product behavior. They do not settle low-level Windows API/filesystem questions, which remain technical research.

### Output staging and publication

- Ordinary conversion intermediates remain under the configured working root.
- The publishable temporary MKV is written with a unique name in the source directory, on the same volume as the final `_P8.mkv` destination. This avoids cross-volume publication.
- Persist the unique temporary path, intended final path and conversion-attempt identity in the checkpoint before publication.
- Conversion Validation runs against the temporary MKV. A successful result is required before publication.
- Publish by same-directory/same-volume atomic rename with no replacement of an existing destination. Never overwrite. If the destination appears before publication, retain the validated temporary MKV and report Output Collision.
- The final rename and the Completed/checkpoint/history commit are separate operations. A film is not Completed until both have succeeded. Cleanup follows commit.
- The exact Windows API, supported filesystem assumptions, flush/durability guarantees and crash consistency of output/checkpoint/queue/history writes must be researched and tested. If the required atomic no-replace semantics cannot be guaranteed, fail safely; do not silently fall back to cross-volume copy/delete. Include the same-volume temporary MKV and its coexistence with source/intermediate files in per-volume storage estimates and monitoring.

### Recovery after publication interruption

- Recovery must associate candidate files with the interrupted conversion using persisted attempt identity and exact recorded paths. A Profile 8 match alone is insufficient.
- If only the temporary output exists, verify association and Recovery Validate it; if valid, publish without repeating encoding.
- If only the final output exists, verify association and Recovery Validate it; if valid, complete the commit without repeating encoding.
- If both exist, validate the final output first. If it passes, complete the commit and retain the temporary file until the commit is safely recorded; it may then be cleaned up. If the final output fails, preserve both and require investigation.
- If ownership is uncertain, the files differ unexpectedly or validation fails for an unexplained reason, preserve evidence and require user intervention. Never guess, overwrite or silently delete.

### Queue Activity, dependencies and pause/retry behavior

- Profile 8 and requirements-skip decisions are stored in queue-level Activity under `%LOCALAPPDATA%\DolbyVisionConverter` and included in the Queue Report. They do not create per-film conversion logs, Conversion History or Performance History records.
- If a dependency becomes unavailable mid-queue, safely finish or interrupt the active step according to its failure class, then continue analysing subsequent films. Process items whose implemented path remains available; mark items requiring the unavailable path `Skipped – Requirements` and continue. Profile 8 remains skippable without conversion dependencies.
- Before FEL implementation, the Requirements view shows FEL as `Not implemented`, distinct from missing/incompatible dependencies; this state never blocks MEL.
- Pause finishes the current step and its child processes, checkpoints, then pauses before the next step. Display `Pausing after current step`; a long-running step may take considerable time. Terminate remains available as the active-step stop mechanism.
- Before retry, inspect checkpoint and artifacts. Reuse only demonstrably complete/valid outputs; quarantine incomplete/corrupt intermediates and restart only the affected stage. Allow two additional attempts for safely retryable transient failures. Do not automatically retry genuine Conversion Validation integrity failures. If Recovery Validation identifies a corrupt/incomplete intermediate, quarantine and restart that stage; if cause is uncertain, preserve evidence and ask the user.
- Same-session second launch foregrounds the existing instance. A launch from another Windows user/session exits with a generic message and does not signal the first session or expose its data.

## 22. Implementation order and verification

Implementation is staged to deliver a usable MEL application as soon as practical, with FEL deliberately deferred:
1. Define domain-neutral engine contracts and common abstractions (contracts only; no real conversion modules).
2. Build pipeline engine and infrastructure: process runner, logging, checkpoints, recovery, queue orchestration and persistence.
3. Test engine/infrastructure using dummy steps and synthetic processes, including stdout/stderr, exit, cancellation, child coordination, checkpoint races and crash recovery.
4. Implement the complete MEL conversion path against the unchanged PowerShell baseline.
5. Implement MEL Conversion Validation, safe output publication, commit and cleanup.
6. Implement WinForms UI and tray integration to deliver a usable MEL application. FEL is shown as **Not implemented yet / Skipped – Unsupported** until its later implementation.
7. Implement the offline-first application update service: user-invoked release check in App Information, separate explicit installer download, publisher-signature verification, update restrictions and Outstanding Work Export/import. No startup check, background polling, telemetry or automatic diagnostic transmission.
8. Implement FEL conversion modules and processing path.
9. Implement FEL validation and recovery testing against representative sources.

The MEL release must be independently useful and must not wait for FEL. Test MEL parity against PowerShell, Profile 8 short-circuit, queue-only P8 behaviour, output collision/race, source identity mutation, process/checkpoint race, crash/power-loss recovery, per-volume storage interruption, working-root migration, queue editing, update/export preservation and UI responsiveness.

## 23. Technical research and verification for Codex

These are research/implementation questions, not permission to make unsupported assumptions. Codex should investigate, report evidence/recommendations and identify risks before implementation:

1. Exact MEL Conversion Validation and Recovery Validation commands/fields for RPU integrity, container/track inventory and metadata comparison.
2. MEL source/output RPU and video frame-count conventions; verify when exact equality is valid. Any exception to exact frame-count equality requires evidence and explicit approval.
3. Numerical tolerances for duration/metadata and legitimate remux-induced metadata rewrites.
4. Which MEL checks can be performed without a second full video decode; measure RPU extraction/validation overhead on representative MEL sources.
5. Exact Profile 8 inspection command/parser for source classification and existing output collision handling.
6. MEL dependency minimum versions, executable discovery, compatibility evidence and official links. FEL-specific dependencies are researched when FEL implementation begins.
7. Verify FFmpeg/NVENC arguments, tuning mode, CQ and preset against the unchanged PowerShell baseline.
8. Tool-specific transient/permanent/environmental failure classification and contextual retry-delay policy.
9. Audit PowerShell MEL intermediate file lifecycle and run a controlled representative MEL conversion to measure peak additional storage by source/output volume and working volume. Derive per-volume safety margins from measured coexistence and write patterns. Do not invent multipliers from source size. FEL measurement is deferred.
10. Robust staged cross-volume working-directory migration, including staging, verification, commit marker, crash recovery and rollback limitations.
11. Pipeline/step/checkpoint/schema versioning and update export/import compatibility. Never silently reuse incompatible work.
12. Installer technology, update manifest/service, metadata authentication, installer signature and download integrity, timeout/proxy/offline handling.
13. Queue Report fields, archive representation and pending-history retry behaviour.
14. Safe handling when Queue History archive and local pending storage are unavailable/full.
15. Exact retry, CQ and VapourSynth thread bounds; VapourSynth rocker range is 1 through detected logical processor count.
16. Duplicate filesystem identity support across Windows paths, mapped drives/UNC, junctions and symbolic links; machine-wide single-instance enforcement without cross-user data exposure.
17. Versioned `.dvcbackup` schema migration, cross-PC restore, stable history record identifiers, merge semantics and transactional rollback.
18. Define performance-estimate matching/sample thresholds and the exact agreed smoothing equation/example before implementation.
19. Multiple video tracks and multiple Dolby Vision-bearing tracks in a source MKV: verify inventory-tool behavior, technical-property reporting and any future support requirements. The initial-release policy is fixed: any source with more than one video track is `Unavailable` with reason code `MultipleVideoTracksUnsupported`; do not select or convert a track.
20. Verify the expected installer publisher signature and determine manifest trust, signing identity/key management and hosting requirements. Do not treat a checksum alone as authenticity evidence.

## 24. Explicit non-goals

DVC is not intended to be: a media library/catalogue; a general-purpose workflow engine; a cloud service; a telemetry/analytics product; a background Windows service; an automatically installing/updating application; a tool that silently overwrites existing outputs; a tool that silently discards failed/interrupted recovery data; a tool that automatically starts conversions after launch/recovery; a media-track selection/preparation tool; or a general-purpose validator for arbitrary Profile 8 files.

## 21C. Agreed queue-history, update, retry and termination clarifications

The following policies are agreed and refine the earlier queue, update and lifecycle requirements above. Where older wording implies a different storage location or lifecycle, this section takes precedence.

### Pending Queue History durability boundary

- `Queue History Pending` is persistent application data, not part of a disposable per-film working directory. Store it under the DVC Local AppData data area (for example, alongside the authoritative queue/history data), with batch identity and enough metadata to associate it with its batch.
- Per-film cleanup, working-root changes and film-directory deletion must never delete the only unarchived copy of a pending batch report or Activity history.
- Archive persistence remains retryable. Retain the pending copy until the destination archive write has been verified. If both archive and local persistent storage are unavailable/full, warn, preserve what is possible and never silently discard history.
- Pending batch history is not subject to per-film cleanup or ordinary working-directory retention. Its own lifecycle/retention and failure handling must be explicit and auditable.

### Outstanding Work Export and update gate

- Creating an Outstanding Work Export is non-destructive. The original queue, checkpoints, intermediates and recovery data remain authoritative and intact while the export is written and verified.
- Verification must establish that the export is complete/readable and contains the required outstanding item list, original order, source paths and queue settings. A failed or uncertain export blocks update and leaves original data untouched.
- After successful verification, ask the user explicitly to confirm retirement/discard of the local unfinished batch before allowing the update. Do not infer consent from starting or completing the export.
- Only after that confirmation may DVC retire the local unfinished queue/recovery state. Completed-film history and Queue History must already be safely persisted and remain preserved.
- The update gate is clear only when no unfinished queue or local recovery state remains. Declining confirmation leaves the original state available for continued troubleshooting/retry with the current version and blocks update.
- The export is the user's portable handoff for reprocessing outstanding work as fresh work in the new version; it is not a checkpoint/recovery archive and does not promise continuation from intermediate work.

### Retry/correction of terminal items

- The retry action is available for Failed and Unavailable items. It creates a new attempt linked to the original item and batch; it does not reset or overwrite the original record. The user may correct the source path before starting the new attempt.

- `Unavailable` and `Failed` items remain visible in their original batch/report as terminal historical outcomes. Their source path may be corrected and they may be explicitly retried.
- A retry creates a new attempt in a new/current queue context; it must not rewrite the prior terminal outcome or erase its diagnostics. The new attempt references the originating item/batch for traceability.
- Before retry, recheck source availability, the defined source identity (absolute path, size and last-write UTC), dependencies and requirements. Reuse recovery artifacts only when they are demonstrably associated with the same trusted attempt and pass the applicable recovery checks. Otherwise start the retry from the beginning.
- Do not automatically retry terminal `Failed` or `Unavailable` items. Retry is a deliberate user action. Preserve prior diagnostics and record the correction/retry relationship in Queue Activity and the resulting report.

### Termination, interruption and cancellation semantics

- `Interrupted` is the general item outcome for an active conversion deliberately stopped by the user through Terminate, or stopped because the application must preserve an unfinished active attempt. Its checkpoint, intermediates and diagnostics remain available for recovery.
- `Interrupted – Insufficient Storage` remains a more specific environmental interruption outcome where the queue is safely stopped for storage intervention.
- Pause is not an item outcome: the active step finishes, the checkpoint is saved, and the queue remains paused before the next step.
- User cancellation applies to the active film only, not the entire queue. The active item becomes `Cancelled`; the queue then proceeds to the next item. A cancelled item is not offered as resumable work and must not be represented as an interrupted attempt. Retain its final cancellation report, item/queue diagnostics and historical status/reason. Once those records are durably committed, intermediate media files and temporary working data may be deleted.
- Unexpected process/application failure is detected on next launch and reported as an abnormal interruption; preserve recovery state and offer explicit review/resume rather than auto-resuming.

### Profile 8 source-analysis diagnostics

- Profile 8 source classification may invoke `dovi_tool` for the established short-sample extraction and profile inspection. It does not create a per-film conversion log or film working directory.
- Record source-analysis activity, command identity, timing, exit status and relevant stdout/stderr in persistent queue-level Activity. Record failures, malformed/unrecognised output and fail-closed classification decisions there as well.
- Profile 8 classification remains a skip decision; it does not trigger conversion, RPU injection, remuxing, output creation or general-purpose Profile 8 validation.

