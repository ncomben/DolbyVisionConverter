# Repository instructions for Codex

## Purpose and authority of project documents

Build DVC, a Windows desktop application that converts supported Dolby Vision Profile 7 MKV sources to Profile 8. The first usable release supports Profile 7 MEL. Profile 7 FEL is deliberately deferred until the WinForms UI and application update mechanism are operational. Profile 8 sources are recognised and skipped, except for targeted recovery of DVC's own interrupted conversion.

Read this file and the relevant project documents before making changes. The README describes project scope and status; the Functional Requirements define agreed product behaviour; Architecture and the technical design define system structure; the pipeline documentation and the current `convert-dv.ps1` define the observed conversion workflow. This file sets Codex's working rules and does not silently override those documents. If documents conflict, a requirement is ambiguous, or an implementation decision is missing, identify the conflict and ask for resolution rather than inventing a policy.

## Working rules

1. Preserve the agreed requirements and proven behaviour. The existing `convert-dv.ps1` is the behavioural reference for exact commands, arguments, ordering, outputs and cleanup during the initial MEL implementation. Assess FEL parity when FEL is implemented.
2. Inspect the actual script and relevant repository files before documenting or porting a step. Do not infer command details from old notes or assumptions.
3. Keep changes small, reviewable and traceable to requirements. Explain affected modules, tests and recovery implications.
4. Protect expensive work and user data. Do not delete useful intermediates, overwrite outputs, discard recovery state or restart expensive encoding without a requirement-based reason and clear explanation.
5. Never claim a build, test, conversion, audit or validation succeeded unless it was actually run and observed. Distinguish verified facts, assumptions and proposed design.
6. Do not implement during a task that asks only for review, audit or requirements analysis. Report findings and wait for authorisation.
7. Keep machine-specific paths, credentials and secrets out of source control. Tool paths and hardware-dependent settings must be configurable or detected.
8. Do not add unsupported capabilities by implication. HDR10+ support is not established by the current MEL/FEL-to-P8 pipeline and must be specified separately before being treated as supported.

## Agreed architecture and separation of concerns

- Windows desktop application in C#/.NET 10, initially using Windows Forms.
- A reusable, domain-neutral pipeline orchestration engine. Dolby Vision-specific behaviour belongs in modules and pipeline configuration, not the engine.
- Standardised step modules use shared infrastructure for process execution, logging, checkpointing, file management, configuration and progress.
- Pipeline definition is separate from module implementation. Use statically compiled modules initially; do not introduce dynamic loading without a demonstrated need.
- Sequential queue processing by default; parallelism only where justified and explicitly designed.
- The engine must operate independently of the UI. Minimising, hiding or closing the main window to the tray must not interrupt work.
- Persistent timestamped application, queue and per-film logs, including external-process output, subject to the retention rules in the Functional Requirements.
- Checkpointing and recovery are core engine capabilities, not optional later additions.
- Prevent system sleep during active conversion while allowing displays to turn off.

## Scope and profile behaviour

- Profile 7 MEL is the first supported conversion path and targets Profile 8.
- Profile 7 FEL is planned, not initially supported. Until implemented, report FEL as `Skipped – Unsupported` / `Not implemented yet`; do not misreport it as a missing-dependency failure.
- Profile 8 is the target format. A Profile 8 source is marked `Already P8` / skipped. Do not encode, extract conversion intermediates, inject RPU, remux, modify or validate it; do not create a conversion working directory, output, per-film conversion log, Conversion History entry or Performance History measurement. Include the outcome in the Queue Report and relevant queue Activity, then continue.
- A queue containing only Profile 8 items is valid and completes normally without conversion work.
- The sole Profile 8 exception is targeted Recovery Validation when checkpoint and intermediate state already exist for DVC's own interrupted/uncertain conversion. This is not a general-purpose validation service for arbitrary Profile 8 files.
- DVC is video-only. Preserve every non-video stream and relevant container information present in the source: all audio and subtitle tracks, chapters, attachments and relevant metadata. Do not select, filter or transform non-video tracks. The source may already have been prepared before DVC receives it; preserve what is present.
- Never modify or delete the source MKV. Final output is `<source basename>_P8.mkv` alongside the source.

## Development sequence

Deliver a useful MEL application first. Follow the staged order in the Functional Requirements:

