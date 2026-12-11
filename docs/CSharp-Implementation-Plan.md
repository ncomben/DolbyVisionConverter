# Dolby Vision Converter — C# Implementation Plan

## Goal and behavioral reference

Build a Windows Forms application around a reusable, domain-neutral pipeline engine. Preserve the behavior of `script/convert-dv.ps1` as the baseline and keep that script as the reference until parity is demonstrated on representative MEL and FEL conversions.

Record each intentional C# deviation from the script, why it is needed, its impact, and how it will be verified. Expected improvements include trustworthy output reuse, explicit validation levels, coordinated process handling, cancellation, and safer output protection. Do not present those improvements as parity.

## 1. Separate pipeline steps from implementations

A **step** is an orchestration concept with a stable ID, declared inputs/outputs, dependencies, conditions, validation/recovery contract, and progress lifecycle. An **implementation** supplies the operation for that step.

For example, the engine sees an **Encode Video** step. For Profile 7 sources, the Dolby Vision pipeline selects a MEL or FEL implementation based on typed pipeline configuration and prior source analysis. A Profile 8 result from source analysis satisfies the target-format condition and stops conversion before Encode Video is scheduled. The engine schedules steps and implementations but contains no MEL/FEL/Profile 8 rules, tool commands, or Dolby Vision-specific branches.

Modules are statically compiled for the initial design. Use a registry that maps implementation IDs in pipeline configuration to compiled implementations. Do not introduce dynamic plugin loading unless a later requirement justifies it.

## 2. Keep pipeline composition configurable

A versioned pipeline definition should express:

- Ordered step instances and stable step IDs.
- Dependencies between steps, rather than relying only on array order.
- Conditions and implementation selection using a constrained, typed model.
- Per-instance settings and enabled state.
- Required inputs and outputs or references to module contracts.

The engine validates the definition and resolves dependencies/conditions, then runs the selected steps. A change in step order, dependencies, conditions, or implementation mapping should normally be made in the pipeline definition, not by editing orchestration code. Keep the first schema small and explicit; do not build a general workflow language.

The initial definition should represent the audited Profile 7 conversion sequence: lightweight source analysis; full RPU extraction; source HEVC extraction; conditional Profile 7 demux and RPU conversion; Encode Video with a selected MEL or FEL implementation; VUI tagging; RPU injection; elementary-stream validation; final mux and MKV validation; success-gated cleanup. Source analysis follows the current PowerShell behavior exactly:

1. Run `dovi_tool extract-rpu -i <source.mkv> -o <scratch>\RPU_sample.bin -l 1439`.
2. Run `dovi_tool info -i <scratch>\RPU_sample.bin -s`.
3. Use regex-based parsing initially: `Profile: 7 (FEL)` selects Profile 7 FEL, `Profile: 7 (MEL)` selects Profile 7 MEL, and `Profile: 8` reports already in target format and stops conversion.

Any command failure, missing profile, or unrecognized output fails closed. Never guess profile or mode. Record the dovi_tool version with analysis diagnostics and command identity. Add parser tests for all three recognized results, missing profile, unexpected text, and command failure before treating analysis as ready. Determine and document the supported version-reporting mechanism when implementing the tool resolver; do not assume a CLI syntax that the reference script does not use. Do not extract a full RPU or HEVC stream until Profile 7 MEL/FEL has been positively identified. For Profile 8, report that the source is already in the target format and stop conversion. Do not encode, convert, inject an RPU, remux, or create conversion intermediates.

## 3. Design recovery before conversion modules

Define the recovery lifecycle and module contract before implementing real conversion operations. Each implementation must specify:

1. Its relevant inputs, settings, implementation version, command/configuration identity, and expected outputs.
2. Basic, Recovery, and Full validation behavior.
3. How it detects missing, partial, inconsistent, stale, or otherwise untrustworthy outputs.
4. When an output can be reused and what evidence supports that decision.
5. Which downstream step results become invalid when its inputs, settings, implementation, command, or outputs change.
6. How it handles interruption, cancellation, and failure.

The checkpoint should record schema and pipeline versions, source identity, relevant settings, step/implementation identity and version, state, timestamps, command identity, input/output identity, validation level/results, and failure/interruption details. Writes must be atomic or corruption-safe.

Handle the interruption window where a child process finishes but the completion checkpoint is not committed. On recovery, treat a Running or uncommitted step as uncertain: validate its surviving output according to that module’s Recovery contract, reuse only if trustworthy, otherwise rerun. Never infer completion from file existence or non-zero length alone. Save step completion only after process exit and required validation. Make invalidation dependency-aware so changed work invalidates affected downstream results while preserving unaffected work.

Use a documented fingerprint strategy that avoids hashing huge media files on every normal run. Source identity should at least include full path, length, and last-write UTC as the existing workflow does; define when stronger content fingerprints are needed.

## 4. Define validation as a module capability

Each implementation exposes module-specific validation for three engine modes:

- **Normal:** inexpensive prerequisites, successful process completion, and basic output checks; avoid costly full scans by default.
- **Recovery:** assess whether existing outputs are complete and trustworthy enough to reuse; rerun if uncertain or invalid.
- **Full Validation:** perform thorough checks on existing results without automatically repeating expensive encoding. Record level and results; Basic must never be represented as Full.

Full Validation must support an existing Profile 8 MKV as an independent starting input. It must run the validation path directly against that file, without first running conversion source analysis or any conversion step. It must not alter the MKV, create conversion outputs, or remux it. It may create a separate validation report/checkpoint and temporary scratch data, which must not modify the media file. Source analysis identifying Profile 8 means only that the input is in the target profile; it does not establish that the file meets output validation criteria.

