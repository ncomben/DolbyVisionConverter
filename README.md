# Dolby Vision Converter (DVC)

Dolby Vision Converter (DVC) is a planned Windows desktop application
for preparing high-quality, compressed MKV versions of personally owned
UHD Blu-ray films while preserving Dolby Vision dynamic HDR metadata and
the original audio and subtitle experience wherever the source and
processing workflow allow.

The project is being designed around reliability, preservation and
recoverability. It is intended to automate a technically involved
video-conversion process, manage sequential batches of films, retain
complete queue/activity history for later analysis, and recover safely
from interruptions during long-running conversions.

## Project Background and Objectives

I am a Windows power user with an established collection of UHD Blu-ray
films containing Dolby Vision and other advanced HDR formats.

I have previously ripped my own discs, removed the disc encryption and
converted the contents into MKV containers so that I can enjoy them
through an NVIDIA Shield TV Pro or an equivalent network media streaming
device.

The source MKVs may already have been prepared before they are given to
DVC. That earlier preparation can include selecting audio and subtitle
tracks. DVC itself is a video-only conversion operation: it must preserve
all non-video streams and relevant MKV metadata present in the source,
without filtering, selecting, embedding or transforming audio/subtitle
tracks. This includes all audio and subtitle tracks, chapters,
attachments, track order and associated metadata wherever technically
possible.

The broader media-library objective is to preserve Dolby Vision dynamic
HDR metadata and other advanced HDR characteristics. HDR10+ support is
not established by the current DVC conversion pipeline and must be
specified separately before being treated as supported.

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
-   Preserve every non-video stream and relevant MKV metadata present in
the source during video processing and remuxing; DVC does not perform
track selection or preparation.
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

-   **Profile 7 MEL (Minimum Enhancement Layer):** first supported
    conversion path and the focus of the initial usable application.
-   **Profile 7 FEL (Full Enhancement Layer):** planned for a later
    development phase, after the WinForms UI and update mechanism are
    operational. Until implemented, report as unsupported/not ready; do
    not misreport it as a missing dependency.
-   **Profile 8:** recognise as already being in the target profile and
    skip without conversion, validation or conversion log/performance
    data collection. Only DVC recovery of its own interrupted conversion
    may perform targeted Recovery Validation.

The initial release supports source MKVs containing exactly one video
track. A source with multiple video tracks is marked **Unavailable** with
reason code `MultipleVideoTracksUnsupported`; DVC does not choose a track
or attempt conversion. It records the video-track inventory and available
technical details in queue-level Activity and the Queue Report, creates
no per-film conversion work directory, and continues with the next item.
Unavailable items remain eligible for Outstanding Work Export and a
future version may allow a linked retry.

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

Conversion Validation is performed for DVC conversions before output
publication and commit. It prioritises metadata/container checks,
source-to-output track preservation, video-property/frame-count checks
and Dolby Vision RPU extraction/parsing. It deliberately avoids a second
full video decode. Profile 8 inputs are skipped and are not independently
validated. Exact tool commands, frame-count conventions and numerical
tolerances remain technical verification tasks.

The project will be developed with the following priorities:

1.  **Preservation:** retain Dolby Vision dynamic metadata and preserve
    every non-video stream and relevant container characteristic present
    in the source; DVC is video-only and does not select tracks.
2.  **Quality:** favour high-quality output over maximising conversion
    speed.
3.  **Reliability:** handle external process failures, cancellation,
    storage limitations and application shutdown safely.
4.  **Recoverability:** checkpoint meaningful stages and use targeted
    Recovery Validation only for DVC-owned artifacts from an interrupted
    conversion before reusing them. Profile 8 source files are skipped;
    arbitrary existing Profile 8 files are not independently validated.
5.  **Transparency:** provide clear progress, status and diagnostics
    without hiding failures.
6.  **Safety:** never overwrite source media, and do not silently
    discard incomplete conversion data.
7.  **Maintainability:** keep the conversion engine modular and separate
    from the Windows user interface.

## Project Status

DVC is in the requirements and design stage. The existing PowerShell
workflow remains unchanged and is the behavioral reference for initial
MEL parity. The C# application is not yet implemented. The initial release
is MEL-first, does not convert Profile 8 sources, and treats multi-video
track MKVs as unsupported input. Technical research and implementation
verification remain required for the items identified in the Functional
Requirements.

The existing PowerShell conversion workflow remains unchanged and is
the behavioural reference for the initial MEL implementation. MEL will
be delivered first. The planned sequence is engine/infrastructure and
dummy-step testing, MEL conversion and validation, WinForms UI, update
mechanism/service, then FEL conversion and validation. Until FEL is
implemented, FEL sources are reported as unsupported/not ready.

Application updates are not installed while unfinished queue work or
recovery data exists. Unstarted queues use Queue Export/Import. Paused,
interrupted or partially processed queues use a separate Outstanding
Work Export containing Pending/unprocessed, Failed, Interrupted and
Unavailable items. Cancelled and completed items are excluded. Exported
items are reprocessed from the beginning in the new version; no
checkpoint, intermediate or prior attempt state is migrated. Completed
films and their history/report data are preserved.

Update checks occur only when the user selects **Check for Updates** in
App Information; installer download requires a separate **Download
Installer** action. The application remains usable offline, and
update-service failure does not block local operation.

## Privacy and diagnostics

DVC operates independently. It does not automatically transmit telemetry,
usage information or diagnostic reports. Users may select **Export
Diagnostic Report**, review and confirm its contents, and email the export
manually to the author. Reports exclude source filenames/paths, film
titles and Windows usernames by default, including values embedded in
diagnostic messages or tool output. They never contain media, credentials,
access tokens or secrets. DVC does not send email, launch an email client,
upload reports or transmit diagnostics automatically.

Support email: `[AUTHOR_SUPPORT_EMAIL — to be supplied]`

Project website: `[PROJECT_WEBSITE_URL — to be supplied]`

No feature should be considered implemented or supported solely because
it appears in this README. The detailed functional specification and
subsequent implementation and test results will define the application's
actual capabilities.

## Agreed operational behavior

Queue History Pending records are kept in persistent Local AppData, separate from the configurable working root and disposable per-film folders. Failed/Unavailable items remain immutable history; correction/retry creates a new linked attempt. Outstanding Work Export includes Pending, Failed, Interrupted and Unavailable items, but excludes Cancelled and completed items. Terminate preserves an interrupted attempt for recovery. Cancel affects only the active film: it commits the cancellation report/diagnostics, cleans disposable intermediates and continues the queue; Cancelled work is not resumable. Outstanding Work Export does not retire local recovery data unless it has been verified and the user explicitly confirms retirement before updating. Profile 8 classification diagnostics are retained in queue-level Activity while Profile 8 remains a no-conversion skip.
