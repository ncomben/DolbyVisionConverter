# Dolby Vision Converter (DVC)

Dolby Vision Converter (DVC) is a planned Windows desktop application
for preparing high-quality, compressed MKV versions of personally owned
UHD Blu-ray films while preserving Dolby Vision dynamic HDR metadata and
the original audio and subtitle experience wherever the source and
processing workflow allow.

The project is being designed around reliability, preservation and
recoverability. It is intended to automate a technically involved
conversion process, manage sequential batches of films, retain complete
queue/activity history for later analysis, and recover safely from
interruptions during long-running conversions.

## Project Background and Objectives

I am a Windows power user with an established collection of UHD Blu-ray
films containing Dolby Vision and other advanced HDR formats.

I have previously ripped my own discs, removed the disc encryption and
converted the contents into MKV containers so that I can enjoy them
through an NVIDIA Shield TV Pro or an equivalent network media streaming
device.

When preparing these MKV files, I aim to preserve the original viewing
experience as closely as possible:

-   Extract all English-language audio tracks, including lossless Dolby
    Atmos, DTS:X or equivalent multichannel audio, alongside a selection
    of supporting lossless and compressed audio tracks.
-   Extract all subtitle tracks and, where possible, embed forced
    subtitles for non-English dialogue.
-   Preserve Dolby Vision dynamic HDR metadata, including the
    information required for scene-by-scene or frame-by-frame HDR
    presentation.
-   Preserve equivalent advanced HDR formats, such as HDR10+, wherever
    supported by the source and conversion workflow.

The original UHD film files are often extremely large. Maintaining a
substantial film collection at original disc sizes is impractical for my
media server, so I want to produce high-quality compressed versions
without sacrificing the benefits of the original HDR presentation.

In particular, I want to retain Dolby Vision's dynamic metadata rather
than simply converting the video to conventional HDR10 or another static
HDR format.

I have a significant number of films to process. Video conversion,
particularly when handling Dolby Vision Full Enhancement Layer (FEL)
sources, can be computationally intensive and take several hours per
film.

I therefore want a dedicated Windows application that can reliably
automate this process, manage multiple conversions, recover safely from
interruptions and operate unattended for extended periods without being
affected by normal Windows behaviour such as system sleep.

The application should prioritise conversion quality, preservation of
the original audio, subtitle and HDR characteristics, reliability and
recoverability over raw conversion speed.

## Project Objectives

DVC is intended to:

-   Provide a straightforward Windows desktop interface for adding
    individual MKV files or folders of films to a conversion queue.
-   Identify the source Dolby Vision profile and select the appropriate
    processing path.
-   Convert supported Dolby Vision Profile 7 sources to Dolby Vision
    Profile 8 while retaining the dynamic metadata.
-   Preserve the required audio, subtitle and other relevant MKV streams
    during processing and remuxing.
-   Use hardware-accelerated video encoding where appropriate to produce
    high-quality compressed output.
-   Process films sequentially, with queue management and progress
    reporting suitable for long-running jobs.
-   Validate outputs before treating a conversion as successful.
-   Retain checkpoints, intermediate files and diagnostics when a
    conversion fails or is interrupted, so that work can be investigated
    or safely resumed.
-   Maintain separate Queue History with configurable retention (all
    batches or the last X batches; default three), full per-film Activity
    history and a configurable storage location.
-   Avoid modifying source files or silently overwriting existing output
    files.
-   Keep the application, its configuration and conversion history local
    to the user's Windows environment.

## Current Scope and Compatibility

The initial conversion scope is focused on Dolby Vision Profile 7
sources:

-   **Profile 7 MEL (Minimum Enhancement Layer):** process using the
    agreed MEL conversion path.
-   **Profile 7 FEL (Full Enhancement Layer):** process using the agreed
    FEL conversion path.
-   **Profile 8:** recognise as already being in the target profile and
    skip conversion.

The intended output naming convention is `<source name>_P8.mkv`, placed
alongside the source MKV.

HDR10+ is a broader project objective, but support for it is not yet
established by the currently defined Dolby Vision MEL/FEL-to-Profile 8
conversion pipeline. It must be assessed and specified separately before
being treated as a supported capability.

Actual compatibility will depend on the source material, the versions
and capabilities of the external processing tools, and the validation
criteria established by the project. The objectives above describe the
intended behaviour; they should not be read as a claim that these
capabilities are already implemented.

## Design Priorities

The agreed normal validation approach prioritises fast metadata and
container checks, track-preservation comparison and Dolby Vision RPU
extraction/parsing. It deliberately avoids a second full video decode on
the normal conversion path. Detailed commands, frame-count conventions
and numerical tolerances remain technical verification tasks.

The project will be developed with the following priorities:

1.  **Preservation:** retain Dolby Vision dynamic metadata and the
    desired audio, subtitle and container characteristics wherever
    supported.
2.  **Quality:** favour high-quality output over maximising conversion
    speed.
3.  **Reliability:** handle external process failures, cancellation,
    storage limitations and application shutdown safely.
4.  **Recoverability:** checkpoint meaningful stages and validate
    existing work before reusing it.
5.  **Transparency:** provide clear progress, status and diagnostics
    without hiding failures.
6.  **Safety:** never overwrite source media, and do not silently
    discard incomplete conversion data.
7.  **Maintainability:** keep the conversion engine modular and separate
    from the Windows user interface.

## Project Status

DVC is currently in the requirements and design stage. The core product
behaviour, queue model, storage/recovery policies, validation approach
and reporting/history expectations have been discussed and are being
consolidated into the functional specification. The next planned step is
a Codex audit of the README and functional requirements to identify
contradictions, omissions, technical risks and unsupported assumptions.
The audit must not implement the application.

The existing PowerShell conversion workflow remains the behavioural
reference for the initial implementation and will be used to verify
parity on representative MEL and FEL sources. Application updates are
not to be installed while a queue is in progress; an unprocessed queue
export/import facility is intended to provide a simple way to transfer
not-yet-started work between DVC versions.

No feature should be considered implemented or supported solely because
it appears in this README. The detailed functional specification and
subsequent implementation and test results will define the application's
actual capabilities.