The script’s current `-v` frame scans are reference behavior, not a Full Validation implementation. Preserve the existing RPU profile/frame-count and elementary-stream metadata checks as the starting baseline. Decide what additional container checks Full Validation requires, such as track inventory, dimensions, duration, and video frame count.

## 5. Build and test shared engine/process/recovery infrastructure with dummy steps

Before real conversion modules, build the smallest engine that loads and validates a pipeline definition, resolves conditions/dependencies/implementation mappings, executes sequential steps, reports progress, and applies Normal/Recovery/Full modes.

Use dummy implementations and synthetic child processes to exercise checkpoint commit/recovery, invalidation, output validation, failures, interruption after process exit but before checkpoint commit, and validation of an existing artifact without re-execution. This establishes the contracts before expensive media operations are involved.

### Process runner requirements

The shared runner must:

- Start hidden child processes and independently report progress for each process in a multi-process step.
- Drain stdout and stderr asynchronously and persist timestamped diagnostics, executable, arguments, working directory, start/end times, exit code, and relevant output.
- Await process exit and inspect each exit code before allowing step completion.
- Coordinate related children: propagate failure, stop peers when required, observe cancellation, and avoid deadlocks while streaming data between processes.
- Support safe termination: request graceful stop where possible, apply a bounded wait, terminate when necessary, and always await/reap children and drain remaining output.
- Distinguish user cancellation, process failure, and engine/application shutdown in results and checkpoints.

For FEL, run `vspipe` and FFmpeg as independently observed child processes connected by the Y4M stream. Capture both stderr streams, report their progress independently where available, and require both exit statuses to succeed. If either fails or cancellation occurs, coordinate stopping the peer, close pipes, terminate if needed, and reap both. This intentionally improves on the script’s batch pipeline, which checks only the returned pipeline status rather than each child independently.

## 6. Implement real modules in the required order

After the dummy-step engine, process runner, and recovery/checkpoint infrastructure are exercised:

1. **Common stages:** implement source analysis using the exact sample commands and fail-closed regex parser above; record dovi_tool version; add parser tests for recognized and unexpected output. Only after a positive Profile 7 MEL/FEL result may the pipeline continue to full RPU and HEVC extraction. Preserve audited commands, outputs, and checks.
2. **Profile 7 MEL:** implement MEL demux/RPU preparation/encoding and the common VUI, injection, and elementary-stream validation steps. Profile 8 source analysis is lightweight and terminates the conversion request without conversion intermediates. Full Validation is a separate, independent entry point and treats its MKV as read-only media input.
3. **FEL:** implement FelBaker/VapourSynth processing as a replaceable implementation of Encode Video. Keep its graph and process coordination out of the engine.
4. **Finalization:** implement final MKV construction, container validation, and success-gated cleanup. Protect existing outputs and intermediates according to the approved collision/recovery policy.
5. **Recovery and validation verification:** exercise interruption, partial output, missing checkpoint commit, changed source/settings/module/command identity, downstream invalidation, reuse decisions, and Full Validation of an existing MKV without encoding. Compare representative MEL/FEL behavior with PowerShell and document deviations.
6. **Windows Forms/tray UI:** only after engine work is independent of UI lifetime. Add status/log views, start/resume/cancel/full-validation controls, notifications, tray operation, and safe shutdown. Minimize/close-to-tray must not interrupt work; active conversions must prevent system sleep while allowing displays to turn off.

## 7. Preserve behavior while recording intentional deviations

Use the current script’s actual commands, argument ordering, work/output naming, branch conditions, and success checks as the initial baseline. Keep the script unchanged and available through parity work.

Maintain a deviation record covering behavior changes such as:

- Refusing or validating existing final outputs instead of overwriting during recovery.
- Stronger output validation and downstream invalidation.
- Independent FEL child exit handling.
- New cancellation and shutdown behavior.
- Full Validation of existing MKVs.
- **Profile 8 source short-circuit:** the PowerShell reference continues through extraction, re-encoding, RPU injection, and muxing for Profile 8 sources (including its copy-then-reencode behavior). The C# application will intentionally improve this: Profile 8 is already the target format, so source analysis reports that conversion is unnecessary and skips conversion. Full Validation remains available and must independently establish whether the existing MKV meets output criteria. This is an intentional behavior deviation, not parity.
- Additional final MKV track/media validation.

For each deviation, state the reason, user-visible/recovery impact, and evidence needed to accept it. Do not claim parity for a behavior that intentionally differs.

## 8. Decisions requiring approval before dependent implementation

The architecture can be prototyped with dummy steps without deciding every conversion policy. Approval is needed before implementing the dependent behavior for:

1. **Output collision and recovery policy:** should an existing final MKV be protected unconditionally, and under what validation/checkpoint evidence may Recovery reuse or replace it?
2. **Full Validation criteria:** which elementary-stream and MKV checks are mandatory, including track inventory, dimensions, duration, frame counts, and audio/subtitle/chapter preservation?
3. **Fingerprint strength:** is path/length/last-write sufficient for normal recovery, and when should content hashing or sampled fingerprints be required?
4. **Cancellation/shutdown policy:** after cancellation or app exit, should the engine request graceful process stop first, then force termination after a timeout, and should the application remain open until children are reaped?

Until these decisions are approved, document the alternatives and avoid embedding an assumption in real conversion modules.

