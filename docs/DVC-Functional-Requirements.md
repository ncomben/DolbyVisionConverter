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

DVC is a Windows desktop application that converts supported Dolby
Vision Profile 7 MEL and FEL MKV sources into Profile 8 output. Profile
8 sources are recognised and skipped.

Principles: - Modular, maintainable, reliable for long-running
conversions and recoverable after interruption. - Quiet during normal
operation; important failures must be clearly surfaced. - Private and
low-impact, with no telemetry or unnecessary background activity. - Runs
as a standard Windows user. - Distributed through a conventional Windows
installer. - Existing PowerShell conversion script remains unchanged and
is the behavioural reference until parity is demonstrated on
representative MEL and FEL conversions. - Document deviations from the
PowerShell behaviour. - Complete and review requirements before
implementation. Ask Codex to audit requirements/design for gaps before
coding; the audit must not implement anything.

## 2. Source profiles and conversion behaviour

### 2.1 Profile 7 MEL/FEL

-   Profile 7 MEL follows the MEL conversion path.
-   Profile 7 FEL follows the FEL conversion path.
-   Both produce Profile 8.
-   The pipeline engine is domain-neutral: it orchestrates generic steps
    and selected implementations; Dolby Vision-specific behaviour
    belongs in modules/implementations.

### 2.2 Profile 8

Profile 8 is the target format, not an input conversion mode. When
identified: - Mark **Already P8** / **Skipped**. - Do not encode,
extract conversion intermediates, inject RPU, remux or modify the
source. - Do not create a conversion working directory or output. -
Continue to the next queue item. - This applies regardless of installed
tools. - Full Validation is a separate, explicitly requested, read-only
operation. - Profile identification alone does not prove file validity.

### 2.3 Output

-   Final output sits alongside the source.
-   Name: `<source basename>_P8.mkv`, matching the existing PowerShell
    pattern.
-   Intermediates and working data live under the configured working
    root.
-   Never modify or delete the source.

### 2.4 Existing output collision

If the expected `_P8.mkv` already exists: - Inspect its Dolby Vision
profile using the same profile-detection principle as source analysis. -
If Profile 8, treat as already converted; do not overwrite. - If not
Profile 8, or detection fails/is inconclusive, stop and report the
collision. - Never automatically overwrite an existing output. - Profile
8 detection does not replace Full Validation.

## 3. Source analysis

Source analysis is lightweight classification, not Full Validation.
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

Also: - Preserve regex behaviour initially. - Record dovi_tool
version. - Test recognised formats, malformed/unexpected output and
command failures. - Full RPU and HEVC extraction only after positive
Profile 7 MEL/FEL identification. - Verify the supported dovi_tool
build's version-report mechanism during implementation. - Source
analysis does not prove the entire source is valid.

## 4. Application readiness and dependencies

### 4.1 Readiness lifecycle

-   Run readiness checks automatically at application startup.
-   Recheck dependencies immediately before starting a queue and before
    resuming a paused queue. If a dependency version changed but remains
    compatible, notify the user without requiring confirmation. If it
    is no longer compatible, block only the affected MEL/FEL path.
-   Conversion/queue creation is enabled only when at least one
    conversion path is ready.
-   Show a requirements overlay with details and remediation
    instructions if something is missing/incompatible.
-   Provide **Re-check Requirements** to rerun all checks.
-   Cache successful readiness for the current application session; do
    not repeat checks before every film or queue.
-   A new app launch checks again.
-   After an application update, check again on next launch.
-   External tool changes while DVC is closed are detected at next
    startup.
-   Update-service unavailability must not block startup; dependency
    checks are local.

### 4.2 Requirements overlay

Each dependency row shows: - Tool icon/logo where available, otherwise
consistent DVC category icon. - Name and functional category
(e.g. DEMUX, SCAN, RPU, ENCODE, FEL PROCESSING, MUX). - Brief purpose. -
Detected installation status and version. - Minimum required version. -
Official download/author website link. - Separate MEL and FEL status
columns.

Use: - Tick: installed, executable and compatible for that path. - Red
cross: required but missing, incompatible or unable to execute. -
Neutral dash: not required for that path.

