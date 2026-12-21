# Dolby Vision Converter --- Existing PowerShell Conversion Pipeline

## 1. Authority and scope

This document records the behavior of `script/convert-dv.ps1` as inspected in this repository. That script is authoritative for the existing workflow. It describes observed PowerShell behavior, including limitations; it is not the design contract for the C# implementation.

The later sections titled **Target C# design** distinguish agreed future requirements from current behavior. Do not infer that those capabilities exist in the PowerShell script.

## 2. Purpose and invocation

The script converts a folder containing exactly one MKV to a sibling file named `<source basename>_P8.mkv`. It recognizes Dolby Vision Profile 7 FEL, Profile 7 MEL, and Profile 8 source RPUs. Profile 7 routes to MEL or FEL processing; Profile 8 skips the P7 demux and P7-to-P8 RPU conversion path.

Invocation:

```powershell
.\convert-dv.ps1 "<FilmFolder>"
.\convert-dv.ps1 "<FilmFolder>" -v
```

The mandatory positional parameter is `FilmFolder`; `-v` enables additional full video frame scans. CQ, preset, thread count and sample size are script settings, not command-line parameters.

## 3. Tools and settings in the script

| Tool | How the script resolves it / use |
|---|---|
| `dovi_tool.exe` | `<script directory>\dovi_tool.exe`; RPU extraction, inspection, demux, conversion and injection. |
| `ffmpeg.exe` | Resolved from `PATH`; stream extraction, encoding and VUI tagging. |
| `ffprobe.exe` | Resolved from `PATH`; optional frame counts and final elementary-stream metadata checks. |
| `vspipe.exe` | `%APPDATA%\Python\Python313\Scripts\vspipe.exe`; FEL graph execution. |
| `mkvmerge.exe` | `C:\Program Files\MKVToolNix\mkvmerge.exe`; final MKV construction. |
| VapourSynth / FFMS2 / FelBaker | Imported or invoked by the generated FEL Python script; these components are not independently preflighted. |

Script settings: `$CQ = 22`, `$NVENCPreset = "p7"`, `$VapourThreads = 8`, `$RpuSampleFrames = 1440`, and `$KeepIntermediates = $false`. The script enables Windows system sleep prevention while allowing display sleep.

The script checks the configured dovi_tool, vspipe and mkvmerge files exist, and resolves FFmpeg/FFprobe commands. It does not verify VapourSynth, FFMS2 or FelBaker imports/plugins before conversion.

## 4. Work directory, naming and checkpoint files

For source `<basename>.mkv`, output is `<FilmFolder>\<basename>_P8.mkv`. The work directory is:

```text
<script directory>\Conversion\FEL_Work\<basename>\
```

It contains `conversion.checkpoint.json` and the intermediates below. Paths are derived from the script location, not from a configurable application settings file.

The checkpoint contains `Version = 1`, source full path, source length, last-write UTC, CQ, NVENC preset, VapourSynth thread count, `CompletedCommands`, and `CompletedActions`. A new run writes JSON to a temporary sibling path and moves it to the checkpoint path. The script does not store per-step states, validation levels/results, module versions, output fingerprints, or failure/interruption details.

### Current recovery rules

- An existing per-film work directory selects Recovery mode. If its checkpoint is missing or unreadable, the script stops without automatically modifying that work directory.
- Recovery requires source path, length, last-write UTC, CQ, preset and thread count to match. A mismatch stops the run; it does not automatically invalidate/rebuild the work directory.
- A native command identity is SHA-256 over the executable path, a newline, then newline-separated arguments. For a command with an inferred output path, recovery reuses it only when that hash is in `CompletedCommands` and the output exists and is non-empty.
- Otherwise, the inferred output is removed if present, and the command is rerun. Existence and non-zero length are the reuse test; they do not prove semantic completeness.
- The command-output helper recognizes the `-o` argument, and treats the last non-option argument as output for FFmpeg. It special-cases `dovi_tool demux`, which has no single inferred output.
- Demux reuse requires the `demux-bl-el` action marker plus non-empty `BL.hevc` and `EL.hevc`. Other action markers include `encode-video`, `p8-source-encode`, and `conversion-success`.
- Most validations are performed again as control reaches the relevant stage; the checkpoint does not record their level or result.