1. Define domain-neutral engine contracts and common abstractions.
2. Build the pipeline engine and infrastructure: process runner, logging, checkpoints, recovery, queue orchestration and persistence.
3. Exercise the engine/infrastructure with dummy steps and synthetic processes, including stdout/stderr handling, exit codes, cancellation, child-process coordination, checkpoint races and crash recovery.
4. Implement the complete MEL conversion path against the unchanged PowerShell baseline.
5. Implement MEL Conversion Validation, safe output publication, commit and cleanup.
6. Implement WinForms UI and system-tray integration to deliver a usable MEL application. Clearly report FEL as not implemented/unsupported.
7. Implement the application update mechanism/service, including update status, installer download/integrity, update restrictions and Outstanding Work Export/import.
8. Implement FEL conversion modules and processing path.
9. Implement FEL validation and recovery testing against representative FEL sources.

Do not pull FEL implementation forward merely because the engine supports branches. FEL-specific technical validation research is deferred until the FEL phase. Keep the existing PowerShell script unchanged during initial parity work unless the user explicitly authorises a change. Document any intentional deviation from its behaviour.

## Source analysis and conversion validation

- Source analysis is lightweight profile classification, not proof that the whole source is valid and not Conversion Validation.
- Initially reproduce the PowerShell detection behaviour exactly: `dovi_tool extract-rpu -i <source.mkv> -o <scratch>\\RPU_sample.bin -l 1439`, followed by `dovi_tool info -i <scratch>\\RPU_sample.bin -s`. The `-l 1439` limit is inclusive (up to 1,440 frames). Preserve the existing regex-style mappings: `Profile: 7 (FEL)` → FEL; `Profile: 7 (MEL)` → MEL; `Profile: 8` → Profile 8. Failed commands, missing/malformed output or unrecognised output must fail closed; never guess. Record the dovi_tool version and verify its supported version-report mechanism during implementation.
- Extract full RPU and HEVC data only after positive Profile 7 MEL/FEL identification.
- **Conversion Validation** runs after conversion and before output publication/commit. It must not perform a second full video decode. Use metadata/container inspection, source/output comparison, track inventory and output RPU extraction/parsing as technically supported.
- Mandatory validation principles include: output recognised as Profile 8; output RPU extractable and parseable; source/output frame counts match; resolution, frame rate, aspect ratio, bit depth, chroma subsampling and colour characteristics preserved; no unintended crop, resize, frame-rate or colour/HDR change; all source non-video streams retained. Missing/corrupt/unexplained discontinuous RPU, unexplained frame-count discrepancy, missing source tracks or material unapproved changes are Fail.
- Track order, names, language tags and default/forced flags differing are Warning unless evidence shows essential playback behaviour is compromised. Bitrate and file size may change and are reporting metrics, not validation criteria.
- Record validation as Pass, Warning or Fail. A genuine integrity failure prevents publication/acceptance and is not automatically retried.
- Exact commands, frame-count conventions, duration/metadata tolerances, legitimate remux rewrites and RPU anomaly criteria remain technical research and representative-testing tasks. Do not invent thresholds.
- **Recovery Validation** is a targeted check only for interrupted/uncertain DVC conversions with checkpoint/intermediate state. It establishes whether existing artifacts are trustworthy and safe to reuse or accept. It is not a user-invoked validation service for arbitrary Profile 8 files.
- Reuse the source RPU extracted during conversion where available; extract and parse RPU from the output MKV. Do not trigger a second full video decode.

## Execution modes and module contracts

Use the exact terms **Normal Conversion**, **Recovery Validation** and **Conversion Validation** consistently. Do not introduce a general-purpose `Full Validation` mode unless the Functional Requirements are explicitly revised.

- Normal Conversion performs a new conversion, including inexpensive prerequisites and the agreed post-conversion Conversion Validation.
- Recovery Validation is invoked only when recovering DVC's own interrupted/uncertain conversion and existing checkpoint/intermediate data need verification.
- Conversion Validation establishes whether a newly converted output is acceptable before publication/commit; it is distinct from source analysis and recovery checks.

Each module needs a stable ID, display name, implementation version, declared inputs/outputs, prerequisite checks, normal/recovery behaviour, output validation and reuse policy, structured progress/log reporting and safe cancellation behaviour. Shared services must provide common infrastructure; modules must not invent their own process, logging, checkpoint or file-management systems.

## Process execution and lifecycle