Provide small information popups/tooltips explaining MEL (Minimum
Enhancement Layer) and FEL (Full Enhancement Layer).

### 4.3 MEL/FEL readiness rules

-   Evaluate requirements separately for MEL and FEL.
-   Shared dependency failures can affect both.
-   MEL-only installations can process MEL; FEL-capable installations
    can process both if all relevant requirements pass.
-   DVC is ready to queue if at least one path is fully supported.
-   Users can add films without knowing their profile; profile is
    identified when processed.
-   Profile 7 MEL proceeds only if MEL requirements pass.
-   Profile 7 FEL proceeds only if FEL requirements pass.
-   If the relevant path is unavailable, skip that film with an
    explanatory Activity warning; record missing dependency details for
    later retry. Status: **Skipped -- Requirements**, not a source
    conversion failure. Continue queue.
-   Profile 8 is always skipped as Already P8, regardless of dependency
    readiness.

### 4.4 Dependencies and version policy

Dependencies include: - dovi_tool - FFmpeg and FFprobe - VapourSynth and
VSPipe - FelBaker - MKVToolNix / mkvmerge

Exact executable locations, minimum versions and official URLs must be
established. Do not treat illustrative UI versions/statuses as actual.

Distinguish supported versions, newer untested versions (warn unless
unsafe), older/incompatible versions (block affected path where
correctness is at risk), and missing/non-executable tools. Record
detected paths and versions. DVC does not install or automatically
update third-party tools.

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

  Setting                                                    Default
  --------------------- --------------------------------------------
  NVENC CQ                                                        22
  NVENC preset                                                    P7
  VapourSynth threads     Detected logical CPU count at first launch
  Automatic retries                            2 additional attempts
  Shutdown countdown                                      10 seconds
  Working root                `<installation directory>\\Conversion`

-   Detect logical CPU count at first launch; persist it as the initial
    setting rather than silently recalculating every run. User can
    change it.
-   Settings changes affecting pipeline outputs invalidate affected
    stages and downstream dependants during recovery; unaffected valid
    stages may be reused.
-   Settings are available while building a queue, but inaccessible
    during processing, including between films.
-   Settings return when queue finishes or is safely terminated and app
    returns idle.

## 7. Working storage

### 7.1 Installation and working root

-   Default working root is a `Conversion` subfolder under installation
    directory, e.g. `C:\\Apps\\DolbyVisionConverter\\Conversion`.
-   User can choose another working root.
-   Installation and working root may be on different drives.
-   Ensure locations are writable by a standard user; avoid a protected
    default such as Program Files if it prevents ordinary writes.

### 7.2 Film working directories

Each film has an isolated subdirectory beneath the configured working
root containing: - Checkpoint. - Per-film conversion log. - All
conversion intermediates and temporary recovery artifacts.

Final MKV remains beside source.

### 7.3 Cleanup

After successful conversion, final checks and output acceptance: -
Delete entire film working directory, including intermediates,
checkpoint and per-film log. - Never delete source or final output. -
Report cleanup failure distinctly.

Failed, cancelled or interrupted work retains necessary files,
checkpoints and diagnostics. Profile 8 creates no conversion working
directory.

### 7.4 Changing working root

-   Only allowed while constructing a queue, before processing starts.
-   Not allowed while queue is running or paused.
-   Select new root; verify access/capacity; create standard
    `Conversion` subfolder and film directories for all films in queue
    so far.
-   Update queued items to new root.
-   Remove corresponding old directories only if they are disposable,
    unstarted work.
-   Preserve failed/interrupted retained data; prefer moving it to new
    root.
-   If required move fails, abort root change and leave original
    arrangement intact.
-   Treat migration transactionally: do not commit queue path changes
    until directories are ready and retained data safely moved.
-   Never silently abandon old recovery folders.
-   Before moving anything, scan the destination for all potential
    folder/file collisions and present a report for user resolution.
-   Require user intervention for every potential collision. DVC must
    not automatically overwrite, merge, reuse or rename destination
    content. The user may choose a different destination folder, choose
    another working-root location, or cancel the migration.
-   Revalidate the destination immediately before migration. Do not
    commit queue path changes until all required operations succeed.
-   If migration fails, preserve the original arrangement and all
    recovery data; report any rollback/cleanup issue explicitly.

