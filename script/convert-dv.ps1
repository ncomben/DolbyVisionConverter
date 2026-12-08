[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$FilmFolder,

    [switch]$v
)

# ============================================================
# Dolby Vision P7 -> P8 conversion
#
# Usage:
#   .\Convert-DV.ps1 "E:\Media\Film Name"
#   .\Convert-DV.ps1 "E:\Media\Film Name" -v  # Enable full video frame scans
#
# The folder must contain exactly one MKV.
# Output:
#   <original-name>_P8.mkv
#
# The script is deliberately conservative:
#   - It performs a short RPU check first.
#   - It automatically chooses MEL or FEL processing.
#   - It does not overwrite an existing _P8.mkv.
#   - Intermediates are retained initially for troubleshooting.
# ============================================================

$ErrorActionPreference = "Stop"
$ConversionStart = Get-Date
Set-StrictMode -Version Latest

# ============================================================
# ENCODING CONFIGURATION
# Change these values rather than passing encoding parameters
# on the command line.
# ============================================================

$CQ              = 22
$NVENCPreset     = "p7"
$VapourThreads   = 8

# Number of frames used for the initial RPU format check.
# 1440 is approximately 60 seconds at 23.976 fps.
$RpuSampleFrames = 1440

# Intermediate files are always removed after a successful conversion.
# If a conversion fails, the work directory is deliberately retained
# so the failure can be diagnosed.
$KeepIntermediates = $false

# ============================================================
# TOOL LOCATIONS
# ============================================================

$DoviToolPath = Join-Path $PSScriptRoot "dovi_tool.exe"
$VspipePath   = "$env:APPDATA\Python\Python313\Scripts\vspipe.exe"
$MkvMergePath = "C:\Program Files\MKVToolNix\mkvmerge.exe"

# ============================================================
# Helper functions
# ============================================================

function Save-Checkpoint {
    $tempPath = "$CheckpointPath.tmp"
    $Checkpoint | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tempPath -Encoding utf8
    Move-Item -LiteralPath $tempPath -Destination $CheckpointPath -Force
}

function Get-NativeOutputPath {
    param([string]$Executable, [string[]]$Arguments)

    # dovi_tool demux writes two predictable files in the working directory;
    # its final argument is the input, not an output.
    if ((Split-Path -Leaf $Executable) -match '^dovi_tool(\.exe)?$' -and $Arguments.Count -gt 0 -and $Arguments[0] -eq "demux") {
        return $null
    }

    for ($i = 0; $i -lt ($Arguments.Count - 1); $i++) {
        if ($Arguments[$i] -eq "-o") {
            return [string]$Arguments[$i + 1]
        }
    }

    # FFmpeg commands in this script write their output to the final argument.
    if ($Arguments.Count -gt 0) {
        $last = [string]$Arguments[$Arguments.Count - 1]
        if ($last -and -not $last.StartsWith("-")) {
            return $last
        }
    }

    return $null
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Executable,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $outputPath = Get-NativeOutputPath -Executable $Executable -Arguments $Arguments
    $commandText = $Executable + "`n" + ($Arguments -join "`n")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $commandHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($commandText))).Replace("-", "") } finally { $sha.Dispose() }

    if ($script:Resuming -and $outputPath -and $script:Checkpoint.CompletedCommands.Contains($commandHash)) {
        $resolvedOutput = if ([IO.Path]::IsPathRooted($outputPath)) { $outputPath } else { Join-Path (Get-Location).Path $outputPath }
        if ((Test-Path -LiteralPath $resolvedOutput -PathType Leaf) -and (Get-Item -LiteralPath $resolvedOutput).Length -gt 0) {
            Write-Host "Checkpoint: reusing completed output '$resolvedOutput'." -ForegroundColor Green
            return
        }
        Write-Host "Checkpointed output is missing or empty; rerunning command." -ForegroundColor Yellow
    }

    if ($outputPath) {
        $resolvedOutput = if ([IO.Path]::IsPathRooted($outputPath)) { $outputPath } else { Join-Path (Get-Location).Path $outputPath }
        if (Test-Path -LiteralPath $resolvedOutput -PathType Leaf) {
            Remove-Item -LiteralPath $resolvedOutput -Force
        }
    }

    Write-Host ""
    Write-Host ">> $Executable $($Arguments -join ' ')" -ForegroundColor DarkGray

    & $Executable @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code $LASTEXITCODE`: $Executable"
    }

    if ($outputPath) {
        $resolvedOutput = if ([IO.Path]::IsPathRooted($outputPath)) { $outputPath } else { Join-Path (Get-Location).Path $outputPath }
        if (-not (Test-Path -LiteralPath $resolvedOutput -PathType Leaf) -or (Get-Item -LiteralPath $resolvedOutput).Length -eq 0) {
            throw "Command reported success but did not create a non-empty output: $resolvedOutput"
        }
        if (-not $script:Checkpoint.CompletedCommands.Contains($commandHash)) {
            [void]$script:Checkpoint.CompletedCommands.Add($commandHash)
        }
        # The encoded-video action marker is written in the same checkpoint
        # save as the successful native encode command, closing the small
        # interruption window between command completion and stage completion.
        if ($script:EncodedHevc -and $resolvedOutput -eq $script:EncodedHevc -and
            -not $script:Checkpoint.CompletedActions.Contains("encode-video")) {
            [void]$script:Checkpoint.CompletedActions.Add("encode-video")
        }
        Save-Checkpoint
    }
}

function Test-CheckpointOutput {
    param([string]$Key, [string]$Path)

    if (-not $script:Resuming -or -not $script:Checkpoint.CompletedActions.Contains($Key)) { return $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    if ((Get-Item -LiteralPath $Path).Length -eq 0) { return $false }
    Write-Host "Checkpoint: reusing $Key ($Path)." -ForegroundColor Green
    return $true
}

function Complete-CheckpointOutput {
    param([string]$Key, [string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Item -LiteralPath $Path).Length -eq 0) {
        throw "Cannot checkpoint '$Key'; output is missing or empty: $Path"
    }
    if (-not $script:Checkpoint.CompletedActions.Contains($Key)) {
        $script:Checkpoint.CompletedActions.Add($Key)
    }
    Save-Checkpoint
}

function Get-DoviInfo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RpuPath
    )

    $lines = & $DoviToolPath info -i $RpuPath -s 2>&1
    $exitCode = $LASTEXITCODE
    $text = $lines -join [Environment]::NewLine

    if ($exitCode -ne 0) {
        throw "dovi_tool info failed for '$RpuPath'.`n$text"
    }

    return $text
}

