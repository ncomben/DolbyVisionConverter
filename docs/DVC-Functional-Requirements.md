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
  Retry delay                                             30 seconds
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

## 8. Storage capacity

### 8.1 Queue estimate

Worst-case required free space:

`Required free space = (2 × sum of queued source MKV sizes) + first film's source size`

-   First film's size becomes a fixed reserve for that queue, even if
    that film is later removed.
-   Show required and available space during queue construction and
    processing.
-   Recalculate when items are added, removed or changed.
-   This is an allowance, not a guarantee.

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
-   Use the fixed first-film-size reserve as the low-space threshold.
-   If breached: do not start another step; request safe stop of active
    writer; allow bounded grace period then force terminate if needed;
    reap all children; save checkpoint/diagnostics; mark **Interrupted
    -- Insufficient Storage**; preserve intermediates; pause remaining
    queue.
-   Do not automatically skip remaining films.
-   Require sufficient space before resume; revalidate interrupted step
    and reuse only trustworthy artifacts.
-   Do not change working root while queue is active or paused.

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
-   Folder selection should allow choosing which discovered files to
    include. Recursive discovery is agreed; exact selection UI remains
    open.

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

-   Two automatic retries after initial attempt, 30 seconds between
    retries by default.
-   Retry count/delay configurable globally.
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

Normal source identity: full path, size, last-modified UTC. Stronger
fingerprint when circumstances warrant; do not routinely hash huge MKVs.

### 11.2 Recovery

-   Starting same conversion with matching checkpoint triggers resume
    behaviour.
-   Validate completed outputs before reuse.
-   Never trust existence or size alone.
-   If process completed but checkpoint commit did not, treat step as
    uncertain and validate output.
-   Settings changes invalidate affected steps and downstream
    dependants; preserve unaffected valid work.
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

Queue and Activity independently collapsible: - Collapsed Queue shows
count/current status. - Collapsed Activity shows latest event. -
Remember expanded/collapsed state during session.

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

## 14. Results and history

Keep distinct: 1. Last queue report. 2. Long-term conversion history. 3.
Performance timing history.

Last queue report: - Retain most recent completed batch until next batch
completes. - Include outcomes, elapsed time and relevant details. -
Replacing report must not delete conversion/performance history.

Conversion history: - Lightweight persistent successful-conversion
records. - Simple chronological list, newest first. - No
search/filtering. - Not a media library.

Results view: - Film/source location, outcome, duration, output
location, validation result. - Failure summary and diagnostics access. -
Retry for failed/skipped items where meaningful.

## 15. Updates

-   Automatically check for new DVC release at startup.
-   Update service unavailable must not block use.
-   No forced or silent installation.
-   Never update while conversion/queue is running.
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
-   Support in-place upgrade preserving settings, queues, checkpoints,
    history and diagnostics.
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

Retention: - Failed/interrupted data retained. - Application logs:
30-day retention proposed, configurable status not yet settled. -
Diagnostic exports in application folder.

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

## 19. Configuration export/import

Export includes settings, queue state/configuration, performance history
and preferences.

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

## 23. Open decisions and verification items

These remain unresolved or need precise definition. Do not silently
treat proposals or mock-up values as settled:

1.  **Full Validation:** exact tests for elementary streams, Dolby
    Vision/RPU integrity, track inventory, dimensions, frame count,
    duration, audio/subtitle/chapter preservation and MKV integrity.
2.  **Fingerprint escalation:** exact conditions for stronger source
    fingerprinting beyond path/size/last-write time.
3.  **Transient error classification:** exact mapping of exit
    codes/error signatures to retryable/permanent.
4.  **Folder selection UI:** recursive discovery is agreed; exact UI for
    selecting/deselecting discovered MKVs remains open. Preselected
    checkboxes were a proposal.
5.  **Queue report:** exact fields and retention format.
6.  **Application log retention:** 30 days proposed; confirm
    configurability.
7.  **Dependency minimum versions and compatibility policy:** establish
    for each tool/path.
8.  **Working-root migration:** exact atomic move strategy, especially
    if retained recovery folders already exist at destination.
9.  **Storage estimate:** 2× total source sizes plus first-film-size
    reserve is agreed; validate against representative peak usage.
10. **Update integrity:** release manifest, installer
    authenticity/signature and download integrity.
11. **Installer technology:** select framework and confirm
    upgrade/uninstall behaviour.
12. **Existing output inspection:** exact command/parsing for output
    profile.
13. **Full Validation UX:** how user launches independent read-only
    validation of existing P8 and where report is stored.
14. **Paused queue editing:** whether users may add films to a safely
    paused queue after non-storage interruption. Working-root changes
    remain prohibited while active/paused.
15. **Failure alert:** exact presentation and dismissal behaviour,
    consistent with no routine notifications.

## 24. Explicit non-goals

DVC is not intended to be: - A media library/catalogue. - A
general-purpose workflow engine. - A cloud service. - A
telemetry/analytics product. - A background Windows service. - An
automatically updating application. - A tool that silently overwrites
existing outputs. - A tool that automatically deletes failed/interrupted
recovery data. - A tool that automatically starts conversions after
launch or recovery.
