# Native Linux FFmpeg build

This builder produces a native Linux x86_64 `ffmpeg`/`ffprobe` pair for
HexGlitcher Evolution. It was prepared on Windows for transfer and must be run
and verified on EndeavourOS (or Arch Linux). Static review on Windows does not
prove that a Linux compilation or runtime test succeeds.

Pinned source inputs:

- FFmpeg 9.1 official release archive, verified against its detached PGP
  signature and the pinned FFmpeg release-key fingerprint in `build.sh`. The
  public key is obtained from FFmpeg's official `ffmpeg-devel.asc` URL and its
  full fingerprint is checked before signature verification.
- x264 commit `0480cb05fa188d37ae87e8f4fd8f1aea3711f7ee`; the builder exports
  that exact commit to a source archive and records its SHA-256.
- x265 4.3 release archive, pinned to commit `e9b8812` and SHA-256
  `83c53e4c8bbb8f1e33ed59e10a7d621d1d7801ca853910c3eb41f038b8ffb121`.

The FFmpeg build is GPL, enables `libx264`, `libx265`, `mpeg4`, and built-in
AAC encoding (AAC is used by existing audio-export test fixtures), retains
default demuxers/decoders, and selects MOV/MP4 plus null muxers and file/pipe
protocols. `--enable-nonfree` is never used. x264/x265 and FFmpeg's own
libraries are built as static archives and embedded in the command-line tools.
The executables dynamically link required OS runtime libraries.

`--pkg-config-flags=--static` remains enabled so pkg-config returns the static
x264/x265 archives and their private link requirements. It does not force
system libraries to link statically. The unconditional `-static` linker option
has been removed; this avoids requiring unavailable static system runtime
archives such as `libgcc_s.a` on some Arch toolchains.

## EndeavourOS packages

Install these packages manually before running the build:

```bash
sudo pacman -S --needed base-devel coreutils cmake nasm pkgconf git curl gnupg xz python
```

The script checks its commands before building and prints this package command
if anything is missing. It never invokes `sudo` or installs dependencies.

## Transfer from Windows

Copy the whole `hexglitcher-evolution` project directory to the Linux machine,
including `packaging/builders/linux/`. Do not copy Windows virtual environments
or caches; they are not needed. Open a terminal in the transferred project.

## Build and verification

The scripts discover the project root relative to their own location. Run them
with an absolute path from any working directory, or from the project root as
shown here:

```bash
bash packaging/builders/linux/build.sh
```

The project, builder work/output paths, and an explicitly configured `TMPDIR`
must contain ASCII characters. The builder checks this before starting and
prints an actionable error if a path contains non-ASCII characters. Spaces in
paths are supported.

To rebuild from clean transient build directories while reusing verified
source inputs and installed x264/x265 libraries:

```bash
bash packaging/builders/linux/build.sh --clean
```

The build script runs the verification suite before staging artifacts. To run
verification again later:

```bash
bash packaging/builders/linux/verify.sh
```

