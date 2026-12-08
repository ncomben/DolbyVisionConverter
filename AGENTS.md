# Repository instructions for Codex

## Project purpose

Build a Windows desktop application for converting UHD Blu-ray Dolby
Vision MKV files. Replace the current PowerShell orchestration gradually
while preserving its proven behaviour. The result must be a modular
conversion framework, especially easy to evolve while FEL processing is
still being optimised.

## Working rules

1.  Preserve current behaviour before improving it. The latest
    `convert-dv.ps1` is the reference for exact commands, arguments,
    ordering, outputs, validation and cleanup.
2.  Inspect the actual script before documenting or porting a step. Do
    not guess missing details.
3.  Make small, reviewable changes. Explain affected modules and
    recovery implications.
4.  Protect expensive work. Do not delete useful intermediates,
    overwrite outputs, or restart expensive encoding without explaining
    why.
5.  Never claim a build, test, conversion or validation succeeded unless
    it was actually run and observed.
6.  The conversion engine must continue independently of the UI.
    Minimising or hiding the window must not interrupt work.
7.  Capture child-process stdout and stderr asynchronously; await
    process exit and inspect exit codes. Never infer completion from
    console focus, silence or file existence alone.
8.  Make recovery deterministic. Reuse outputs only when inputs,
    relevant settings, module version and validation satisfy the step's
    reuse policy.
9.  Keep the engine domain-neutral. Dolby Vision logic belongs in
    modules and pipeline configuration.
10. Keep machine-specific paths and secrets out of source control.

## Agreed architecture

-   C# desktop application, initially .NET 10 and Windows Forms.
-   Reusable pipeline orchestration engine.
-   Standardised step modules with shared infrastructure services.
-   Pipeline definition separate from module implementation.
-   Sequential execution by default; parallelism only when justified.
-   MEL/FEL branches selected by source analysis.
-   Persistent timestamped logs, including external process output.
-   System-tray operation, status window, detailed log viewer and
    completion/failure notifications.
-   Prevent system sleep during conversion while allowing displays to
    turn off.
-   Checkpointing and recovery are core engine capabilities.

## Execution modes

The framework must distinguish: - **Normal:** new conversion;
inexpensive prerequisites and basic output checks; avoid expensive
validation by default. - **Recovery:** resume incomplete work; inspect
existing inputs/outputs and decide whether safe reuse is possible or a
step must rerun. Never accept partial output. - **Full validation:**
explicitly requested thorough checks; allow validation of existing
outputs without automatically repeating expensive encoding.

Record the validation level in each completed checkpoint. Basic
validation must never be represented as full validation.

## Module requirements

Each module needs a stable ID, display name, implementation version,
declared inputs/outputs, prerequisite checks,
normal/recovery/full-validation behaviour, output validation and reuse
policy, structured progress/log reporting, and safe cancellation
behaviour.

Modules use shared services for process execution, logging,
checkpointing, file management, configuration and progress. Do not let
each module invent its own infrastructure.

## Process execution

-   Launch tools as child processes without requiring a visible console.
-   Drain stdout/stderr asynchronously to avoid deadlocks.
-   Record executable, arguments, working directory, timestamps, exit
    code and relevant output.
-   Await termination before marking a step complete.
-   Treat unexpected non-zero exit codes as failures.
-   Handle cancellation and shutdown explicitly.
-   UI minimisation or closure to tray must not kill child processes.

## Recovery and file safety

-   Write checkpoints atomically or protect them against corruption.
-   Record source identity (full path, length, last-write UTC) and
    output-affecting settings.
-   Record step ID, module version, inputs/outputs, state, timestamps,
    validation level and command identity.
-   File existence or non-zero length alone is not proof of a complete
    output.
-   Changes to module implementation, arguments, inputs or relevant
    settings invalidate affected results and downstream work as
    appropriate.
-   Preserve useful intermediates until conversion and final validation
    succeed.
-   Cleanup is a distinct auditable stage and must not run after a
    failed/incomplete conversion.

## Known environment and settings

The current workflow has used CQ 22, NVENC preset `p7`, and VapourSynth
threads 8. Tools include `dovi_tool`, FFmpeg/FFprobe,
VapourSynth/`vspipe`, FelBaker and MKVToolNix/`mkvmerge`. The
development PC has Windows 11, RTX 5090 (32 GB VRAM), 64 GB RAM and
Intel i7-11700K. These are context, not hard-coded defaults. Tool paths
must be configurable.

## Development workflow

1.  Read this file and relevant docs.
2.  Inspect the repository before editing.
3.  Reconcile `docs/Conversion-Pipeline.md` against the current
    `convert-dv.ps1` before implementing modules.
4.  Keep PowerShell as reference until parity is demonstrated on
    representative MEL and FEL conversions.
5.  Test pipeline conditions, recovery, checkpoint invalidation, process
    exit handling and validation modes.
6.  Report what changed and what was actually tested.

## Open questions

-   Verify exact current step sequence and every command in the latest
    script.
-   Define pipeline schema and versioning.
-   Define output fingerprints that avoid unnecessary full-file hashing.
-   Start with statically compiled modules; revisit dynamic loading only
    if needed.
-   Define safe shutdown during active conversion.
-   Define full validation of already completed conversions.