- Launch external tools as child processes without requiring a visible console.
- Drain stdout and stderr asynchronously to avoid deadlocks. Capture executable, arguments, working directory, timestamps, exit code and relevant output.
- Await process termination and inspect exit codes before marking a step complete. File existence, non-zero file length, console focus or silence alone never proves completion.
- Coordinate related child processes, especially the FEL VSPipe/FFmpeg pipeline. On cancellation, timeout, failure or shutdown, stop and reap all relevant children before committing state or proceeding.
- Handle pause, cancellation, graceful termination, forced termination and application shutdown explicitly. A pause should complete the current safe step where specified; interrupted encoding restarts that step rather than resuming arbitrary frames.
- Activity/inactivity monitoring must use meaningful process or file progress, not console silence alone. For FEL, activity from either VSPipe or FFmpeg counts.
- Do not silently switch from NVENC to software encoding. Unexpected transient process failures may use the agreed bounded retry policy; genuine validation/integrity failures are not retryable.
- UI minimisation or closure to tray must not kill child processes.

## Checkpoints, recovery and source identity

- Checkpoints must be atomic or protected against corruption. Persist meaningful state changes and retain a last-known-good backup where specified.
- Record source identity using full path, file length and last-write UTC timestamp. All three must match before prior work is reused. Do not add full-file hashing or a stronger fingerprint without an explicit requirements change; the accepted metadata-identity limitation should remain documented.
- Record pipeline/schema version, step ID, module version, relevant settings and tool versions, inputs/outputs, command identity, state, timestamps, validation level/results and failure/interruption details as applicable.
- Reuse an output only when source identity, relevant settings, module/tool versions and validation satisfy that step's reuse policy. Changes invalidate affected results and downstream work as appropriate.
- File existence or non-zero length alone is not proof of a complete output. Never accept partial or untrusted output.
- If the source identity changes, do not reuse prior work; require a fresh conversion. If the source is unavailable, retain recovery data and report the issue.
- After crash/power loss, restore the queue and present a recovery summary; never auto-start. Validate completed steps before reuse, restart the interrupted step from its beginning, and quarantine/remove only incomplete or untrusted artifacts according to the documented policy.
- If a process completed but its checkpoint was not committed, treat the step as uncertain and validate its output. Corrupt queue/checkpoint data must be reported; attempt the last good backup where defined. Never silently recreate a fresh queue or guess state.
- A disconnected working/output drive must cause safe interruption and queue pause, preserve recovery data and require explicit user resume after availability and artifact revalidation. Never auto-resume.

## Output publication and collision safety

- Never overwrite an existing output. If `<source basename>_P8.mkv` exists, inspect its profile using the fail-closed detection principle. If it is Profile 8, report `Already P8 – Output Exists`; do not treat it as a conversion completed by the current queue and do not validate it as such. If it is not Profile 8 or detection is inconclusive, report `Output Collision` and require user resolution.
- Write a new conversion to a unique temporary output. Run Conversion Validation against that temporary output, then publish using an atomic/no-overwrite operation.
- If another process creates the final path before publication, publication must fail safely. Retain the validated temporary output and report the collision; never replace the competing file.
- A failed validation must not publish/accept the output or trigger cleanup of required recovery artifacts.

## Storage, working data and cleanup

- Keep authoritative application settings, queue/checkpoint/recovery metadata and diagnostic exports under `%LOCALAPPDATA%\\DolbyVisionConverter`. Per-film transient conversion logs and intermediates live in that film's working directory under the configured working root. Final output remains alongside the source.
- The default installation location and working root are separate concepts. Do not store authoritative user data in the installation directory. Paths must be configurable where specified and must not be hard-coded to the development PC.
- Perform per-volume capacity/access checks and monitor actual free space during processing. Use the storage allowance and monitoring policy in the Functional Requirements; do not invent or silently change the estimate formula.
- If storage becomes insufficient, stop the active writer safely, reap child processes, checkpoint/log, mark the specified interruption state, preserve intermediates and pause remaining queue work. Do not silently skip work or delete recovery data to make space.
- Cleanup is a distinct auditable stage. After successful validation, publication and commit, remove the film working directory as specified; retain failure/interruption diagnostics and recovery data. Cleanup must never run after failed/incomplete conversion. Report cleanup failures.
- Changing the working root is allowed only at the lifecycle point defined in the Functional Requirements. Treat migration transactionally: preflight collisions/capacity, preserve original state on failure and never merge or overwrite conflicting data automatically.