## 8. Storage capacity

### 8.1 Queue estimate

Initial planning estimate:

-   Initial estimate: `Required free space = (2 × sum of queued source
    MKV sizes) + first film's source size`.
-   The formula is an internal implementation policy, centralised and
    easy to adjust in source code. It is not a user-configurable setting.
-   Recalculate the estimate as the queue changes and reduce the
    remaining allowance as each film completes successfully. The
    treatment of the initial first-film reserve must be consistent with
    the remaining unprocessed queue; do not retain a reserve for a film
    that has already completed.
-   Show required and available space during queue construction and
    processing.
-   This is a conservative planning allowance, not a guarantee. Actual
    free-space monitoring and safe interruption remain mandatory.

### 8.2 Insufficient space when adding

-   Cancel proposed addition entirely; never partially add a folder
    batch.
-   Prompt with required space, available space and shortfall.
-   Offer:
    1.  Change Conversion folder to another location (only before
        processing); check capacity for existing queue plus proposed
        additions, create standard directory structure and safely
        migrate/retain data.
    2.  Cancel addition and return to queue to adjust it.
-   No working-root change while queue runs.

### 8.3 Insufficient space during processing

-   Monitor free space periodically (approximately every 15 seconds
    proposed) and before major file-producing operations.
-   Use the current calculated safety allowance as the low-space
    threshold; the calculation is centralised source-code policy.
-   If breached: do not start another step; request safe stop of active
    writer; allow bounded grace period then force terminate if needed;
    reap all children; save checkpoint/diagnostics; mark **Interrupted
    -- Insufficient Storage**; preserve intermediates; pause remaining
    queue.
-   Do not automatically skip remaining films.
-   Require sufficient space before resume; revalidate interrupted step
    and reuse only trustworthy artifacts.
-   Do not change working root while queue is active or paused.
-   If a required working/output drive disconnects, safely stop affected
    processes, preserve valid checkpoints and work, and pause the queue.
    Monitor for availability but never resume automatically; require an
    explicit user Resume action and revalidate sources/artifacts first.
-   Queue History storage failure is non-fatal to conversion: warn,
    retain the report safely and retry persistence when available.

## 9. Queue management

### 9.1 Adding

-   One Add/Convert action; selected items determine files/folders.
-   Add individual MKVs or recursively scan selected folders, including
    children.
-   One MKV: add immediately.
-   Multiple MKVs: show count and ask confirmation; cancellation leaves
    queue unchanged.
-   User can add repeatedly.
-   Reject duplicate source paths within active queue.
-   Folder selection uses an expandable/collapsible folder tree.
-   Root checkbox selects/deselects all eligible descendants; folder
    checkbox selects/deselects eligible descendants; individual MKV
    checkboxes control individual files. Parent checkboxes show checked,
    unchecked or indeterminate state.
-   All eligible MKVs are selected initially. Expanding/collapsing does
    not change selection.
-   Files already queued remain visible, marked Already queued, with a
    disabled checkbox. They count as discovered but not eligible to add.
-   Root/folder selection controls operate only on eligible files.
-   Scan summary reports discovered MKVs, eligible files, already queued
    files, unsupported file types and inaccessible files/folders.
-   Scanning does not assess Dolby Vision profile or dependency
    readiness; those are processing-time decisions.

### 9.2 Editing and order

  Action                  Before start   While running
  ----------------------- -------------- ---------------
  Add files/folders       Yes            Yes
  Remove pending item     Yes            Yes
  Change pending source   Yes            Yes
  Reorder                 No             No
  Reset                   Yes            No
  Modify active item      N/A            No
  Change working root     Yes            No
  Change settings         Yes            No

-   Folder selection order defaults alphabetical; queue processes
    displayed order.
-   New items append to end.
-   Pending items can be removed without confirmation or
    changed/corrected.
-   Active item is locked.
-   Reset appears when an unstarted queue has at least one item;
    disappears when processing starts; never affects active/pending
    running queue.
-   Convert button changes to **Add More** while queue runs.
-   New selections append to running queue after multi-file
    confirmation.

### 9.3 Starting