The script refuses an existing final MKV only when there is no existing per-film work directory. If the directory exists and the checkpoint matches, a later mux command can remove an existing output before rerunning it. Thus, the script does not unconditionally protect an existing `_P8.mkv`.

## 5. Exact ten-step workflow

All steps run sequentially. Steps 1–3 and 6–10 are common to the supported modes; Steps 4–5 apply only to Profile 7 MEL/FEL. Profile 8 takes a separate copy action after Step 3 and skips Steps 4–5. Details of that action and its interaction with Step 6 are called out below.

### Step 1 — Extracting short RPU sample (all supported modes)

Command:

```text
dovi_tool extract-rpu -i <source.mkv> -o <work>\RPU_sample.bin -l 1439
```

The limit is inclusive, so it requests 1,440 frames. The script checks that the sample file exists, then runs `dovi_tool info -i <work>\RPU_sample.bin -s`. A successful info exit and matching text selects `FEL` for `Profile: 7 (FEL)`, `MEL` for `Profile: 7 (MEL)`, or `P8` for Profile 8. Any other result fails as unsupported/unrecognized. The sample identifies the mode; it is not a full-source validation.

### Step 2 — Extracting complete RPU (all modes)

Command:

```text
dovi_tool extract-rpu -i <source.mkv> -o <work>\RPU_P7.bin
```

The output is checked for existence. `dovi_tool info -i <work>\RPU_P7.bin -s` must succeed and include a parseable `Frames: N` value, stored as `OriginalFrames`. Despite the filename, this step also runs for Profile 8 sources.

### Step 3 — Extracting HEVC video stream (all modes)

Command:

```text
ffmpeg.exe -hide_banner -y -i <source.mkv> -map 0:v:0 -c:v copy -bsf:v hevc_mp4toannexb -f hevc <work>\source.hevc
```

The output must exist and be non-empty through the native-command wrapper, then is checked for existence by the step.

For Profile 8, the script next copies `source.hevc` to `encoded.hevc` and records action `p8-source-encode`. Steps 4–5 are skipped. However, Step 6 checks the distinct `encode-video` marker; absent that marker it deletes `encoded.hevc` and runs the Profile 8 FFmpeg encode described in Step 6. Therefore, on an ordinary new Profile 8 conversion, the copy is discarded and the stream is encoded. This is the behavior in the current script, despite the nearby comment saying the P8 source is encoded directly.

### Step 4 — Demuxing BL and EL (Profile 7 MEL/FEL only)

In the work directory:

```text
dovi_tool demux <work>\source.hevc
```

The script first removes prior BL/EL files when it cannot reuse the checkpointed pair. It checks both outputs exist, marks `demux-bl-el`, and saves the checkpoint. On reuse, the action marker and both non-empty outputs are required. It checks both files again. With `KeepIntermediates = false`, it then deletes `source.hevc`. No content-level BL/EL validation is performed.

### Step 5 — Converting RPU from P7 to P8 (Profile 7 MEL/FEL only)

Commands, in order:

```text
dovi_tool inject-rpu -i <work>\BL.hevc -r <work>\RPU_P7.bin -o <work>\P7_BL_RPU.hevc
dovi_tool -m 2 convert -i <work>\P7_BL_RPU.hevc -o <work>\P8_converted.hevc --discard
dovi_tool extract-rpu -i <work>\P8_converted.hevc -o <work>\RPU_P8.bin
```