## Queue, history and update safety

- Process films sequentially by default. Preserve queue order and the documented status/outcome distinctions. Profile 8, unsupported FEL and dependency-related skips must not create conversion/performance records where the requirements exclude them; queue-level outcomes still belong in the Queue Report/Activity.
- Queue Report, Conversion History, Performance History and Queue History have distinct purposes and retention rules. Do not overwrite the previous report merely because a new batch is started. Persist completed-film records before allowing an update.
- Unstarted Queue Export/Import is only for an unstarted queue and excludes checkpoints/intermediates/recovery state.
- Never install/apply an update while a queue is running, paused or interrupted, or while unfinished recovery data exists.
- For paused/interrupted/partially processed queues, use **Outstanding Work Export** containing pending/unprocessed items, failed items and the partially processed active item, preserving source paths, original order and relevant queue settings. Imported items are fresh work in the new version; do not migrate checkpoints, intermediates, partial outputs or prior attempt state. Exclude completed films. Preserve completed-film history, reports and Queue History.
- Do not alter/delete the original queue or recovery data until the export is successfully created and verified and completed records are safely persisted. If export/persistence fails, block update and preserve original data. The user may instead decline the update and continue with the current version, or explicitly discard unfinished work after clear confirmation.
- Keep application version separate from data-schema versions. Define compatibility/migration explicitly; reject newer incompatible data with an explanation, migrate supported older schemas transactionally, and never silently drop unknown data or promise cross-version checkpoint recovery without proof.

## Configuration and known defaults

- Tool paths and hardware-dependent settings are configurable/detected. Third-party tools are installed independently; DVC detects and reports readiness but does not bundle or automatically update them.
- Current reference encoding settings include NVENC CQ 22 and preset P7. These are project defaults/reference settings, not hard-coded assumptions; preserve the exact PowerShell arguments until parity is demonstrated.
- VapourSynth thread default is the detected logical processor count, detected on first launch and persisted. The user may choose from 1 through the detected maximum. Validate the value on the current machine.
- The development environment includes Windows 11, RTX 5090 (32 GB VRAM), 64 GB RAM and Intel i7-11700K. This is context for testing only, not a runtime requirement or hard-coded target.
- Dependency readiness is evaluated independently for MEL and FEL. Missing/incompatible dependencies block only the affected path. Until FEL is implemented, FEL is unsupported rather than a missing-dependency condition. Newer untested tool versions may warn while allowing use if basic execution checks pass, according to the Functional Requirements.

## Development workflow and reporting

1. Read this file, README, Functional Requirements and relevant Architecture, technical-design and pipeline documents.
2. Inspect the repository and identify the actual current state before editing.
3. Reconcile the pipeline documentation with the current `convert-dv.ps1`; verify exact commands, arguments, ordering, outputs and cleanup rather than relying on notes.
4. Identify contradictions, omissions, unsupported assumptions and unresolved technical questions. Do not silently resolve product-policy questions.
5. Implement only the authorised scope, in small reviewable changes, and preserve the staged MEL-first development order.
6. Test pipeline conditions, process exit handling, cancellation, checkpoint invalidation, recovery, validation, output collision and relevant profile branches. Use representative MEL/FEL media only in the phase where that path is in scope.
7. Report files/modules changed, requirements addressed, commands/tests actually run and observed outcomes, known limitations, deviations from PowerShell and remaining risks. Clearly label anything not tested.

## Open technical questions (do not guess)

The Functional Requirements identify technical work that must be researched and verified before implementation, including:

- Exact current PowerShell command sequence/arguments and any pipeline-document discrepancies.
- Pipeline/configuration schema and application/data/checkpoint version compatibility and migration window.
- Exact Conversion Validation commands, RPU extraction coverage, frame-count conventions, metadata/duration tolerances and anomaly classification.
- Supported tool versions, version-report mechanisms, minimum versions and official dependency links.
- Stage-specific transient/permanent failure classification and safe retry rules.
- Behaviour if a dependency becomes unavailable after queue creation or during processing.
- Exact storage estimation and per-volume monitoring implementation, using the already agreed requirements rather than changing policy.
- Update manifest authenticity, installer signature and download-integrity verification.
- Remaining queue/report edge cases and shutdown outcomes where the Functional Requirements do not yet give an explicit rule.

When a technical question is resolved, update the appropriate project design/requirements document and keep this file concise. Do not duplicate the full product specification here.