-   One item: **Start Conversion**.
-   Two or more: **Start Queue**.
-   Start opens 10-second countdown overlay titled **Starting
    Conversion** or **Starting Queue**.
-   Bold 10, 9, 8 ... 1 in same position, Stop button underneath.
-   Fade main window behind overlay.
-   Disable all other UI, buttons, controls and keyboard input; only
    Stop remains interactive.
-   Stop immediately dismisses overlay and restores control.
-   On expiry, dismiss overlay and begin processing.
-   No external processes or partial conversion outputs before expiry.
-   Countdown must not block UI.

## 10. Processing, outcomes, retries and controls

### 10.1 Processing

-   Sequential queue to avoid GPU contention.
-   Independent checkpoint per film.
-   Persistent queue; can append films while running.
-   Active film cannot be removed or changed.

Statuses include Pending, Analysing, Converting, Completed, Already P8,
Failed, Cancelled, Skipped, Skipped -- Requirements, Interrupted --
Insufficient Storage.

### 10.2 Successful transition

On success: 1. Complete final validation. 2. Accept output. 3. Record
timings and success. 4. Clean film working directory. 5. Mark Completed.
6. Update Activity and estimate. 7. Automatically start next pending
film.

Already P8 is marked Already P8 / Skipped with no conversion work, then
queue continues.

Missing path-specific requirements produces Skipped -- Requirements,
records missing dependencies and continues.

### 10.3 Retry

-   Two automatic retries after the initial attempt by default.
-   Retry count is a global setting; default is two additional attempts.
-   Retry delay is not a user setting. It is an internal, centralised,
    context-sensitive policy. The delay may vary by failure type and
    attempt; Codex should recommend an appropriate strategy, including
    backoff where justified.
-   Retry transient problems such as temporary network interruption,
    file locks and temporary access failures.
-   Do not retry permanent errors such as invalid source, unsupported
    profile, missing tools or validation failure due to bad output.
-   After retries exhausted, mark Failed and continue.
-   Failed items do not stop queue unless user terminates/cancels.
-   Preserve attempt diagnostics even if later retry succeeds.
-   Manual retry from Results.
-   Retry rechecks source and requirements, validates/reuses trustworthy
    completed work, and retains prior diagnostics.
-   Missing source at its turn is an input/access failure; allow path
    correction and retry.

### 10.4 Pause and terminate

Pause: - Finish current step, save checkpoint, do not start next. - If
between steps, pause immediately.

Terminate: - Confirmation required. - Dialog shows current film, step,
elapsed and estimated remaining time where known. - Graceful stop where
possible, bounded wait, forced termination if necessary. - Reap child
processes, save recovery information, preserve work and diagnostics,
leave queue resumable. - Never mark partial output complete. - App must
not exit until child processes are reaped and state saved.

## 11. Recovery and persistence

### 11.1 Checkpoints

Persist atomically: - Schema/pipeline versions. - Source identity. -
Settings and relevant module/tool versions. - Step state. -
Commands/arguments. - Input/output identities. - Validation
level/results. - Failure/interruption details. - Timestamps.

Normal source identity: full path, size and last-modified UTC. All
three must match; no stronger fingerprinting or routine hashing.

### 11.2 Recovery

-   Starting the same conversion with a matching checkpoint triggers
    recovery/resume behaviour.
-   Source identity is exactly: full path, file size and last-modified
    timestamp in UTC. All three must match. If any differs, prior work
    must not be reused; require a fresh conversion from the beginning.
-   Do not routinely hash very large source MKVs or escalate to stronger
    fingerprinting. No stronger fingerprinting is currently required.
-   Validate completed outputs before reuse; never trust existence or
    size alone.
-   If a process completed but its checkpoint commit did not, treat the
    step as uncertain and validate its output.
-   Settings changes invalidate affected steps and downstream
    dependants; preserve unaffected valid work only when compatibility
    is positively established.
-   Missing/corrupt checkpoint: report and offer safe recovery or fresh
    start; never guess.
-   Corrupt active queue: try last known-good backup; do not silently
    start fresh.
-   Atomic queue write via temp, flush, replace, with backup.
-   Save queue on every meaningful change.

### 11.3 Unexpected shutdown