function Get-RpuFrameCount {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InfoText
    )

    $match = [regex]::Match($InfoText, 'Frames:\s+(\d+)')

    if (-not $match.Success) {
        throw "Could not determine RPU frame count."
    }

    return [int64]$match.Groups[1].Value
}

function Get-VideoFrameCount {
    param(
        [Parameter(Mandatory = $true)]
        [string]$VideoPath
    )

    $lines = & $FfprobePath `
        "-v", "error" `
        "-count_frames" `
        "-select_streams", "v:0" `
        "-show_entries", "stream=nb_read_frames" `
        "-of", "default=noprint_wrappers=1:nokey=1" `
        $VideoPath 2>&1

    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "ffprobe failed while counting video frames in '$VideoPath'."
    }

    $value = ($lines | Select-Object -Last 1).ToString().Trim()
    if ($value -notmatch '^\d+$') {
        throw "Could not determine the video frame count for '$VideoPath'."
    }

    return [int64]$value
}

function Test-FileExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Description was not created: $Path"
    }
}

function Remove-TempFile {
    param(
        [string]$Path
    )

    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    }
}

function Write-Step {
    param(
        [int]$Number,
        [int]$Total = 10,
        [string]$Message
    )

    $Timestamp = Get-Date -Format "HH:mm:ss"
    Write-Host ""
    Write-Host "[$Timestamp] [$Number/$Total] $Message" -ForegroundColor Yellow
}

# ============================================================
# Resolve paths and validate environment
# ============================================================

$FilmFolder = (Resolve-Path -LiteralPath $FilmFolder).Path

if (-not (Test-Path -LiteralPath $FilmFolder -PathType Container)) {
    throw "Film folder does not exist: $FilmFolder"
}

Test-FileExists -Path $DoviToolPath -Description "dovi_tool"
Test-FileExists -Path $VspipePath   -Description "vspipe"
Test-FileExists -Path $MkvMergePath -Description "mkvmerge"

$FfmpegCommand = Get-Command ffmpeg.exe -ErrorAction Stop
$FfprobeCommand = Get-Command ffprobe.exe -ErrorAction Stop

$FfmpegPath = $FfmpegCommand.Source
$FfprobePath = $FfprobeCommand.Source

# ============================================================
# Prevent Windows from sleeping during conversion
# The display is still allowed to turn off normally.
# ============================================================

if (-not ("DVPowerManagement" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class DVPowerManagement
{
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);
}
"@
}