Each output is checked for existence/non-zero length by the native wrapper and checked for existence by the step. The extracted P8 RPU is inspected using `dovi_tool info -i <work>\RPU_P8.bin -s`: profile must match Profile 8 and parsed frame count must equal `OriginalFrames`. The sample-limit conditional in the script is hard-coded false, so extraction is full length. After successful checks, `P7_BL_RPU.hevc` and `P8_converted.hevc` are removed when intermediates are not retained. Other intermediates remain until final cleanup or failure.

### Step 6 — Preparing NVENC encoding (all modes)

CQ, preset and frame limit are respectively 22, `p7`, and `OriginalFrames`. Output is `encoded.hevc`.

For Profile 8, input is `source.hevc`; for MEL, input is `BL.hevc`. The command is:

```text
ffmpeg.exe -hide_banner -y -i <input.hevc> -frames:v <OriginalFrames> -c:v hevc_nvenc -profile:v main10 -preset p7 -cq 22 -rc vbr -b:v 0 -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -f hevc <work>\encoded.hevc
```

For FEL, the script writes `encode.vpy` with this graph (paths and thread/frame counts are interpolated):

```python
import vapoursynth as vs
core = vs.core
bl = core.ffms2.Source(r"<BL.hevc>", threads=8)
el = core.ffms2.Source(r"<EL.hevc>", threads=8)
baked = core.fel.Bake(
    bl, el, no_resample=0, dovi_metadata=1, non_parallel=0
)
converted = baked.resize.Spline36(
    format=vs.YUV420P10,
    matrix_s="2020ncl",
    transfer_s="st2084",
    primaries_s="2020",
    range_s="limited"
)
converted[:<OriginalFrames>].set_output()
```

It writes `encode.bat` containing the following command, with quoted executable/script/output paths and interpolated values:

```bat
vspipe -c y4m <encode.vpy> - | ffmpeg -hide_banner -f yuv4mpegpipe -i - -frames:v <OriginalFrames> -c:v hevc_nvenc -profile:v main10 -preset p7 -cq 22 -rc vbr -b:v 0 -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -f hevc <encoded.hevc>
exit /b %ERRORLEVEL%
```

The batch is invoked using `%ComSpec% /c ".\encode.bat"` with the work directory as current directory. The script checks the returned `$LASTEXITCODE`, then checks that `encoded.hevc` exists and is non-empty and records `encode-video`. **The batch returns the command-pipeline status (the status of the final command in a Windows command pipeline); it does not capture and independently check vspipe and FFmpeg exit statuses.** A vspipe failure may be surfaced indirectly by FFmpeg, but the script does not establish that both subprocesses succeeded.

When `-v` is supplied, FFprobe runs:

```text
ffprobe.exe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of default=noprint_wrappers=1:nokey=1 <work>\encoded.hevc
```

The numeric result must equal `OriginalFrames`. Without `-v`, this encoded-video scan is skipped.

### Step 7 — Applying BT.2020/PQ VUI metadata (all modes)

Command:

```text
ffmpeg.exe -hide_banner -y -i <work>\encoded.hevc -c:v copy -bsf:v hevc_metadata=colour_primaries=9:transfer_characteristics=16:matrix_coefficients=9 <work>\encoded_tagged.hevc
```

The tagged output must exist and be non-empty. No separate metadata probe is run at this step.

### Step 8 — Injecting P8 RPU (all modes)

For Profile 8 only, if `RPU_P8.bin` does not exist, run:

```text
dovi_tool extract-rpu -i <work>\source.hevc -o <work>\RPU_P8.bin
```

For Profile 7, Step 5 supplied `RPU_P8.bin`. In both cases the script checks that RPU file exists, then runs:

```text
dovi_tool inject-rpu -i <work>\encoded_tagged.hevc -r <work>\RPU_P8.bin -o <work>\final_DV.hevc
```

The final elementary stream must exist and be non-empty. Profile/frame-count validation follows in Step 9.

