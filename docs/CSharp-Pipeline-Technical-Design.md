# Dolby Vision Converter — Pipeline Technical Design

## 1. Scope and architectural boundaries

This is a design for the target C# engine and pipeline configuration. It does not describe current PowerShell behavior and does not define application code.

The engine is generic: it validates a pipeline, resolves conditions and dependencies, selects a compiled implementation for each step, executes the graph, coordinates recovery/checkpoints, and publishes events. It has no Dolby Vision profiles, MEL/FEL branches, tool commands, or media-specific assumptions.

A **pipeline step** is a configured orchestration node. A **step implementation** is compiled code that fulfills the node’s contract. The initial implementation registry is static and explicitly configured; dynamic assembly/plugin loading is out of scope.

The initial engine runs steps sequentially. Dependencies and conditions are explicit so future ordering or implementation selection can change in pipeline configuration without rewriting orchestration logic.

## 2. Pipeline definition model

The persisted definition has a schema version and pipeline ID. It consists of:

- **Facts:** typed values produced by source analysis or supplied as validated configuration. Example: `source.dvProfile = 7`, `source.dvMode = FEL`.
- **Step instances:** stable instance ID, step type, selected implementation ID, settings, input/output bindings, dependencies, condition, and enabled state.
- **Entry points:** named operations that select a target artifact and a set of steps. At minimum, define `ConvertProfile7` and `ValidateExistingProfile8`.
- **Artifact bindings:** logical names and media roles resolved to paths by the work/file service, not arbitrary paths embedded in module code.

Conditions use a constrained typed predicate model over declared facts and settings (for example equality, membership, all/any/not). Do not evaluate arbitrary code or expressions from JSON. Definition validation rejects unknown step/implementation IDs, unknown facts, type mismatches, missing dependencies, cycles, duplicate IDs, invalid implementation settings, or incompatible input/output bindings.

Illustrative configuration shape (schema sketch, not executable JSON contract):

```json
{
  "pipelineId": "DolbyVisionConversion",
  "schemaVersion": 1,
  "entryPoints": {
    "convertProfile7": { "target": "conversion", "steps": ["analyze", "extract-rpu", "extract-hevc", "demux", "prepare-rpu", "encode-video", "tag-video", "inject-rpu", "validate-hevc", "mux", "validate-mkv", "cleanup"] },
    "validateExistingProfile8": { "target": "existing-mkv-validation", "steps": ["validate-existing-mkv"] }
  },
  "steps": [
    { "id": "analyze", "type": "SourceAnalysis", "implementation": "DolbyVisionSourceAnalysis", "dependsOn": [] },
    { "id": "extract-rpu", "type": "ExtractSourceRpu", "implementation": "DoviRpuExtraction", "condition": { "fact": "source.dvProfile", "equals": 7 }, "dependsOn": ["analyze"] },
    { "id": "demux", "type": "DemuxLayers", "implementation": "DoviLayerDemux", "condition": { "fact": "source.dvProfile", "equals": 7 }, "dependsOn": ["extract-hevc"] },
    { "id": "encode-video", "type": "EncodeVideo", "implementationSelection": { "fact": "source.dvMode", "map": { "MEL": "MelNvenc", "FEL": "FelBakerNvenc" } }, "condition": { "fact": "source.dvProfile", "equals": 7 }, "dependsOn": ["prepare-rpu"] },
    { "id": "validate-existing-mkv", "type": "ValidateExistingMkv", "implementation": "Profile8MkvValidator", "dependsOn": [] }
  ]
}
```

The sketch omits steps and bindings for brevity. The actual schema must not let configuration bypass required dependencies or validation. Selection maps must be exhaustive for eligible values; Profile 8 has no Encode Video implementation.

### Profile 7 conversion entry point

The conversion entry point begins with lightweight source analysis. If analysis reports Profile 7, the configured graph continues through RPU/HEVC extraction, MEL/FEL preparation, selected Encode Video implementation, tagging, injection, elementary-stream validation, mux, final MKV validation, then cleanup after success.

### Profile 8 source analysis result

Analysis uses the current PowerShell commands exactly:

```text
dovi_tool extract-rpu -i <source.mkv> -o <scratch>\RPU_sample.bin -l 1439
dovi_tool info -i <scratch>\RPU_sample.bin -s
```

