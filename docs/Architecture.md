# Dolby Vision Converter --- Architecture

> **Scope:** This document describes the target C# architecture and its
> requirements. It is not a description of capabilities already present
> in the PowerShell reference script. See `Conversion-Pipeline.md` for
> the script's observed behavior and current limitations.

## 1. Purpose

Replace the current PowerShell user interface/orchestration with a C#
Windows application while preserving conversion behaviour. Build a
modular framework, not a hard-coded translation. Processing
methods---especially FEL---will evolve, so modules must be easy to add,
replace, reorder and configure.

The application must run unattended. Minimising it to the system tray,
using another application or turning off displays must not interrupt
conversion.

## 2. Technology direction

-   C# and .NET 10.
-   Windows Forms for the initial desktop and tray interface.
-   Windows execution-state API to prevent system sleep during active
    conversion while allowing display sleep.
-   External conversion tools launched as child processes.

Confirm installed SDK/runtime and project constraints before
implementation.

## 3. Logical layers

### Desktop application

Main status window, tray icon/context menu, minimise-to-tray/restore,
detailed log viewer, start/resume/cancel/full-validation actions,
notifications. The UI is a client of the engine; it must not own
conversion lifetime.

### Pipeline engine

Loads and validates pipeline definitions, resolves
conditions/dependencies, selects MEL/FEL branches, executes steps,
applies execution/validation modes, coordinates checkpoints and
invalidation, publishes status/progress, handles cancellation/failure,
and runs cleanup only when safe. It should be domain-neutral.

### Step modules

Contain domain-specific operations: source analysis, demux, RPU
handling, MEL encoding, FEL processing, final MKV construction,
validation and cleanup.

### Shared services

Process runner, logging, checkpoint service, file/work-directory
service, configuration/tool-path service, progress events, cancellation
coordination and sleep prevention.

## 4. Suggested solution structure

``` text
DolbyVisionConverter/
├── src/
│   ├── DolbyVisionConverter.App/
│   ├── DolbyVisionConverter.Engine/
│   ├── DolbyVisionConverter.Modules/
│   └── DolbyVisionConverter.Infrastructure/
├── tests/
│   ├── DolbyVisionConverter.Engine.Tests/
│   └── DolbyVisionConverter.Modules.Tests/
├── docs/
│   ├── Architecture.md
│   └── Conversion-Pipeline.md
├── AGENTS.md
└── README.md
```

Keep boundaries clear, but begin with the smallest practical solution.
Do not create empty projects purely to match this diagram.

## 5. Standard module contract

Illustrative interface; refine it if separate preflight/recovery methods
make the lifecycle clearer:

``` csharp
public interface IConversionStep
{
    string Id { get; }
    string Name { get; }
    string Description { get; }
    string Version { get; }

    Task<StepResult> ExecuteAsync(
        ConversionContext context,
        CancellationToken cancellationToken);

    Task<ValidationResult> ValidateAsync(
        ConversionContext context,
        ValidationLevel level,
        CancellationToken cancellationToken);
}

public enum ValidationLevel
{
    Basic,
    Recovery,
    Full
}
```

Each module declares stable identity, implementation version, inputs,
outputs, prerequisites, execution, validation and reuse policy.

### Lifecycle

1.  Initialise and resolve configuration.
2.  Check prerequisites and inputs.
3.  Determine execution mode.
4.  In recovery, inspect existing outputs and decide reuse/rerun.
5.  Execute if required.
6.  Await all child processes and collect exit results.
7.  Validate according to mode.
8.  Persist completion only after successful validation.
9.  Publish completion/progress.

A process being launched or an output file appearing does not mean a
step completed.

## 6. Execution modes

### Normal

New conversion; prioritise speed. Run inexpensive preconditions,
execute, confirm successful process exit and perform basic output
checks. Avoid expensive validation by default.

### Recovery

Resume incomplete work. Inspect checkpoint and surviving inputs/outputs.
Reuse only if the module can establish that output is complete and
trustworthy. Rerun if missing, partial, inconsistent or uncertain. Log
the reuse/rerun decision.

### Full validation

Explicit user choice. Run thorough module-specific checks. Permit
validating existing outputs without automatically re-encoding. Record
results and validation level.

A completed step validated at `Basic` must not be represented as fully
validated.

## 7. Pipeline definition

Keep composition separate from module code. A definition should include
pipeline ID/schema version, ordered step instances, module IDs,
conditions, dependencies, required outputs, configuration and enabled
state.

Illustrative JSON only:

``` json
{
  "pipelineId": "DolbyVisionConversion",
  "schemaVersion": 1,
  "steps": [
    { "id": "analyse-source", "module": "SourceAnalysis", "enabled": true },
    { "id": "fel-processing", "module": "FelProcessing", "condition": "DvMode == 'FEL'" },
    { "id": "mel-encoding", "module": "MelEncoding", "condition": "DvMode == 'MEL'" }
  ]
}
```

Do not execute arbitrary expressions from JSON. Use a constrained
condition model or typed configuration. Prefer explicit dependencies
over relying only on array order. Sequential execution is the initial
default.

## 8. Checkpoint and invalidation

Record checkpoint schema version; source path/length/last-write UTC;
output-affecting settings; pipeline identity; step ID/module
version/state/timestamps; input/output identities; command identity;
validation level/results; failure/interruption details.

Suggested states: Pending, Running, Completed, Skipped, Failed,
Interrupted, Invalidated.

Writes must be atomic or corruption-safe. Changes to module
implementation, command arguments, inputs or relevant settings
invalidate affected work and downstream results as appropriate. Preserve
unaffected work.

Avoid full-file hashing of very large media files on every normal run
without measuring the cost. Define a documented fingerprint strategy.

## 9. Process runner

Launch tools without a visible console; capture stdout/stderr
asynchronously and continuously; avoid pipe deadlocks; record
executable, arguments, working directory, timestamps and exit code;
await termination; handle non-zero exits, cancellation and controlled
termination. A monitor turning off, window losing focus or output
pausing must never be interpreted as process completion.

## 10. Logging and progress

Persist timestamped events for conversion and step start/end, mode,
validation level, process details/output/exit codes, checkpoint
decisions, warnings/errors and cleanup. The UI activity display must be
reconstructable from persisted events. Continue logging while the UI is
hidden.

## 11. Tray and sleep behaviour

Closing/minimising the main window hides it to the tray rather than
terminating conversion. Provide explicit Exit with safe shutdown. Show
idle/running/completed/failed states and notifications. Prevent system
sleep during active conversion while allowing displays to sleep. Release
the request when conversion ends or the application safely shuts down.

## 12. Testing and parity

Test pipeline ordering/conditions, execution modes, checkpoint
corruption/invalidation, stdout/stderr and exit handling, interruption
around process completion, UI minimisation, sleep-prevention lifecycle,
and representative MEL/FEL parity against PowerShell. Keep PowerShell as
reference until parity is demonstrated.