### Step 9 — Validating final HEVC (all modes)

First extract and inspect the injected RPU:

```text
dovi_tool extract-rpu -i <work>\final_DV.hevc -o <work>\final_RPU.bin
dovi_tool info -i <work>\final_RPU.bin -s
```

The RPU must report Profile 8 and a parseable frame count equal to `OriginalFrames`.

With `-v`, run the same FFprobe frame-count command as Step 6, using `final_DV.hevc` as input. Its count must equal both `OriginalFrames` and the final RPU frame count. Without `-v`, the final video frame scan is skipped.

Regardless of `-v`, probe the final HEVC stream:

```text
ffprobe.exe -v error -select_streams v:0 -show_entries stream=width,height,pix_fmt,color_range,color_space,color_transfer,color_primaries,r_frame_rate -of default=noprint_wrappers=1 <work>\final_DV.hevc
```

The command must exit zero. The output must contain all five exact required values:

```text
pix_fmt=yuv420p10le
color_range=tv
color_space=bt2020nc
color_transfer=smpte2084
color_primaries=bt2020
```

Width, height and frame rate are printed but not compared to expected values. This is elementary-stream validation, not final-container validation.

### Step 10 — Creating final MKV (all modes)

Command:

```text
mkvmerge.exe -o <FilmFolder>\<basename>_P8.mkv --no-video <source.mkv> <work>\final_DV.hevc
```

This excludes source video and adds the new HEVC file. There are no explicit track selection, language, subtitle, chapter or audio options. The script checks the MKV exists and is non-empty, then validates its Dolby Vision RPU:

```text
dovi_tool extract-rpu -i <FilmFolder>\<basename>_P8.mkv -o <work>\final_MKV_RPU.bin
dovi_tool info -i <work>\final_MKV_RPU.bin -s
```

The MKV RPU must report Profile 8 and have a frame count equal to `OriginalFrames`. This check must pass before `conversion-success` is added to the checkpoint.

## 6. All current intermediate files

| File | Role / lifecycle |
|---|---|
| `RPU_sample.bin` | Step 1 mode-identification sample. |
| `RPU_P7.bin` | Step 2 full source RPU; filename retained also for Profile 8. |
| `source.hevc` | Step 3 source video elementary stream; Profile 7 removes it after demux when not retaining intermediates. |
| `BL.hevc`, `EL.hevc` | Step 4 demuxed layers for Profile 7. |
| `P7_BL_RPU.hevc`, `P8_converted.hevc` | Step 5 carriers; deleted after successful P8 RPU extraction when not retaining intermediates. |
| `RPU_P8.bin` | Converted Profile 7 RPU, or extracted from Profile 8 source in Step 8. |
| `encode.vpy`, `encode.bat` | FEL graph and batch files. |
| `encoded.hevc` | Encoded video output; Profile 8 pre-Step-6 copy is normally removed and re-encoded in Step 6 as written. |
| `encoded_tagged.hevc` | Step 7 video with explicit VUI metadata. |
| `final_DV.hevc` | Step 8 injected video; Step 9 validates this stream. |
| `final_RPU.bin` | Step 9 extracted RPU. |
| `final_MKV_RPU.bin` | Step 10 extracted container RPU. |
| `conversion.checkpoint.json` | Recovery metadata, removed on successful cleanup. |

## 7. Validation scope and current limitations

Normal and Recovery are the script's only execution modes; an existing work directory chooses Recovery. `-v` is an optional extra frame-scan switch, not a separate Full Validation mode and not an independent validate-existing-output command.

Routine checks include command exit status for native commands, existence/non-empty outputs where the native wrapper can infer one, RPU profile/frame count checks, and final elementary-stream color/pixel-format checks. Final MKV validation checks its RPU profile and frame count only. The script does not check final MKV track inventory, audio/subtitle/chapter correctness, dimensions, duration, or full video frame count unless the elementary stream is scanned with `-v`. It does not perform a thorough standalone validation of an existing completed MKV without executing the pipeline.