The inclusive limit requests 1,440 frames. Initially parse the info text with the existing regex-based approach: `Profile: 7 (FEL)` selects Profile 7 FEL; `Profile: 7 (MEL)` selects Profile 7 MEL; `Profile: 8` returns `AlreadyTargetFormat`. Any non-zero command exit, missing profile, or unrecognized output fails closed; never infer a mode. Record the resolved dovi_tool version in analysis diagnostics and command identity. Add parser tests for all recognized formats, missing profile, unexpected text, and command failure. The version-reporting mechanism must be confirmed against the supported dovi_tool build when implementing the resolver; do not assume a version command absent from the reference script.

Analysis must not extract the full RPU or source HEVC. Full extraction begins only after positive Profile 7 MEL/FEL identification. When the result is Profile 8, the conversion request ends with an `AlreadyTargetFormat` outcome and a user-facing explanation. No conversion steps are selected; no conversion work directory/intermediates, encoded stream, injected RPU, or remuxed output are produced. A short-lived scratch sample may be used for analysis, but it is not a conversion artifact and is removed afterward.

This is an intentional C# deviation from the PowerShell baseline, which continues extracting, encoding, injecting and muxing Profile 8 inputs. The deviation is recorded as behavior change; do not claim parity for this path.

## 3. Step and implementation contract

The engine-level step contract should remain small and generic. A step definition declares:

- Stable step instance ID and generic step type.
- Selected compiled implementation ID and implementation version.
- Declared input/output artifact bindings.
- Dependencies, condition, typed settings, and enabled state.
- Whether it is required for the selected entry point.

A compiled implementation provides:

- **Preflight:** validate its own prerequisites and resolve required inputs/configuration.
- **Execute:** perform the operation with cancellation and structured progress/events.
- **Validate:** validate declared outputs at Normal, Recovery, or Full level.
- **Recovery assessment:** classify surviving outputs as reusable, rerunnable, or blocked, with reason/evidence.
- **Invalidation declaration:** identify output artifacts and therefore dependent steps affected by changed inputs/settings/implementation identity.
- **Cancellation contract:** stop work safely and report whether outputs may be partial.
- **Diagnostics:** report commands/process identities and output references through shared services.

The implementation does not write checkpoints directly or invent its own process/log/file infrastructure. The engine owns scheduling and state transitions; shared services own process execution, checkpoint persistence, file/work paths, logging, configuration, progress and cancellation coordination.

For Encode Video, `MelNvenc` and `FelBakerNvenc` are separate compiled implementations selected by the Profile 7 pipeline definition. No Profile 8 encoding implementation exists.

## 4. Recovery and checkpoint state model

Persist a checkpoint envelope containing checkpoint schema version, pipeline ID/schema version, source identity, relevant settings fingerprint, entry point, timestamps, and step records. Each step record contains step/implementation IDs and versions, state, attempt, input/output identities, command/configuration identity, validation records, timestamps, process diagnostics references, and interruption/failure details.

Suggested persisted states:

| State | Meaning |
|---|---|
| Pending | Declared but not yet eligible to run. |
| Ready | Dependencies and conditions are satisfied. |
| Running | Execution was committed as started; completion has not been committed. |
| Validating | Processes exited successfully; output validation is in progress. |
| Completed | Required validation passed and the completion checkpoint was committed. |
| Skipped | Condition was false or entry point excludes the step; reason recorded. |
| Failed | Execution or validation failed. |
| Interrupted | Cancellation/shutdown interrupted work, or a prior Running state is found at recovery. |
| Invalidated | Previously completed result cannot be reused due to changed identity/dependency. |

A terminal conversion outcome such as `AlreadyTargetFormat` is a pipeline-run result, not a fake completed conversion step.

### Commit protocol and interruption window

1. Resolve pipeline, source identity, conditions, and dependencies.
2. Before launching work, atomically persist the step as Running with attempt ID and input/command identity.
3. Execute and await/reap all processes; persist diagnostics as they arrive.
4. Transition to Validating and run the mode-appropriate validator.
5. Atomically commit output identities, validation level/results, and Completed state.

If the process finishes but the final checkpoint write did not commit, recovery sees Running/Validating or a missing completion record. It does not assume failure or success based on file existence. The implementation’s Recovery assessment examines the surviving output, expected structure/content, input and command identity, and any available process diagnostic. It either marks the result Completed after validation, reruns it, or blocks for user intervention when safe action cannot be established. Rerun must first preserve or safely quarantine useful partial artifacts according to the file policy.