-   No auto-start with Windows; no startup task/service.
-   Next manual launch detects crash/power-loss abnormal termination.
-   Show polite recovery reminder with completed, failed, interrupted
    and pending counts plus interrupted step.
-   Offer Review and resume, Remind me later, Discard unfinished batch
    (confirmation).
-   Never resume automatically.
-   Intentional pause/termination restores paused/stopped state, not
    abnormal warning.

### 11.4 Single instance

Launching another instance brings the existing window forward.

## 12. Progress and performance estimates

### 12.1 Current progress

Show film, step number/total, step elapsed time, estimated total and
remaining time where known. - Estimated progress = elapsed / estimated
duration. - If FFmpeg frame progress is available, use it as primary;
historical estimate secondary. - Clearly label estimates. - No history:
elapsed time and indeterminate progress, no invented ETA.

### 12.2 Queue duration

-   Estimate total queue duration before start and during processing.
-   Include active remaining time and all pending films.
-   Update when films are added/removed/changed.
-   Recalculate asynchronously without blocking UI.
-   Keep old estimate visible with **Recalculating...** while
    recalculating.
-   Discard stale calculations if queue changes again.
-   If a film lacks history, mark total provisional/incomplete rather
    than inventing an ETA.

### 12.3 Performance history

-   Store successful completed step timings only;
    failures/cancellations/interruption do not affect averages.
-   Group by film duration, MEL/FEL, resolution, step, CQ, NVENC preset,
    VapourSynth threads, GPU model and material app/module/tool
    versions.
-   Maximum 10 observations per category using agreed smoothing:
    -   At 10 observations, replace oldest with average of previous 10.
    -   Keep remaining nine and append new result.
    -   This is smoothed cumulative-average sampling, not strict rolling
        average.
-   Separate from queue/checkpoint and not a processed-file database.

## 13. Main application experience

### 13.1 One-screen layout

No tabbed application. Main screen includes Queue, current
conversion/progress, Activity, controls, Settings, Results, readiness
status and update notification.

The Queue is part of the main window and can be collapsed; when
collapsed it shows queue count and current status. Activity is a
separate, movable modeless window, not a collapsible main-window panel.
It appears when a film begins processing and shows that film's events
in reverse chronological order, with the active event at the top.
Closing it hides it without affecting processing; the active queue
item's Activity View control reopens it. It reappears for the next film
at the remembered position. When a film finishes, its live Activity
window closes. Historical Activity for a processed film opens in the
same layout as a modal overlay over the main window. Activity history is
retained in Queue History.

### 13.2 Quiet operation and status

-   Past Activity events monochrome.
-   Current operation highlighted with pipeline-step colour.
-   White = idle/finished; red = alert/failure; active step = its
    colour; paused = muted current-step colour.
-   No Windows notifications/popups/sounds for normal activity or
    completion.
-   Important failure when a film cannot be processed generates a
    prominent alert, including while minimised.
-   No repeated routine step notifications.
-   Text accompanies colour; never rely on colour alone.

### 13.3 Tray

-   Same status colour as main window.
-   Simple icon recognisable at small sizes.
-   Single-click and double-click restore main window.
-   Right-click quick menu: Open, Pause/Resume, Terminate, Re-check
    Requirements when appropriate, Settings when available, Exit when
    safe.
-   Tooltip: film, step number/total, estimated progress and queue
    position.
-   No flashing/attention animation during normal operation.

### 13.4 Window and shortcuts

-   Idle X closes normally.
-   Unstarted queue: X confirms before discarding.
-   Countdown: must Stop first; underlying close disabled.
-   Processing: X minimises to tray.
-   Use explicit Terminate to stop processing.
-   `Ctrl+A`: Add files/folders.
-   `Ctrl+,`: Settings.
-   `Esc`: close expanded panel or dismiss non-critical overlay.
-   Pause/Terminate are explicit controls, not keyboard shortcuts.
-   During countdown all underlying input is disabled.
-   Single-instance app.

### 13.5 Display and theme

-   Windows scaling 100--200% and beyond.
-   Resizable; remember window size/position; minimum usable dimensions.
-   Keyboard navigation and visible focus.
-   Light theme default.
-   Small star-style icon in Settings switches Light/Dark immediately.
-   Persist theme; apply across main window, overlays, dialogs, Activity
    and tray menus.