Other current limitations:

- **Cancellation and shutdown:** there is no explicit cancellation token, user cancellation path, or controlled termination of child processes. Sleep prevention is released from a PowerShell `finally` block when control leaves the script.
- **Process output and FEL status:** `Invoke-Native` invokes tools synchronously and checks `$LASTEXITCODE`; it does not implement asynchronous stdout/stderr draining or persist structured process records. FEL runs a batch pipeline and checks the batch return code, not independent vspipe and FFmpeg return codes.
- **Dependency preflight:** executable paths for dovi_tool, vspipe and mkvmerge and PATH resolution for FFmpeg/FFprobe are checked. Python, VapourSynth, FFMS2 and FelBaker dependencies are not separately verified.
- **Recovery trust:** existence and non-zero length can qualify outputs for reuse; there are no content fingerprints or per-output validation records. Missing/mismatched checkpoint identity stops rather than performing dependency-aware invalidation.
- **Final output overwrite:** an output is refused only if there is no work directory. A matching recovery directory permits native-command output cleanup/recreation, including the final MKV.
- **Logging:** status is written through console output; there is no persistent timestamped conversion log in the script.

The script does not separately compare the final MKV's tracks to the source. The mux command's explicit behavior is limited to suppressing source video and adding `final_DV.hevc`; exact preservation/selection semantics beyond the invoked mkvmerge defaults are not validated by this script.

## 8. Cleanup and failure behavior

`$KeepIntermediates = $false`. Cleanup runs only after Step 10's MKV RPU checks pass and `conversion-success` has been saved. It attempts to remove, with errors suppressed, the sample RPU, original RPU, source/BL/EL streams, carrier files, P8 RPU, FEL script/batch files, encoded/tagged/final HEVC, extracted final RPUs, and checkpoint. It removes the per-film directory only if it is then empty; otherwise it warns and leaves remaining files. The final MKV is not in the cleanup list.

Before final cleanup, Step 4 may remove `source.hevc` and Step 5 may remove the carrier files after their local operations succeed. A failure before the success-gated cleanup otherwise leaves the work directory and checkpoint for diagnosis/recovery. The sleep-prevention request is cleared in `finally` on both success and failure.

## 9. Target C# design (not current PowerShell behavior)

This section records the current agreed C# direction. It intentionally differs from some observed PowerShell behavior described above. The script remains unchanged and is the exact command/ordering reference for initial MEL parity only; FEL parity is assessed when FEL is implemented.

### Release scope

- Initial usable release: Profile 7 MEL conversion to Profile 8.
- FEL is deferred until after the WinForms application and update mechanism are operational. Until then, FEL is `Skipped – Unsupported` / `Not implemented yet`, not a missing-dependency failure.
- Profile 8 source inputs are `Already P8` and skipped. No encode, full extraction, RPU injection, remux, validation, modification, conversion work directory, per-film conversion log, Conversion History or Performance History entry. Queue-level Activity and Queue Report still record the outcome. Profile 8-only queues are valid.
- Only targeted Recovery Validation of DVC's own interrupted conversion may validate a Profile 8 artifact, using the attempt's checkpoint/intermediate state. There is no general-purpose Full Validation or arbitrary-existing-MKV validator.
- DVC is video-only and preserves every non-video stream and relevant container information present in the source. It does not select/filter/transform tracks.

### Source analysis and unsupported input

Before Dolby Vision sample extraction, inspect the source video-track
inventory. The initial C# release supports exactly one video track. If
more than one is present, do not choose by order, flags, names or
metadata, and do not attempt conversion. Mark the item `Unavailable` with
stable reason code `MultipleVideoTracksUnsupported`, show a clear
explanation, record a reusable structured unsupported-input event, and
continue the queue. Do not create a per-film conversion work directory
or start conversion processes for that item. This applies even if a
track appears to be the obvious primary or Dolby Vision track. The item
remains eligible for Outstanding Work Export and may be retried as a new
attempt in a future version.