# ES_CONTINUOUS | ES_SYSTEM_REQUIRED: keep the system awake until cleared.
$SleepRequestResult = [DVPowerManagement]::SetThreadExecutionState([uint32]([long]2147483649))
if ($SleepRequestResult -eq 0) {
    Write-Warning "Windows sleep prevention could not be enabled (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
}
else {
    Write-Host "Windows sleep prevention enabled for this conversion (display may still turn off)." -ForegroundColor Green
}

try {
# ============================================================
# Locate the source MKV
# ============================================================

$MkvFiles = @(Get-ChildItem -LiteralPath $FilmFolder -Filter "*.mkv" -File)

if ($MkvFiles.Count -eq 0) {
    throw "No MKV file was found in '$FilmFolder'."
}

if ($MkvFiles.Count -ne 1) {
    $names = $MkvFiles.Name -join "`n  "
    throw "Expected exactly one MKV in '$FilmFolder', but found $($MkvFiles.Count):`n  $names"
}

$SourceMkv = $MkvFiles[0].FullName
$BaseName = [System.IO.Path]::GetFileNameWithoutExtension($SourceMkv)

$OutputMkv = Join-Path $FilmFolder ($BaseName + "_P8.mkv")

if ((Test-Path -LiteralPath $OutputMkv) -and -not (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $PSScriptRoot "Conversion") "FEL_Work") $BaseName) -PathType Container)) {
    throw "Output already exists. Refusing to overwrite:`n$OutputMkv"
}

# Work files live under the Conversion folder.
# Working files are kept under:
#   <dovi_tool>\Conversion\FEL_Work\<Film Name>\
$ConversionRoot = Join-Path $PSScriptRoot "Conversion"
$WorkRoot = Join-Path $ConversionRoot "FEL_Work"
$WorkDir = Join-Path $WorkRoot $BaseName

$Resuming = Test-Path -LiteralPath $WorkDir -PathType Container
$CheckpointPath = Join-Path $WorkDir "conversion.checkpoint.json"

if ($Resuming) {
    if (-not (Test-Path -LiteralPath $CheckpointPath -PathType Leaf)) {
        throw "An existing work directory has no checkpoint file. It will not be modified automatically:`n$WorkDir"
    }
    try {
        $Checkpoint = Get-Content -LiteralPath $CheckpointPath -Raw | ConvertFrom-Json
    }
    catch {
        throw "The checkpoint file is unreadable. Preserve the work directory and inspect it before continuing:`n$CheckpointPath"
    }
    if ($Checkpoint.SourcePath -ne $SourceMkv -or
        $Checkpoint.SourceLength -ne (Get-Item -LiteralPath $SourceMkv).Length -or
        $Checkpoint.SourceLastWriteUtc -ne (Get-Item -LiteralPath $SourceMkv).LastWriteTimeUtc.ToString("o") -or
        $Checkpoint.CQ -ne $CQ -or $Checkpoint.NVENCPreset -ne $NVENCPreset -or $Checkpoint.VapourThreads -ne $VapourThreads) {
        throw "The source file or encoding settings differ from this checkpoint. Do not reuse this work directory for a different source/settings combination."
    }
    $commands = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $Checkpoint.CompletedCommands) { foreach ($item in @($Checkpoint.CompletedCommands)) { [void]$commands.Add([string]$item) } }
    $actions = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $Checkpoint.CompletedActions) { foreach ($item in @($Checkpoint.CompletedActions)) { [void]$actions.Add([string]$item) } }
    $Checkpoint.CompletedCommands = $commands
    $Checkpoint.CompletedActions = $actions
    Write-Host "Existing conversion detected - RESUMING from checkpoint." -ForegroundColor Yellow
}
else {
    New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
    $sourceItem = Get-Item -LiteralPath $SourceMkv
    $Checkpoint = [pscustomobject]@{
        Version = 1
        SourcePath = $SourceMkv
        SourceLength = $sourceItem.Length
        SourceLastWriteUtc = $sourceItem.LastWriteTimeUtc.ToString("o")
        CQ = $CQ
        NVENCPreset = $NVENCPreset
        VapourThreads = $VapourThreads
        CompletedCommands = [System.Collections.Generic.List[string]]::new()
        CompletedActions = [System.Collections.Generic.List[string]]::new()
    }
    Save-Checkpoint
}

# ============================================================
# Working file names
# ============================================================

$SampleRpu       = Join-Path $WorkDir "RPU_sample.bin"
$OriginalRpu     = Join-Path $WorkDir "RPU_P7.bin"