The verifier creates temporary test assets and removes its own temporary
directory on exit. It tests RGBA pipe input, all three requested video encoders,
yuv444p output for libx264/libx265 and yuv420p for FFmpeg's built-in mpeg4
encoder, MP4/MOV muxing, AAC stream copy, the FFprobe queries used by the
application, metadata, runtime linkage and executable hashes. FFmpeg 9.1's
[mpeg4 encoder advertises only yuv420p](https://github.com/FFmpeg/FFmpeg/blob/n9.1/libavcodec/mpeg4videoenc.c#L1251-L1261),
so the verifier checks its supported output format instead of requiring yuv444p.
It prints and records every `ldd` dependency, rejects unresolved or non-system dependencies,
and confirms x264/x265 and FFmpeg libraries are not loaded as shared objects.
A failed test returns a nonzero exit status; x264/x265 yuv444p checks remain
strict.

After the build succeeds, run the application's MP4 export tests with the
bundled pair selected through the existing resolver overrides:

```bash
HEXGLITCHER_FFMPEG="$PWD/packaging/ffmpeg/linux-x86_64/ffmpeg" \
HEXGLITCHER_FFPROBE="$PWD/packaging/ffmpeg/linux-x86_64/ffprobe" \
PATH="$PWD/packaging/ffmpeg/linux-x86_64:$PATH" \
PYTHONPATH=src QT_QPA_PLATFORM=offscreen \
python3 -m pytest tests/test_animation_exports.py -q
```

## Outputs and logs

Build work, pinned source archives, the pinned x264 checkout, and logs remain
under:

```text
packaging/builders/linux/work/
```

Successful output is staged at:

```text
packaging/ffmpeg/linux-x86_64/
```

It contains `ffmpeg`, `ffprobe`, `LICENSES.txt`, and `BUILD_INFO.json`. These
four files are the inputs expected by the existing PyInstaller packaging.
Retain the `work/sources` source materials, this build/verification script,
configuration recorded in `BUILD_INFO.json`, and logs for reproducibility and
GPL corresponding-source distribution. The project has not undergone a legal
compliance review, and codec patent obligations remain unresolved.

## Linux runtime compatibility

These are dynamically linked Linux executables, not distribution-independent
static binaries. They require a compatible glibc and the system libraries listed
in `BUILD_INFO.json`/`ldd` output. The metadata records the build host's glibc
version, but that is not a guarantee of compatibility with older distributions;
the actual minimum required glibc symbol version must be determined and tested
on the intended baseline. Test the binaries on the oldest supported Linux
distribution before release. Do not assume one EndeavourOS build runs on every
Linux distribution.

`packaging/pyinstaller/hexglitcher.spec` accepts `dynamic` linkage only for
`linux-x86_64`, and only when metadata lists dependencies for both executables.
It also runs the binaries on the build host. PyInstaller bundles FFmpeg and
FFprobe, not glibc or these host libraries, so the resulting application still
requires compatible Linux system libraries. Windows/macOS linkage policy is
unchanged.

To collect logs and metadata for review on Windows:

```bash
tar -czf hexglitcher-linux-ffmpeg-results.tar.gz \
  packaging/builders/linux/work/sources \
  packaging/builders/linux/work/logs \
  packaging/ffmpeg/linux-x86_64 \
  packaging/builders/linux/build.sh \
  packaging/builders/linux/verify.sh \
  packaging/builders/linux/README.md
```

Copy that archive back to the Windows project or attach it for review. Keep
source archives available with the corresponding binaries when distributing.

## Cleanup

To remove build products while preserving downloaded/verified source materials:

```bash
rm -rf -- packaging/builders/linux/work/build \
  packaging/builders/linux/work/logs \
  packaging/builders/linux/work/stage-linux-x86_64
```

The builder's `--clean` option performs that cleanup safely before a new build.
It preserves the source and prefix directories, including installed codec
libraries. Do not remove `work/prefix` if you want to reuse already built x264
and x265. The final output directory is never overwritten; move or archive an
existing output manually after reviewing it before another build.

## Retrying FFmpeg configuration

The earlier builder exported the prefix search path but neither pinned nor
passed the `PKG_CONFIG` executable. An inherited `PKG_CONFIG` override could
therefore make FFmpeg use a different tool than the manually tested
`pkg-config` command. It also set `PKG_CONFIG_LIBDIR` to only the prefix, which
replaced normal system metadata directories. The exported `PKG_CONFIG_PATH`
itself should flow through the configure subshell, so without the failed
machine's environment/log, it is not possible to determine which condition
triggered that specific run.

The builder selects the `pkg-config` executable by its resolved path, exports
the pinned prefix through `PKG_CONFIG_PATH`, clears inherited
`PKG_CONFIG_LIBDIR`/`PKG_CONFIG_SYSROOT_DIR` overrides, and passes the executable
explicitly to FFmpeg `configure`. Clearing `PKG_CONFIG_LIBDIR` is intentional:
it replaces pkg-config's standard system search directories, while the prefix
directory in `PKG_CONFIG_PATH` is searched first without hiding system metadata.
Before configure, the script runs static-resolution probes for x264 and x265 and
logs their versions and flags. If these probes fail, FFmpeg configuration does
not start and the prefix is left in place for inspection.

## Current verification status

The latest EndeavourOS run reported successful x264/x265 yuv444p encoding and
MP4/MOV/FFprobe checks. Its mpeg4 output was yuv420p, which the previous verifier
incorrectly compared against yuv444p. The verifier now checks mpeg4 using
yuv420p and retains yuv444p checks for x264/x265. The updated verifier has not
yet been rerun on EndeavourOS; native MP4/MOV and FFprobe results for mpeg4
remain to be confirmed.