Record the video-track inventory and available codec, resolution, frame
rate, bit depth/pixel format and Dolby Vision information, together with
the inventory tool/version and detection details. The event is persisted
locally and appears in queue-level Activity and the Queue Report; it is
not transmitted automatically.

### Diagnostics and offline-first updates

Unsupported-input events use one reusable structured record with a
stable reason code, timestamp, DVC version/build, detection outcome,
technical properties/evidence and relevant tool/version details. The
user may invoke **Export Diagnostic Report**. Show its contents/categories
for review and confirmation; exclude source filenames/paths, film titles
and Windows usernames by default, including values in diagnostic text or
tool output. Never include source media, credentials, tokens or secrets.
The export is local; DVC does not email, launch an email client, upload or
transmit it automatically.

DVC remains usable offline and performs no telemetry, usage analytics,
startup update check, background polling or automatic metadata retrieval.
Only explicit **Check for Updates** retrieves release information;
**Download Installer** is a separate explicit action. The website/hosting
may provide project/release information, release notes, a version/download
manifest and installer packages without accounts. Update-service failure
does not block local functionality. Verify the installer's expected
publisher signature before installation. Manifest trust, signing identity,
key management and hosting details remain research.

### Engine and validation operations

Use a domain-neutral sequential pipeline engine, statically compiled step modules and shared process/logging/checkpoint/file/configuration/progress services. Keep the UI independent of engine lifetime.

The engine distinguishes:

- **Normal Conversion:** execute new conversion stages, check process exits and basic step artifacts.
- **Conversion Validation:** after muxing, compare source and output, validate output Profile 8/RPU, video properties/frame counts and preservation of all non-video streams. It runs before publication, avoids a second full video decode and returns Pass/Warning/Fail. Fail prevents publication.
- **Recovery Validation:** targeted validation of DVC-owned artifacts from a checkpointed interrupted/uncertain conversion. It decides whether a stage or publishable output can safely be reused. It is not a user-facing validator for arbitrary Profile 8 files.

The PowerShell `-v` scans are historical script behavior, not a separate C# Full Validation mode. Exact validation commands, frame-count conventions and tolerances remain technical research/testing tasks.

### Output staging, publication and commit

- Ordinary intermediates remain in the configured working directory.
- Write the publishable temporary MKV with a unique name in the source directory, on the same volume as the final output.
- Persist both temporary and final paths in the checkpoint before publication.
- Run Conversion Validation against the temporary MKV.
- Publish using same-directory/same-volume atomic no-overwrite rename. Never replace an existing destination. If a competing file appears, retain the validated temporary output and report `Output Collision`.
- Completed is committed only after publication and durable Completed/checkpoint/history persistence. Cleanup occurs after commit; cleanup failure leaves Completed with a warning and retained leftovers.
- Exact Windows API, filesystem requirements, durability/flush semantics and crash guarantees remain technical research. If required semantics cannot be guaranteed, fail safely; do not silently copy/delete across volumes.

### Recovery transaction after interruption

A checkpoint records the conversion-attempt identity and exact temporary/final paths before publication. Recovery does not associate a file with an attempt based on Profile 8 recognition alone.

- Temporary only: verify ownership and run Recovery Validation; if valid, attempt no-overwrite publication without re-encoding.
- Final only: verify association and Recovery Validate; if valid, complete commit without re-encoding.
- Both: validate final first. If it passes, complete commit and retain temporary until commit is safely recorded; then cleanup may remove it. If final fails, preserve both and require investigation.
- Uncertain ownership, unexpected differences or unexplained validation failure: preserve evidence and require user intervention. Never overwrite or silently delete.

### Source identity and queue behavior