Changed inputs, relevant settings, implementation version, command/configuration identity, or invalid outputs invalidate that step and graph descendants that consume its outputs. Unaffected upstream results remain reusable. Store the reason for every reuse, rerun, invalidation, or blocked decision.

## 5. Validation entry points and Profile 8 read-only path

Validation is implemented by modules, not by a global media-specific engine routine. A validation record includes target artifact identity, validator implementation/version, requested level, start/end time, pass/fail result, checks performed, and diagnostic references.

### Normal conversion validation

Run inexpensive preconditions and Basic checks required to advance the new conversion. Require successful process exits and module-specific basic output validity. Do not perform expensive full video scans by default.

### Recovery validation

Assess whether each surviving output can safely satisfy its step. Recovery validation is about reuse trust and may be stronger than Basic checks. If incomplete or uncertain, rerun or block; never promote a Basic-only result to Full.

### Full Validation entry point

Accept an existing MKV path as a direct target. The `ValidateExistingProfile8` entry point invokes the container validator without running conversion source analysis or depending on extraction, encoding, injection, mux, or cleanup steps. It does not rewrite, rename, remux, or delete the target MKV. It does not create conversion intermediates. Separate logs, a validation report/checkpoint, and temporary read-only scratch extraction may be written outside the target media file; scratch data is cleaned after the validation attempt.

The validator must establish that the MKV meets agreed output criteria. A Profile 8 identification result alone is not a pass. At minimum, the design anticipates checking extractable Profile 8 RPU and frame count, plus agreed container/video metadata and track checks. Exact Full Validation acceptance criteria remain an approval item. Failed validation leaves the MKV untouched and returns a failed validation result with diagnostics.

## 6. Independent process orchestration

A step may contain one process or a coordinated process group. Each process has its own identity and progress stream. The process service asynchronously drains stdout/stderr and persists timestamps, executable, arguments, working directory, start/end, exit code, and relevant output. Progress events include step ID, implementation ID, process ID/role, and percentage or indeterminate status.

For a process group such as FEL vspipe-to-FFmpeg:

- Connect the producer output to consumer input without buffering the entire media stream to disk.
- Drain each stderr independently while forwarding data.
- Await every process and require every exit code to succeed before validation/completion.
- On failure or cancellation, stop peers, close pipes, request graceful termination, wait a bounded interval, force termination if needed, then await/reap every child and finish draining output.
- Record which process failed/cancelled and whether outputs may be partial.

The UI observes engine events; process lifetime and cancellation are owned by the engine and process service.

## 7. Initial implementation and verification order

Keep the implementation order from the plan:

1. Implement and exercise pipeline loading/validation, typed condition/dependency resolution, static implementation selection, event flow, and execution modes with dummy steps.
2. Build/test process runner and process-group behavior using synthetic executables, including noisy stdout/stderr, hangs, non-zero exits, cancellation, peer failure, and child reaping.
3. Build/test checkpoint commit, corruption handling, recovery assessment, interruption after process exit before completion commit, dependency invalidation, and Full Validation of an existing dummy artifact without execution.
4. Implement the lightweight source-analysis step with the exact commands and fail-closed regex parser above; record dovi_tool version and add the specified parser tests. Then implement full RPU and HEVC extraction, gated on positively identified Profile 7, followed by Profile 7 MEL conversion stages.
5. Implement FEL as a replaceable Encode Video implementation.
6. Implement finalization, MKV validation, and success-gated cleanup.
7. Verify Recovery and Full Validation against partial/interrupted artifacts and representative MEL/FEL outputs; record parity and deviations.
8. Add Windows Forms/tray UI after engine execution is independent of UI lifetime.

No dynamic module loading is needed for these stages.

## 8. Decisions requiring approval

1. **Output collision/recovery policy:** when may Recovery reuse, replace, or quarantine an existing final MKV, and when must it stop for user intervention?
2. **Full Validation acceptance criteria:** required RPU, frame-count, dimensions, duration, color metadata, track inventory, audio/subtitle/chapter, and corruption checks.
3. **Fingerprint strength:** which source/output cases require full or sampled content hashing beyond path, length, last-write time, and command/config identity?
4. **Cancellation/shutdown policy:** graceful-stop timeout, force-termination policy, and whether the UI/application remains open until all child processes are reaped.
5. **Read-only scratch/report location:** confirm whether temporary extraction and validation reports should default beside the source, in the configured work root, or in an application-managed cache. The target MKV remains unmodified in all cases.