$SourceHevc      = Join-Path $WorkDir "source.hevc"
$BlHevc          = Join-Path $WorkDir "BL.hevc"
$ElHevc          = Join-Path $WorkDir "EL.hevc"

$P7Carrier       = Join-Path $WorkDir "P7_BL_RPU.hevc"
$P8Carrier       = Join-Path $WorkDir "P8_converted.hevc"
$P8Rpu           = Join-Path $WorkDir "RPU_P8.bin"

$VpyPath         = Join-Path $WorkDir "encode.vpy"
$BatchPath       = Join-Path $WorkDir "encode.bat"

$EncodedHevc     = Join-Path $WorkDir "encoded.hevc"
$TaggedHevc      = Join-Path $WorkDir "encoded_tagged.hevc"
$FinalHevc       = Join-Path $WorkDir "final_DV.hevc"
$VerifiedRpu     = Join-Path $WorkDir "final_RPU.bin"

# ============================================================
# Header
# ============================================================

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Dolby Vision P7 -> P8 conversion" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Source : $SourceMkv"
Write-Host "Output : $OutputMkv"
Write-Host "CQ     : $CQ"
Write-Host "Preset : $NVENCPreset"
Write-Host "Full validation: $(if ($v) { 'Enabled (-v)' } else { 'Disabled (default)' })"
Write-Host "Checkpoint: $CheckpointPath"
Write-Host "Run mode: $(if ($Resuming) { 'Recovery' } else { 'Normal' })"
Write-Host "============================================================" -ForegroundColor Cyan

# ============================================================
# STEP 1 - Short RPU extraction
#
# This is only used to identify the DV profile.
# The source is static, so the sample is sufficient to decide
# whether we need the FEL or MEL path.
#
# dovi_tool's -l value is inclusive, therefore:
#   -l 1439 -> 1440 frames
# ============================================================

Write-Step -Number 1 -Message "Extracting short RPU sample..."

$sampleLimit = $RpuSampleFrames - 1

Invoke-Native $DoviToolPath @(
    "extract-rpu",
    "-i", $SourceMkv,
    "-o", $SampleRpu,
    "-l", "$sampleLimit"
)

Test-FileExists -Path $SampleRpu -Description "RPU sample"

$SampleInfo = Get-DoviInfo -RpuPath $SampleRpu

Write-Host ""
Write-Host $SampleInfo

if ($SampleInfo -match 'Profile:\s+7\s+\(FEL\)') {
    $DvMode = "FEL"
}
elseif ($SampleInfo -match 'Profile:\s+7\s+\(MEL\)') {
    $DvMode = "MEL"
}
elseif ($SampleInfo -match 'Profile:\s+8') {
    $DvMode = "P8"
}
else {
    throw "Unsupported or unrecognised Dolby Vision profile in RPU sample."
}

Write-Host ""
Write-Host "Detected Dolby Vision mode: $DvMode" -ForegroundColor Green

# ============================================================
# STEP 2 - Full RPU extraction
# ============================================================

Write-Step -Number 2 -Message "Extracting complete RPU..."

Invoke-Native $DoviToolPath @(
    "extract-rpu",
    "-i", $SourceMkv,
    "-o", $OriginalRpu
)

Test-FileExists -Path $OriginalRpu -Description "Full RPU"

$OriginalInfo = Get-DoviInfo -RpuPath $OriginalRpu
$OriginalFrames = Get-RpuFrameCount -InfoText $OriginalInfo

Write-Host ""
Write-Host "Full RPU frame count: $OriginalFrames" -ForegroundColor Green

# ============================================================
# STEP 3 - Extract source HEVC
# ============================================================

Write-Host ""
Write-Step -Number 3 -Message "Extracting HEVC video stream..."

Invoke-Native $FfmpegPath @(
    "-hide_banner",
    "-y",
    "-i", $SourceMkv,
    "-map", "0:v:0",
    "-c:v", "copy",
    "-bsf:v", "hevc_mp4toannexb",
    "-f", "hevc",
    $SourceHevc
)

Test-FileExists -Path $SourceHevc -Description "Source HEVC"

# ============================================================
# P8-only source
#
# If the source is already P8, we don't need the FEL/MEL
# conversion path. It still gets re-encoded using the BL.
# ============================================================