-   Maintain contrast/status colours in both themes.

### 13.6 Identity

-   Full name: Dolby Vision Converter.
-   Short name: DVC for compact areas.
-   Icon concept: stylised optical disc with DVC lettering; simplified
    for tray.

## 14. Results, reports and history

The Results view contains three distinct areas: Last Queue Report,
Conversion History and Performance History.

Last Queue Report contains all outcomes from the most recently completed
queue run, including completed, failed, skipped, cancelled and
interrupted films. It remains available until a subsequent queue run
completes.

Conversion History contains lightweight records of successful
conversions, newest first. It is not a media library and has no search or
filter requirement. Records include source profile, date, source/output
sizes, reduction, duration, validation result (including warnings),
processing settings, successful pipeline step timings and relevant
external tool versions. It remains available after temporary working
data is cleaned up.

Performance History stores successful step timings only and supports
future estimates. Failed, cancelled and interrupted timings do not
contribute.

### 14.1 Queue History

Queue History is separate from the lightweight Conversion and
Performance History. It stores complete batch reports and full per-film
Activity history, including outcomes, validation details, warnings,
timings, relevant settings, tool versions and diagnostics needed for
later analysis. It does not retain large video intermediates or
conversion temporary files.

Retention is user-configurable with two modes: retain all history, or
retain the last X complete queue batches. The default is the last 3
batches. Retention applies to whole batches, not individual films. The
current or unfinished batch must never be deleted by retention cleanup,
even if this temporarily exceeds the configured limit.

Queue History has a separate folder and a configurable location,
including a secondary drive or network-accessible storage. Check write
access and report unavailability. If the Queue History destination is
unavailable, conversion and recovery must not be jeopardised; retain the
report safely and retry persistence when possible, with a visible
warning. History location migration must be collision-aware and
transactional.

### 14.2 Export

Initial export formats (designed to remain extensible in future
versions):
- Queue Report: HTML and CSV.
- Conversion History: CSV.
- Performance History: CSV.

Export is user-initiated. Report generation must not be tightly coupled
to a single output format.

### 14.3 Queue export/import

This is separate from general configuration backup/import. It supports
only a queue that has not started. Export contains source paths, queue
order and relevant queue settings. It excludes checkpoints, conversion
intermediates, per-film logs and recovery state. Import previews the
queue and rechecks source availability and dependencies. Paused or
interrupted queues are not eligible; their recovery cannot be migrated
through this facility.

## 15. Updates

-   Automatically check for new DVC release at startup.
-   Update service unavailable must not block use.
-   No forced or silent installation.
-   An application update must never be installed/applied while a queue
    is in progress, including safely paused or interrupted work.
-   Updates may be downloaded in advance; installation is deferred until
    the queue is finished or safely terminated.
-   Do not promise cross-version migration of unfinished checkpoints.
-   Provide a separate unprocessed-queue export/import facility as a
    way to move work to a newer DVC version. It is only for queues that
    have not started; it includes source paths, order and relevant queue
    settings, but excludes checkpoints, intermediates and recovery data.
    Import rechecks source availability and dependencies.
-   New version appears as a small one-line extension at bottom of main
    window, collapsed by default.
-   Clicking expands inline; shows installed/latest version, release
    date, release notes and Download Installer.
-   Clicking again collapses.
-   Download does not close app; user decides when to close and run
    installer.
-   Old version repeats collapsed notification on subsequent launches.
-   Banner disappears once updated; expanded panel pushes content, does
    not obscure it.
-   Support in-place upgrade preserving settings, completed history,
    Queue History and diagnostics. Do not install while a queue is in
    progress, including paused/interrupted work.
-   Do not promise cross-version migration of unfinished checkpoints.
    Codex must define pipeline/step/checkpoint versioning and safe
    compatibility rules; never silently reuse incompatible work.
-   A separate unprocessed-queue export/import facility supports only
    queues that have not started. It includes source paths, queue order
    and relevant queue settings, but excludes checkpoints, intermediates,
    per-film logs and recovery state. Import previews the queue and
    rechecks source availability and dependencies. Paused/interrupted
    queues are not eligible.