Source identity is full absolute path, file size and last-write timestamp UTC. Recheck before source analysis, each major source-reading stage, Conversion Validation and publication/final acceptance. Any change requires a fresh conversion; no previous intermediates may be reused. This deliberately accepts that matching metadata is not cryptographic content identity; no full-file hashing is introduced.

If a dependency becomes unavailable mid-queue, safely finish/interrupt the active step, continue analysing later items, process films whose implemented path remains available and mark items requiring the unavailable path `Skipped – Requirements`. Profile 8 items remain skippable without conversion tools. FEL is shown as `Not implemented` until implemented and does not block MEL.

Queue-level Activity under Local AppData records skip/requirements decisions without creating per-film conversion logs or conversion/performance history. Same-session second launch foregrounds the existing instance; another Windows user/session exits with a generic message and receives no cross-session signal or data.

Pause finishes the current step and child processes, checkpoints, then pauses before the next step. UI displays `Pausing after current step`. Terminate is the explicit interruption path and must reap children and persist recovery state. Before each retry, inspect checkpoint/output; reuse only complete valid outputs, quarantine incomplete/corrupt intermediates, and restart only the affected stage. Allow two additional attempts for safely retryable transient failures. Genuine Conversion Validation integrity failure is not automatically retried. If Recovery Validation positively identifies an incomplete/corrupt intermediate, quarantine it and restart the affected stage; if cause is uncertain, preserve evidence and ask the user.

## 10. Parity and verification work before replacing the reference

For the initial MEL release, compare representative MEL conversions against the unchanged PowerShell script for source analysis, command arguments/order, conversion content and resulting video/RPU behavior. Document intentional deviations separately: Profile 8 short-circuit, stronger validation, video-only stream-preservation requirements, safe temporary-output publication, no-overwrite behavior, and improved process/recovery handling. Do not make FEL parity a gate for the MEL release. Assess FEL parity only when FEL is implemented.

The PowerShell sections above remain historical observations, including its Profile 8 processing path, direct final output writes and existing recovery cleanup behavior. Do not alter those observations to make them resemble the C# design.

## 11. Agreed application workflow clarifications (target C# behavior)

These are application lifecycle requirements, not changes to the observed PowerShell command sequence:

- Profile 8 source classification diagnostics are written to persistent queue-level Activity, including `dovi_tool` execution outcome and unrecognised/failure output. Profile 8 still creates no per-film conversion log or film working directory and remains a no-conversion skip.
- Queue History Pending must live in persistent Local AppData outside disposable per-film work directories. Per-film cleanup must not remove the only unarchived batch history copy.
- Failed/Unavailable terminal results are retained historically. User-initiated correction/retry creates a new attempt and preserves prior diagnostics; revalidate source identity and only reuse trusted recovery artifacts.
- Terminate produces a recoverable `Interrupted` active item; Pause is a queue state; Cancelled is not resumable. Storage interruption may retain the more specific `Interrupted – Insufficient Storage` outcome.
- Outstanding Work Export remains non-destructive until verified and explicitly confirmed by the user. Local unfinished recovery data is retired only after confirmation; update remains blocked until no unfinished recovery state remains.



## Agreed C# target workflow decisions (2026-12-15)

- Outstanding Work Export includes Pending/unprocessed, Failed, Interrupted and Unavailable items. It excludes Cancelled and completed items. Export is verified and non-destructive until explicit user confirmation to retire local unfinished state.
- Retry of Failed/Unavailable items is explicit, allows source-path correction, and creates a new attempt linked to the immutable original result. Recheck source identity and reuse only trusted Recovery-Validated artifacts; otherwise start fresh.
- Cancel applies to the active film only. Commit its cancellation report, diagnostics and historical status/reason durably; then remove disposable intermediates and continue the queue. Cancelled work is not resumable or exported.
- `Queue History Pending` remains in persistent Local AppData and is never included in working-root migration or per-film cleanup.