if ($DvMode -eq "P8") {

    Write-Host ""
    Write-Host "Source is already Profile 8." -ForegroundColor Green

    # Use the source HEVC directly as the video source.
    if (-not (Test-CheckpointOutput -Key "p8-source-encode" -Path $EncodedHevc)) {
        Copy-Item -LiteralPath $SourceHevc -Destination $EncodedHevc -Force
        Complete-CheckpointOutput -Key "p8-source-encode" -Path $EncodedHevc
    }

}
else {

    # ========================================================
    # STEP 4 - Demux BL and EL
    # ========================================================

	Write-Step -Number 4 -Message "Demuxing BL and EL..."

    if (-not ($Resuming -and $Checkpoint.CompletedActions.Contains("demux-bl-el") -and
        (Test-Path -LiteralPath $BlHevc -PathType Leaf) -and (Get-Item -LiteralPath $BlHevc).Length -gt 0 -and
        (Test-Path -LiteralPath $ElHevc -PathType Leaf) -and (Get-Item -LiteralPath $ElHevc).Length -gt 0)) {
        Remove-TempFile $BlHevc
        Remove-TempFile $ElHevc
        Push-Location $WorkDir
        try {
            Invoke-Native $DoviToolPath @("demux", $SourceHevc)
        }
        finally { Pop-Location }
        Test-FileExists -Path $BlHevc -Description "Base Layer"
        Test-FileExists -Path $ElHevc -Description "Enhancement Layer"
        if (-not $Checkpoint.CompletedActions.Contains("demux-bl-el")) { $Checkpoint.CompletedActions.Add("demux-bl-el") }
        Save-Checkpoint
    }
    else {
        Write-Host "Checkpoint: reusing completed BL/EL demux." -ForegroundColor Green
    }

    Test-FileExists -Path $BlHevc -Description "Base Layer"
    Test-FileExists -Path $ElHevc -Description "Enhancement Layer"

    # The original dual-layer elementary stream is no longer needed.
    if (-not $KeepIntermediates) {
        Remove-TempFile $SourceHevc
    }

    # ========================================================
    # STEP 5 - Create P8 RPU
    #
    # We inject the original P7 RPU into the BL, then use
    # dovi_tool -m 2 to perform the P7 -> P8 conversion.
    # ========================================================

	Write-Step -Number 5 -Message "Converting RPU from P7 to P8..."

    Invoke-Native $DoviToolPath @(
        "inject-rpu",
        "-i", $BlHevc,
        "-r", $OriginalRpu,
        "-o", $P7Carrier
    )

    Test-FileExists -Path $P7Carrier -Description "P7 RPU carrier"

    Invoke-Native $DoviToolPath @(
        "-m", "2",
        "convert",
        "-i", $P7Carrier,
        "-o", $P8Carrier,
        "--discard"
    )

    Test-FileExists -Path $P8Carrier -Description "P8 converted carrier"

    $P8ExtractArgs = @(
        "extract-rpu",
        "-i", $P8Carrier,
        "-o", $P8Rpu
    )

    # For a limited test, only keep the requested number of RPU
    # frames. Full production processing extracts everything.
    if ($RpuSampleFrames -gt 0 -and $false) {
        # Deliberately disabled. Full RPU is required for production.
    }

    Invoke-Native $DoviToolPath $P8ExtractArgs

    Test-FileExists -Path $P8Rpu -Description "Converted P8 RPU"

    $P8Info = Get-DoviInfo -RpuPath $P8Rpu
    $P8Frames = Get-RpuFrameCount -InfoText $P8Info

    if ($P8Info -notmatch 'Profile:\s+8\b') {
        throw "Converted RPU is not Profile 8."
    }

    if ($P8Frames -ne $OriginalFrames) {
        throw "P8 RPU frame count ($P8Frames) does not match original RPU ($OriginalFrames)."
    }

    Write-Host ""
    Write-Host "P8 RPU verified: $P8Frames frames" -ForegroundColor Green

    if (-not $KeepIntermediates) {
        Remove-TempFile $P7Carrier
        Remove-TempFile $P8Carrier
    }
}

# ============================================================
# STEP 6 - Prepare encoding graph
# ============================================================

Write-Step -Number 6 -Message "Preparing NVENC encoding..."