-   Readiness checks again after update on next launch.
-   If preservation cannot be guaranteed, refuse upgrade.

## 16. Installer and third-party tools

-   Conventional Windows installer/uninstaller.
-   Default `C:\\Apps\\DolbyVisionConverter`, user-selectable.
-   Start Menu shortcut by default; optional desktop shortcut.
-   No Windows auto-start, service or scheduled task.
-   Standard user for normal operation; installer may elevate only if
    selected location requires it.
-   Installer checks ordinary-user write access.
-   Uninstaller preserves user data by default and asks before deleting
    queue/checkpoints/history/logs/diagnostics.
-   In-place upgrades preserve user data.
-   Third-party tools installed independently; DVC detects/reports, does
    not bundle or automatically update them.

## 17. Logging and diagnostics

Application logs: - Persistent timestamped logs for startup, readiness,
settings, queue, errors, versions. - Stored in application folder.

Per-film logs: - Stored in film working directory. - Record steps,
times, commands, working dirs, exit codes, validation and recovery
decisions. - Capture stdout/stderr. - Deleted on successful cleanup;
retained on failure/interruption.

User-facing errors: - Concise understandable messages, not raw tool
output. - Access to detailed diagnostics. - Important failure alert even
minimised; normal completion remains quiet.

Diagnostic export: - User-initiated ZIP of relevant logs, app details,
tool versions/config and errors. - Exclude huge intermediates by
default. - User chooses whether to share.

Retention: - Failed/interrupted working data and diagnostics are
retained independently until safely discarded by the user. - Application
logs have fixed 30-day retention; this is not configurable. - Queue
History retention is configured separately. - Diagnostic exports are
created only at the user's request.

## 18. Data layout

Proposed structure:

``` text
DolbyVisionConverter\\
├── DolbyVisionConverter.exe
├── Configuration\\
│   ├── Settings.json
│   └── UpdateState.json
├── Logs\\Application\\
├── Diagnostics\\
├── Queue\\
│   ├── ActiveQueue.json
│   └── Backup\\
├── History\\
│   └── Performance.json
└── Conversion\\
    └── Film Name\\
        ├── Checkpoint.json
        ├── Conversion.log
        └── Intermediates...
```

Settings, application logs, queue/recovery state, performance history,
update info and diagnostic exports live in installation folder. Film
checkpoints/logs/intermediates live under configured working root. Final
MKV beside source. Copying app folder should preserve local app data
where permissions and external tool paths permit.

## 19. Configuration backup/export and import

This is a general configuration backup facility, separate from the
unprocessed Queue Export/Import facility in Section 14.3.

Export includes settings, preferences and performance history. It may
include queue configuration/state only where doing so does not imply
portable recovery checkpoints; unfinished recovery data is excluded.

Exclude by default conversion intermediates, per-film checkpoints/logs
and large diagnostics.

Import: - Preview summary. - Require confirmation. - Back up current
data before overwrite. - Validate settings/versions. - Never silently
replace active queue or unfinished recovery.

## 20. Privacy and resource impact

-   No telemetry, usage tracking, accounts or cloud dependencies.
-   Network only for update checks and user-initiated downloads.
-   Logs/diagnostics local unless user chooses to share.
-   No sharing without explicit user action.
-   No admin privileges for normal operation.
-   No service, auto-start or unnecessary background activity.
-   External tools run as same standard user.

## 21. Shutdown after queue

Options: - Never. - Shut down after all films succeed. - Shut down when
queue finishes regardless of failures.

Show selected policy before batch starts.

When queue genuinely completes, all child processes have exited,
cleanup/reporting complete: - Show separate always-visible topmost
countdown, even if main app minimised. - Default 10 seconds;
configurable 10/30/60. - User can cancel. - Cancel leaves app open and
completed report intact. - If queue is extended while shutdown pending,
cancel/avoid shutdown. - If dialog cannot be shown, do not silently shut
down. - DVC controls its own countdown/cancellation rather than relying
on standard Windows dialog.

## 21A. Full Validation policy

Normal Full Validation is designed to balance assurance against added
runtime. It must not perform a second full video decode.

