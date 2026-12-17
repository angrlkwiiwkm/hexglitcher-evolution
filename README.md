# HexGlitcher Evolution

**HexGlitcher Evolution** is an experimental fork of [HexGlitcher by willbearfruits](https://github.com/willbearfruits/hexglitcher), a desktop tool for image databending and controlled glitch art. This fork builds on the original layered editor with deterministic animation modes, a disk-backed animation preview, and per-parameter Evolution rules.

The project is intended for experimentation with glitch art, procedural image manipulation, and animation. It is an actively evolving project, not a finished production application.

## Features

- **Image and video input.** Open images and supported video files. Video decoding uses OpenCV; supported codecs depend on the local OpenCV build.
- **Non-destructive editing.** Work with compositing layers, blend modes, opacity, and ordered effect stacks. Save editable `.glitch` projects.
- **Glitch effects.** The built-in library includes byte corruption and rearrangement, audio-style byte effects, file injection, PNG/JPEG operations, decoder reinterpretation, pixel sorting, channel operations, row/column displacement, and noise.
- **Presets.** Apply named Looks or generate a randomized stack with Surprise.
- **Animation modes.** Generate frames in Static, Random, or Evolution mode. Frames are index-addressable and deterministic for a fixed document and configuration, independent of request order.
- **Shared frame generation.** Preview and animation exporters use the same frame-sequence implementation, so the same settings produce matching frames.
- **Animation Preview.** Render a sequence in a worker, cache it on disk with a bounded 64 MiB in-memory LRU, then play, pause, stop, and scrub through cached frames.
- **Evolution Editor.** Define independent numeric trajectories for supported parameters on individual effect instances.
- **Export.** Save still images as PNG, JPEG, WebP, or TIFF. Export animations as GIF, a numbered PNG sequence, or MP4. GIF includes loop, dithering, and parameter-sweep options; PNG can include `animation.json` metadata. MP4 can include the source video's audio when exporting a video document.
- **Reproducibility.** Project seeds, operation identities, and animation rules are stored in `.glitch` projects. Existing projects without Evolution data remain loadable.

The app also supports byte-domain and pixel-domain effects. Byte effects operate on source data before decoding; pixel effects operate on decoded RGBA images. If corruption makes a format undecodable, the render pipeline can rasterize the source and retry the byte effects so the result remains visible.

## Animation modes

- **Static** keeps effect parameters fixed. For a still image, every generated frame is identical.
- **Random** derives repeatable per-frame values from the Base Seed, operation identity, and frame index. Existing effect-specific seeds remain part of the behavior.
- **Evolution** evaluates saved parameter rules at each frame's time. With no enabled rules, it leaves parameters unchanged.

The preview renders the sequence once to a temporary disk cache. Playback and scrubbing read cached frames rather than rendering them again. Preview settings and export settings are independent.

## Evolution Editor

Evolution rules are attached to a specific effect instance and numeric parameter. Each rule has **Min**, **Max**, **Speed**, **Behavior**, **Curve**, **Phase**, and **Enabled** settings. Supported behaviors are Ping Pong, Loop, and Random Smooth; supported curves are Linear, Sine, and Smooth. Rule trajectories are deterministic for the same project seed and rule settings, and can be evaluated directly at any frame.

### Current Evolution compatibility

Only parameters explicitly marked animatable in the effect metadata appear in the editor. The compatibility labels below match the classifications shown by the Animation Preview UI.

| Effect | Animatable parameters | Compatibility | Notes |
| --- | --- | --- | --- |
| Noise Overlay (`pixel.noise`) | `amount` | Excellent | A fixed seeded spatial noise field changes amplitude. |
| Channel Shift (`pixel.channel_shift`) | `shift_r`, `shift_g`, `shift_b` | Good | Deterministic offsets move in integer-pixel steps. |
| Row / Column Shift (`pixel.row_shift`) | `max_shift`, `rate` | Good | Random mode uses a smooth deterministic row/time field; shifts are quantized to pixels. |
| Pixel Sort (`pixel.sort`) | `low`, `high` | Limited | Threshold trajectories are independent; crossed values are swapped. Selected spans may change discretely. |
| Wrong-Width Decode (`decoder.wrong_width`) | `offset` | Limited | Width is intentionally fixed; byte offsets can change decoded layout. |
| Planar Misread (`decoder.planar`) | `shift` | Limited | Integer shifts can produce visible steps. |
| JPEG Quantize (`jpeg.quant_scale`) | `factor` | Limited | Quantization and decoded pixels may change in steps. |

Other effects and parameters do not currently expose Evolution controls. Their compatibility is reported as Unknown by the UI unless an explicit classification exists. Integer-valued parameters are rounded to integer steps; decoder effects can change abruptly between frames. See [`docs/evolution_engine.md`](docs/evolution_engine.md) for implementation and compatibility research details.

## Installation on Windows

The project metadata requires **Python 3.10 or later**. The Windows packaging workflow currently uses Python 3.12. Install Python with the Windows Python Launcher (`py`) and make sure it is available in your terminal.

From a checkout of this repository, open PowerShell and run:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -e ".[dev]"
```

Launch the GUI with:

```powershell
hexglitcher
# Or open a file directly:
hexglitcher .\test_images\test.jpg
# Run from the source tree without installing the command:
$env:PYTHONPATH = "src"
python -m hexglitcher
```

The required Python packages are declared in `pyproject.toml`; `requirements.txt` lists the runtime dependencies. The optional `perf` extra installs Numba for selected pixel-kernel acceleration:

```powershell
python -m pip install -e ".[dev,perf]"
```

### MP4 export tools

MP4 export requires **FFmpeg and FFprobe** on `PATH`. The exporter checks available encoders and offers supported software codecs in Export Animation. If the executables are installed outside `PATH`, configure `HEXGLITCHER_FFMPEG` and `HEXGLITCHER_FFPROBE` with their executable paths before launching the app. Video input decoding also depends on the codecs available in the installed OpenCV build.

## Basic workflow

1. Open an image or supported video file. For videos, the animation sequence samples source frames at the configured FPS and holds the last source frame if the sequence runs longer than the clip.
2. Duplicate the original layer, add effects from the Effects panel, then adjust the stack, blend mode, and opacity.
3. Toggle **Animation Preview** in the main toolbar.
4. Choose Static, Random, or Evolution, set the frame count/FPS/Base Seed, and click **Render Preview**. Use the integrated controls to play, pause, stop, or scrub the completed cache.
5. For Evolution, open **Evolution Editor** from the preview panel, add rules to supported effect parameters, and configure each trajectory.
6. Choose **Export Animation…** in the main toolbar. Select GIF, PNG Sequence, or MP4, configure its format-specific options, and choose the animation mode. Evolution export uses the rules saved in the current project.

Still-image export remains available through **Export**. Save and reopen a `.glitch` project to keep its layers, operation instances, source-image data, seeds, and Evolution rules editable. Video projects store a reference to the source file path rather than embedding the video.

## Known limitations

- Evolution is limited to the seven effects and parameters listed above; it does not animate every operation or categorical setting.
- GIF frame delays use centiseconds, so the UI limits export to 50 FPS for exact timing.
- Preview caches use temporary disk space for the rendered sequence. Long or high-resolution animations can take time and disk space to render/export.
- Cancellation is checked between frames; an effect already executing must finish before cancellation takes effect.
- MP4 requires compatible FFmpeg/FFprobe executables and a usable encoder. Codec availability varies by installation.
- `.glitch` projects embed image sources but reference video sources by file path; keep those video files available when reopening a project.
- This README documents Windows setup. Other operating systems have not been verified for this fork.

## Project status

This is an experimental, actively evolving fork. Animation and Evolution support are implemented, but effect compatibility varies and may be refined as the project develops. Packaging and installation should be validated on the target machine before relying on them.

## Credits and license

HexGlitcher Evolution builds on [HexGlitcher](https://github.com/willbearfruits/hexglitcher) by **willbearfruits**. The upstream project and its author are credited here; this repository retains the existing [GNU General Public License](LICENSE) and copyright notices. The project metadata identifies the license as **GPL-3.0-or-later**. No new or alternative license is introduced by this fork.

See [`CHANGELOG.md`](CHANGELOG.md) for a summary of the Evolution additions and [`docs/animation_preview.md`](docs/animation_preview.md) for more detail about preview and export behavior. The final GitHub URL and Flatpak identity are still undecided; see [`docs/repository-preparation.md`](docs/repository-preparation.md) before publishing.

## Development and tests

Install the development extra as shown above, then run the test suite from the repository root:

```powershell
$env:PYTHONPATH = "src"
python -m pytest -q
```

The core animation and Evolution modules can be tested without opening the GUI. Qt UI tests use the offscreen platform when run in CI or a headless environment.