if (Test-CheckpointOutput -Key "encode-video" -Path $EncodedHevc) {
    Write-Host "Skipping completed encode; checkpoint and output are present." -ForegroundColor Green
}
else {
Remove-TempFile $EncodedHevc
if ($DvMode -eq "P8") {

    # P8 source: encode the source HEVC directly.
    # This branch is not normally expected for the current
    # UHD Blu-ray backlog, but keeps the script safe.

    Invoke-Native $FfmpegPath @(
        "-hide_banner",
        "-y",
        "-i", $SourceHevc,
        "-frames:v", "$OriginalFrames",
        "-c:v", "hevc_nvenc",
        "-profile:v", "main10",
        "-preset", $NVENCPreset,
        "-cq", "$CQ",
        "-rc", "vbr",
        "-b:v", "0",
        "-color_primaries", "bt2020",
        "-color_trc", "smpte2084",
        "-colorspace", "bt2020nc",
        "-f", "hevc",
        $EncodedHevc
    )

}
else {

    # --------------------------------------------------------
    # MEL:
    # Encode the BL directly.
    #
    # FEL:
    # Bake BL + EL with FelBaker, convert the result to
    # YUV420P10 BT.2020/PQ, then stream directly to FFmpeg.
    # --------------------------------------------------------

    if ($DvMode -eq "FEL") {

        $BlPy = $BlHevc.Replace("\", "/")
        $ElPy = $ElHevc.Replace("\", "/")

        # ====================================================
        # VapourSynth / FelBaker script
        #
        # This is the exact processing graph validated during
        # the 60-second FEL test:
        #
        #   BL + EL
        #       -> FelBaker
        #       -> Spline36
        #       -> YUV420P10
        #       -> BT.2020 / PQ / limited range
        #       -> vspipe Y4M output
        #
        # The paths and frame count are inserted dynamically
        # for the current film.
        # ====================================================

        $VpyContent = @"
import vapoursynth as vs

core = vs.core

# Dolby Vision Base Layer
bl = core.ffms2.Source(
    r"$BlPy",
    threads=$VapourThreads
)

# Dolby Vision Enhancement Layer (FEL)
el = core.ffms2.Source(
    r"$ElPy",
    threads=$VapourThreads
)

# Bake the FEL residual into the Base Layer.
baked = core.fel.Bake(
    bl,
    el,
    no_resample=0,
    dovi_metadata=1,
    non_parallel=0
)

# Convert the baked RGB48 result back to 10-bit 4:2:0
# suitable for HEVC Main10 / Dolby Vision P8.
converted = baked.resize.Spline36(
    format=vs.YUV420P10,
    matrix_s="2020ncl",
    transfer_s="st2084",
    primaries_s="2020",
    range_s="limited"
)

# Match the number of frames represented by the RPU.
converted[:$OriginalFrames].set_output()
"@

        Set-Content -LiteralPath $VpyPath -Value $VpyContent -Encoding utf8

        Write-Host ""
        Write-Host "Generated VapourSynth script:" -ForegroundColor DarkGray
        Write-Host $VpyPath -ForegroundColor DarkGray

        # Use a batch file because this was more reliable than
        # a PowerShell native pipe in the tested environment.
        $VspipeQuoted = '"' + $VspipePath + '"'
        $FfmpegQuoted = '"' + $FfmpegPath + '"'
        $VpyQuoted    = '"' + $VpyPath + '"'
        $OutputQuoted = '"' + $EncodedHevc + '"'

        $BatchContent = @"
@echo off
$VspipeQuoted -c y4m $VpyQuoted - | $FfmpegQuoted -hide_banner -f yuv4mpegpipe -i - -frames:v $OriginalFrames -c:v hevc_nvenc -profile:v main10 -preset $NVENCPreset -cq $CQ -rc vbr -b:v 0 -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -f hevc $OutputQuoted
exit /b %ERRORLEVEL%
"@

        Set-Content -LiteralPath $BatchPath -Value $BatchContent -Encoding ascii

        Push-Location $WorkDir
        try {
            & $env:ComSpec /c ".\encode.bat"
            $pipeExitCode = $LASTEXITCODE
        }
        finally {
            Pop-Location
        }

        if ($pipeExitCode -ne 0) {
            throw "FelBaker/NVENC pipeline failed with exit code $pipeExitCode."
        }

    }
    else {
        # MEL path
        Invoke-Native $FfmpegPath @(
            "-hide_banner",
            "-y",
            "-i", $BlHevc,
            "-frames:v", "$OriginalFrames",
            "-c:v", "hevc_nvenc",
            "-profile:v", "main10",
            "-preset", $NVENCPreset,
            "-cq", "$CQ",
            "-rc", "vbr",
            "-b:v", "0",
            "-color_primaries", "bt2020",
            "-color_trc", "smpte2084",
            "-colorspace", "bt2020nc",
            "-f", "hevc",
            $EncodedHevc
        )
    }
}

Test-FileExists -Path $EncodedHevc -Description "NVENC encoded HEVC"
Complete-CheckpointOutput -Key "encode-video" -Path $EncodedHevc
}

if ($v) {
    Write-Host "Running optional full encoded-video validation (-v)..." -ForegroundColor Yellow
    $EncodedFrames = Get-VideoFrameCount -VideoPath $EncodedHevc

    if ($EncodedFrames -ne $OriginalFrames) {
        throw "Encoded HEVC frame count ($EncodedFrames) does not match source ($OriginalFrames)."
    }

    Write-Host "Encoded HEVC validated: $EncodedFrames frames." -ForegroundColor Green
}
else {
    Write-Host "Skipping full encoded-video frame scan (use -v to enable)." -ForegroundColor DarkGray
}

# ============================================================
# STEP 7 - Add explicit BT.2020/PQ VUI metadata
#
# NVENC did not reliably write all three fields in our tests,
# so use the validated hevc_metadata bitstream filter.
# ============================================================

Write-Step -Number 7 -Message "Applying BT.2020/PQ VUI metadata..."

Invoke-Native $FfmpegPath @(
    "-hide_banner",
    "-y",
    "-i", $EncodedHevc,
    "-c:v", "copy",
    "-bsf:v", "hevc_metadata=colour_primaries=9:transfer_characteristics=16:matrix_coefficients=9",
    $TaggedHevc
)

Test-FileExists -Path $TaggedHevc -Description "Tagged HEVC"

# ============================================================
# STEP 8 - Inject converted P8 RPU
# ============================================================

Write-Step -Number 8 -Message "Injecting P8 RPU..."

if ($DvMode -eq "P8") {
    # Already-P8 source: extract its RPU and inject it into
    # the newly encoded video.
    if (-not (Test-Path -LiteralPath $P8Rpu)) {
        Invoke-Native $DoviToolPath @(
            "extract-rpu",
            "-i", $SourceHevc,
            "-o", $P8Rpu
        )
    }
}
else {
    # P7 MEL/FEL was converted to P8 above.
}

Test-FileExists -Path $P8Rpu -Description "P8 RPU"

Invoke-Native $DoviToolPath @(
    "inject-rpu",
    "-i", $TaggedHevc,
    "-r", $P8Rpu,
    "-o", $FinalHevc
)

Test-FileExists -Path $FinalHevc -Description "Final DV HEVC"

# ============================================================
# STEP 9 - Validate RPU and video metadata
# ============================================================

Write-Step -Number 9 -Message "Validating final HEVC..."

Invoke-Native $DoviToolPath @(
    "extract-rpu",
    "-i", $FinalHevc,
    "-o", $VerifiedRpu
)

Test-FileExists -Path $VerifiedRpu -Description "Verified RPU"

$FinalInfo = Get-DoviInfo -RpuPath $VerifiedRpu
$FinalFrames = Get-RpuFrameCount -InfoText $FinalInfo

Write-Host ""
Write-Host $FinalInfo

if ($FinalInfo -notmatch 'Profile:\s+8\b') {
    throw "Final video does not contain a Profile 8 RPU."
}

if ($FinalFrames -ne $OriginalFrames) {
    throw "Final RPU frame count ($FinalFrames) does not match source ($OriginalFrames)."
}

if ($v) {
    Write-Host "Running optional full final-video frame scan (-v)..." -ForegroundColor Yellow
    $FinalVideoFrames = Get-VideoFrameCount -VideoPath $FinalHevc

    if ($FinalVideoFrames -ne $OriginalFrames) {
        throw "Final video frame count ($FinalVideoFrames) does not match source ($OriginalFrames)."
    }

    if ($FinalVideoFrames -ne $FinalFrames) {
        throw "Final video frame count ($FinalVideoFrames) does not match final RPU ($FinalFrames)."
    }

    Write-Host "Final video/RPU frame counts match: $FinalVideoFrames frames." -ForegroundColor Green
}
else {
    Write-Host "Skipping full final-video frame scan (use -v to enable)." -ForegroundColor DarkGray
}

$ProbeLines = & $FfprobePath `
    "-v", "error" `
    "-select_streams", "v:0" `
    "-show_entries", "stream=width,height,pix_fmt,color_range,color_space,color_transfer,color_primaries,r_frame_rate" `
    "-of", "default=noprint_wrappers=1" `
    $FinalHevc 2>&1

$ProbeExitCode = $LASTEXITCODE

if ($ProbeExitCode -ne 0) {
    throw "ffprobe failed while validating the final HEVC."
}

$ProbeText = $ProbeLines -join [Environment]::NewLine

Write-Host ""
Write-Host $ProbeText

$RequiredMetadata = @(
    "pix_fmt=yuv420p10le",
    "color_range=tv",
    "color_space=bt2020nc",
    "color_transfer=smpte2084",
    "color_primaries=bt2020"
)

foreach ($Required in $RequiredMetadata) {
    if ($ProbeText -notmatch [regex]::Escape($Required)) {
        throw "Required video metadata was not found: $Required"
    }
}

Write-Host ""
Write-Host "Final HEVC RPU and colour-metadata validation passed." -ForegroundColor Green

# ============================================================
# STEP 10 - Remux original non-video tracks + new video
# ============================================================

Write-Step -Number 10 -Message "Creating final MKV..."

Invoke-Native $MkvMergePath @(
    "-o", $OutputMkv,
    "--no-video", $SourceMkv,
    $FinalHevc
)

Test-FileExists -Path $OutputMkv -Description "Final MKV"

# Validate the actual MKV rather than only the elementary stream.
$FinalMkvRpu = Join-Path $WorkDir "final_MKV_RPU.bin"

Invoke-Native $DoviToolPath @(
    "extract-rpu",
    "-i", $OutputMkv,
    "-o", $FinalMkvRpu
)

$FinalMkvInfo = Get-DoviInfo -RpuPath $FinalMkvRpu
$FinalMkvFrames = Get-RpuFrameCount -InfoText $FinalMkvInfo

if ($FinalMkvInfo -notmatch 'Profile:\s+8\b') {
    throw "Final MKV does not contain a Profile 8 RPU."
}

if ($FinalMkvFrames -ne $OriginalFrames) {
    throw "Final MKV RPU frame count ($FinalMkvFrames) does not match source ($OriginalFrames)."
}

Write-Host ""
if (-not $Checkpoint.CompletedActions.Contains("conversion-success")) { $Checkpoint.CompletedActions.Add("conversion-success") }
Save-Checkpoint

$ConversionFinish = Get-Date
$ConversionDuration = $ConversionFinish - $ConversionStart

$DurationText = "{0:00}:{1:00}:{2:00}" -f `
    [int][Math]::Floor($ConversionDuration.TotalHours), `
    $ConversionDuration.Minutes, `
    $ConversionDuration.Seconds
	
Write-Host "============================================================" -ForegroundColor Green
Write-Host " SUCCESS" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "Started : $($ConversionStart.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Host "Source : $SourceMkv"
Write-Host "Output : $OutputMkv"
Write-Host "Mode   : $DvMode"
Write-Host "Frames : $FinalMkvFrames"
Write-Host "CQ     : $CQ"
Write-Host "Preset : $NVENCPreset"
Write-Host "Finished: $($ConversionFinish.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Host "Duration: $DurationText (HH:MM:SS)"
Write-Host "============================================================" -ForegroundColor Green

# ============================================================
# Cleanup
#
# Cleanup only happens after every validation step has passed.
# If anything fails earlier, the work directory and checkpoint are left intact.
# On the next run, only checkpointed outputs that still exist are reused.
# ============================================================

if (-not $KeepIntermediates) {

    Write-Host ""
    Write-Host "Cleaning intermediate files..." -ForegroundColor Yellow

    $TempFiles = @(
        $SampleRpu,
        $OriginalRpu,
        $SourceHevc,
        $BlHevc,
        $ElHevc,
        $P7Carrier,
        $P8Carrier,
        $P8Rpu,
        $VpyPath,
        $BatchPath,
        $EncodedHevc,
        $TaggedHevc,
        $FinalHevc,
        $VerifiedRpu,
        $FinalMkvRpu,
        $CheckpointPath
    )

    foreach ($Temp in $TempFiles) {
        Remove-TempFile $Temp
    }

    # Remove the now-empty per-film work directory.
    if (Test-Path -LiteralPath $WorkDir -PathType Container) {
        $Remaining = @(Get-ChildItem -LiteralPath $WorkDir -Force)

        if ($Remaining.Count -eq 0) {
            Remove-Item -LiteralPath $WorkDir -Force
        }
        else {
            Write-Host "Warning: some files remain in $WorkDir" -ForegroundColor Yellow
        }
    }

    Write-Host "Cleanup complete." -ForegroundColor Green
}
else {
    Write-Host ""
    Write-Host "Intermediates retained in:" -ForegroundColor Yellow
    Write-Host $WorkDir
}

Write-Host ""

}
finally {
    # ES_CONTINUOUS without ES_SYSTEM_REQUIRED clears this script's request.
    $null = [DVPowerManagement]::SetThreadExecutionState([uint32]([long]2147483648))
    Write-Host "Windows sleep prevention released." -ForegroundColor DarkGray
}