Mandatory normal checks should use inexpensive metadata/container
inspection wherever possible: resolution, frame rate, aspect ratio,
bit depth, chroma subsampling, colour primaries/transfer/matrix, duration
(with technically justified tolerance), stream inventory and relevant
container metadata. Compare source and output track-by-track, including
audio, subtitles, chapters, attachments, names, languages, order and
flags wherever technically possible. Critical loss/corruption is Fail;
non-critical metadata discrepancies may be Warning.

Dolby Vision validation includes extracting the RPU from the completed
output MKV and parsing it. Reuse the source RPU already extracted during
conversion rather than extracting it again. Compare source and output
RPU frame counts and establish expected coverage. Record validation
runtime separately. Missing, incomplete or invalid RPU data is Fail.
Classify anomalies using Pass/Warning/Fail according to severity;
not every irregularity is automatically critical. Establish actual
`dovi_tool` diagnostics and frame-count conventions through testing.

Use existing reliable frame counts where available; do not trigger an
expensive full-stream scan solely to count video frames. No full video
decode in normal validation. A full decode may be considered a separate
optional diagnostic operation, not part of the happy path. Numerical
tolerances and precise commands are Codex research items.

## 22. Implementation order and verification

Before real conversion modules: 1. Common pipeline stages/abstractions.
2. Engine, process runner, checkpoint/recovery with dummy steps and
synthetic processes. 3. Test stdout/stderr, process exit, cancellation
and child coordination. 4. MEL path. 5. FEL path. 6. Finalization/output
validation. 7. Recovery and Full Validation. 8. WinForms/tray UI last.

Test representative MEL/FEL parity against PowerShell, Profile 8
short-circuit, output collision, source parsing/fail-closed,
process/checkpoint race, crash/power-loss recovery, storage
interruption, working-root migration, readiness combinations, queue
editing/rolling additions, update/installer preservation, and UI
responsiveness during estimate recalculation.

## 23. Technical research and verification for Codex

The following are deliberate research/implementation questions, not
permission to make unsupported assumptions. Codex should investigate,
report evidence and recommendations, and identify risks before any
implementation begins:

1. Exact Full Validation commands and fields for RPU integrity,
   container/track inventory and metadata comparisons.
2. Reliable source/output RPU and video frame-count conventions for MEL
   and FEL; establish whether exact matching is valid before enforcing
   it as a hard failure.
3. Numerical tolerances for duration and metadata comparisons.
4. Which checks can be performed from existing metadata without a full
   video decode. Normal Full Validation must not decode the film again.
5. Exact Profile 8 inspection command/parser for existing outputs.
6. Exact minimum supported versions, executable discovery and official
   download links for dovi_tool, FFmpeg/FFprobe, VapourSynth/VSPipe,
   FelBaker and MKVToolNix/mkvmerge.
7. Verify FFmpeg/NVENC arguments, tuning mode, CQ and preset behaviour
   against the unchanged PowerShell baseline.
8. Tool-specific transient/permanent failure classification and safe
   contextual retry-delay policy.
9. Validate the initial storage allowance against actual peak pipeline
   usage. The formula is centralised source-code policy, not a setting.
10. Robust transactional migration of working folders and Queue
    History, including preflight collision detection, user resolution,
    recheck before move, no automatic overwrite/merge/reuse/rename, and
    rollback/preservation on failure.
11. Pipeline, step, checkpoint and schema versioning. Never silently
    reuse work whose compatibility cannot be established. Application
    updates are not installed while a queue is in progress.
12. Installer technology, release manifest, installer authenticity,
    signature and download integrity.
13. Detailed Queue Report fields and retention representation.
14. Full Validation user experience for independently validating an
    existing P8 file and storing its report.
15. Safe behaviour when Queue History storage is unavailable and when
    a storage device disconnects during conversion.
16. Exact retry, CQ and VapourSynth thread numeric bounds; recommend
    technically justified limits rather than inventing arbitrary ones.

## 24. Explicit non-goals

DVC is not intended to be: - A media library/catalogue. - A
general-purpose workflow engine. - A cloud service. - A
telemetry/analytics product. - A background Windows service. - An
automatically updating application. - A tool that silently overwrites
existing outputs. - A tool that automatically deletes failed/interrupted
recovery data. - A tool that automatically starts conversions after
launch or recovery.
