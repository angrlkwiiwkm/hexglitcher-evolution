#!/usr/bin/env bash
# Functional smoke tests for the staged native Linux FFmpeg/FFprobe pair.
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd -P)"
BIN_DIR="${1:-$PROJECT_ROOT/packaging/ffmpeg/linux-x86_64}"
BIN_DIR="$(cd -- "$BIN_DIR" && pwd -P)"
FFMPEG="$BIN_DIR/ffmpeg"
FFPROBE="$BIN_DIR/ffprobe"
INFO="$BIN_DIR/BUILD_INFO.json"

die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || die "Run verification on native Linux x86_64."
[[ -x "$FFMPEG" ]] || die "Missing executable: $FFMPEG"
[[ -x "$FFPROBE" ]] || die "Missing executable: $FFPROBE"
[[ -s "$INFO" ]] || die "Missing build metadata: $INFO"
command -v python3 >/dev/null 2>&1 || die "python3 is required for verification fixtures."
command -v sha256sum >/dev/null 2>&1 || die "sha256sum is required."
command -v ldd >/dev/null 2>&1 || die "ldd is required."

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hexglitcher-ffmpeg-verify.XXXXXXXX")"
[[ -n "$TMP_DIR" && -d "$TMP_DIR" && "$TMP_DIR" == "${TMPDIR:-/tmp}/hexglitcher-ffmpeg-verify."* ]] || die "Unsafe temporary directory."
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

"$FFMPEG" -version
"$FFPROBE" -version
"$FFMPEG" -buildconf

encoder_list="$TMP_DIR/encoders.txt"
"$FFMPEG" -hide_banner -encoders > "$encoder_list"
for encoder in libx264 libx265 mpeg4 aac; do
    grep -Eq "[[:space:]]${encoder}[[:space:]]" "$encoder_list" || die "Encoder missing: $encoder"
    pass "encoder available: $encoder"
done

# Generate deterministic RGBA input with Python, pipe it into FFmpeg exactly
# as HexGlitcher does, and assert that the encoded stream is truly yuv444p.
make_rgba() {
    python3 - "$1" <<'PY'
import sys
width = height = 64
frames = int(sys.argv[1])
frame = bytearray(width * height * 4)
for y in range(height):
    for x in range(width):
        pos = (y * width + x) * 4
        frame[pos:pos + 4] = bytes((x * 3 % 256, y * 5 % 256, (x + y) % 256, 255))
sys.stdout.buffer.write(frame * frames)
PY
}

probe_video() {
    local file="$1" expected_frames="$2" expected_pix_fmt="$3"
    "$FFPROBE" -v error -count_frames -show_streams -show_format -of json "$file" > "$TMP_DIR/probe.json"
    python3 - "$TMP_DIR/probe.json" "$expected_frames" "$expected_pix_fmt" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
video = next((stream for stream in data.get("streams", []) if stream.get("codec_type") == "video"), None)
if video is None:
    raise SystemExit("FFprobe found no video stream")
if int(video.get("nb_read_frames", -1)) != int(sys.argv[2]):
    raise SystemExit(f"wrong frame count: {video.get('nb_read_frames')}")
if video.get("pix_fmt") != sys.argv[3]:
    raise SystemExit(f"wrong pixel format: {video.get('pix_fmt')} (expected {sys.argv[3]})")
if not data.get("format", {}).get("format_name"):
    raise SystemExit("FFprobe did not report format metadata")
PY
}

for encoder in libx264 libx265 mpeg4; do
    log_file="$TMP_DIR/${encoder}.log"
    expected_pix_fmt=yuv444p
    if [[ "$encoder" == mpeg4 ]]; then
        # FFmpeg 9.1's built-in MPEG-4 Part 2 encoder advertises YUV420P only.
        expected_pix_fmt=yuv420p
    fi
    if ! make_rgba 2 | "$FFMPEG" -hide_banner -loglevel error -y \
        -f rawvideo -pix_fmt rgba -s 64x64 -r 2 -i pipe:0 -frames:v 2 \
        -c:v "$encoder" -pix_fmt "$expected_pix_fmt" -f null - 2>"$log_file"; then
        cat "$log_file" >&2
        die "$encoder failed RGBA-to-$expected_pix_fmt encoding."
    fi
    pass "$encoder accepts RGBA pipe input and produces $expected_pix_fmt in the null smoke test"

    for muxer in mp4 mov; do
        output="$TMP_DIR/${encoder}.${muxer}"
        if ! make_rgba 2 | "$FFMPEG" -hide_banner -loglevel error -y \
            -f rawvideo -pix_fmt rgba -s 64x64 -r 2 -i pipe:0 -frames:v 2 \
            -c:v "$encoder" -pix_fmt "$expected_pix_fmt" -movflags +faststart \
            -f "$muxer" "$output" 2>"$log_file"; then
            cat "$log_file" >&2
            die "$encoder could not write $muxer output."
        fi
        probe_video "$output" 2 "$expected_pix_fmt" || die "FFprobe checks failed for $encoder/$muxer output."
        pass "$encoder $muxer output and FFprobe frame/format inspection"
    done
done

# Build an AAC source container, then copy its audio stream into video output.
# This mirrors the application mapping/copy workflow without audio re-encoding.
"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=440:duration=1' \
    -c:a aac -b:a 64k "$TMP_DIR/source-audio.mov"
make_rgba 2 | "$FFMPEG" -hide_banner -loglevel error -y \
    -f rawvideo -pix_fmt rgba -s 64x64 -r 2 -i pipe:0 \
    -i "$TMP_DIR/source-audio.mov" -map 0:v:0 -map '1:a:0?' \
    -c:v libx264 -pix_fmt yuv444p -frames:v 2 -c:a copy -movflags +faststart \
    -f mp4 "$TMP_DIR/audio-copy.mp4"
"$FFPROBE" -v error -select_streams a:0 -show_entries stream=codec_type,codec_name \
    -of json "$TMP_DIR/audio-copy.mp4" > "$TMP_DIR/audio.json"
python3 - "$TMP_DIR/audio.json" <<'PY'
import json, sys
streams = json.load(open(sys.argv[1], encoding="utf-8")).get("streams", [])
if not streams or streams[0].get("codec_type") != "audio" or streams[0].get("codec_name") != "aac":
    raise SystemExit(f"AAC audio stream not copied correctly: {streams!r}")
PY
probe_video "$TMP_DIR/audio-copy.mp4" 2 yuv444p || die "Output verification failed after audio copy."
pass "AAC source audio copied into MP4 and detected by FFprobe"

# Exercise the exact application audio-presence query.
audio_detect="$($FFPROBE -v error -select_streams a:0 -show_entries stream=codec_type -of csv=p=0 "$TMP_DIR/audio-copy.mp4")"
[[ "$audio_detect" == audio ]] || die "Application-style audio stream detection returned '$audio_detect'."
pass "application-style FFprobe audio detection"

python3 - "$INFO" "$FFMPEG" "$FFPROBE" <<'PY'
import json, pathlib, subprocess, sys

info = json.load(open(sys.argv[1], encoding="utf-8"))
expected = info.get("runtime_dependencies", {})
system_roots = ("/usr/lib/", "/usr/lib64/", "/lib/", "/lib64/")

for key, binary_arg in (("ffmpeg", sys.argv[2]), ("ffprobe", sys.argv[3])):
    binary = pathlib.Path(binary_arg)
    result = subprocess.run(["ldd", str(binary)], text=True, capture_output=True, check=False)
    output = (result.stdout + result.stderr).strip()
    print(f"Runtime dependencies for {binary.name} (ldd):\n{output}")
    if "not found" in output or "not a dynamic executable" in output.lower() or "statically linked" in output.lower():
        raise SystemExit(f"Expected a dynamically linked executable with all dependencies resolved: {binary}")

    dependencies = []
    for line in output.splitlines():
        line = line.strip()
        if not line:
            continue
        if "=>" in line:
            name, rhs = (part.strip() for part in line.split("=>", 1))
            path = rhs.split()[0]
            if path == "not":
                raise SystemExit(f"Unresolved runtime dependency: {line}")
            item = {"name": name, "path": path, "kind": "shared-system-library"}
        elif line.startswith("linux-vdso"):
            item = {"name": line.split()[0], "path": None, "kind": "kernel-provided"}
        elif line.startswith("/"):
            path = line.split()[0]
            item = {"name": pathlib.Path(path).name, "path": path, "kind": "system-loader"}
        else:
            raise SystemExit(f"Could not parse ldd dependency: {line}")

        name = item["name"].lower()
        if any(library in name for library in (
            "libx264.so", "libx265.so", "libavcodec.so", "libavformat.so", "libavutil.so",
        )):
            raise SystemExit(f"FFmpeg/x264/x265 must be embedded from static archives: {item}")
        if item["path"] is not None:
            resolved = str(pathlib.Path(item["path"]).resolve())
            if not resolved.startswith(system_roots):
                raise SystemExit(f"Dependency is outside standard Linux system library paths: {item}")
        dependencies.append(item)

    if not any(item["path"] is not None for item in dependencies):
        raise SystemExit(f"No dynamic runtime dependencies found for {binary}")
    if info.get(f"{key}_linkage") != "dynamic" or dependencies != expected.get(key):
        raise SystemExit(f"{binary.name} linkage/dependency metadata does not match the actual ldd output")
    print(f"PASS: {key} has resolved system dependencies recorded in BUILD_INFO.json")

python3 - "$INFO" "$FFMPEG" "$FFPROBE" <<'PY'
import hashlib, json, pathlib, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
for key, path in (("ffmpeg_sha256", pathlib.Path(sys.argv[2])),
                  ("ffprobe_sha256", pathlib.Path(sys.argv[3]))):
    hasher = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            hasher.update(chunk)
    digest = hasher.hexdigest()
    if digest.lower() != str(info.get(key, "")).lower():
        raise SystemExit(f"SHA-256 mismatch for {path.name}: {digest}")
print("PASS: executable SHA-256 values match BUILD_INFO.json")
PY

printf '\nAll Linux FFmpeg verification checks passed. Temporary test files will now be removed.\n'
