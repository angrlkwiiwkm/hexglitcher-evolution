# Build with: pyinstaller --noconfirm packaging/pyinstaller/hexglitcher.spec
from pathlib import Path
import hashlib
import json
import os
import platform
import re
import subprocess
import sys

project = Path(SPECPATH).resolve().parents[1]
source_root = project / "packaging" / "ffmpeg"
machine = platform.machine().lower().replace("amd64", "x86_64").replace("aarch64", "arm64")
if sys.platform == "win32":
    target = f"windows-{machine}"
elif sys.platform == "darwin":
    target = f"macos-{machine}"
elif sys.platform.startswith("linux"):
    target = f"linux-{machine}"
else:
    raise SystemExit(f"Unsupported FFmpeg packaging platform: {sys.platform}/{machine}")

extension = ".exe" if sys.platform == "win32" else ""
asset_dir = source_root / target
ffmpeg = Path(os.environ.get("HEXGLITCHER_FFMPEG", asset_dir / f"ffmpeg{extension}")).expanduser()
ffprobe_env = os.environ.get("HEXGLITCHER_FFPROBE")
ffprobe = Path(ffprobe_env).expanduser() if ffprobe_env else ffmpeg.parent / f"ffprobe{extension}"
licenses = Path(os.environ.get("HEXGLITCHER_FFMPEG_LICENSES", asset_dir / "LICENSES.txt")).expanduser()
build_info = Path(os.environ.get("HEXGLITCHER_FFMPEG_BUILD_INFO", asset_dir / "BUILD_INFO.json")).expanduser()
required = (ffmpeg, ffprobe, licenses, build_info)
missing = [str(path) for path in required if not path.is_file()]
if missing:
    raise SystemExit(
        "A self-contained build requires matching FFmpeg, FFprobe, license notices, "
        "and build metadata. Missing: " + ", ".join(missing)
    )

try:
    metadata = json.loads(build_info.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as exc:
    raise SystemExit(f"Invalid FFmpeg build metadata {build_info}: {exc}") from exc
if metadata.get("target") != target:
    raise SystemExit(f"FFmpeg metadata target must be {target!r}.")

def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

for key, binary in (("ffmpeg_sha256", ffmpeg), ("ffprobe_sha256", ffprobe)):
    expected_hash = metadata.get(key, "")
    if not re.fullmatch(r"[0-9a-fA-F]{64}", expected_hash):
        raise SystemExit(f"FFmpeg build metadata must contain a SHA-256 in {key!r}.")
    actual_hash = sha256(binary)
    if actual_hash.lower() != expected_hash.lower():
        raise SystemExit(f"SHA-256 mismatch for {binary}.")
    try:
        result = subprocess.run([str(binary), "-version"], capture_output=True,
                                text=True, timeout=15, check=True)
    except (OSError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"FFmpeg tool is not runnable on this build host: {binary}: {exc}") from exc
    if not result.stdout.lower().startswith(key.removesuffix("_sha256") + " version"):
        raise SystemExit(f"Unexpected executable supplied as {binary}.")
for key in ("ffmpeg_version", "source", "configuration", "license",
            "source_code_location", "linkage"):
    if not isinstance(metadata.get(key), str) or not metadata[key].strip():
        raise SystemExit(f"FFmpeg build metadata must specify {key!r}.")
if "--enable-nonfree" in metadata["configuration"].lower():
    raise SystemExit("FFmpeg builds with --enable-nonfree cannot be redistributed.")
linkage = metadata["linkage"].lower()
if linkage == "static":
    pass
elif target == "linux-x86_64" and linkage == "dynamic":
    # The Linux builder embeds FFmpeg and codec archives but uses the host's
    # glibc/system libraries dynamically. Keep this explicit and verify that
    # the runtime dependency inventory was recorded in the build metadata.
    runtime_dependencies = metadata.get("runtime_dependencies")
    if not isinstance(runtime_dependencies, dict):
        raise SystemExit("Dynamic Linux FFmpeg metadata must record runtime_dependencies.")
    for tool in ("ffmpeg", "ffprobe"):
        dependencies = runtime_dependencies.get(tool)
        if not isinstance(dependencies, list) or not dependencies:
            raise SystemExit(f"Dynamic Linux FFmpeg metadata must list {tool} runtime dependencies.")
        if any(not isinstance(item, dict) or not isinstance(item.get("name"), str)
               or not isinstance(item.get("kind"), str)
               or (item.get("path") is not None and not isinstance(item.get("path"), str))
               for item in dependencies):
            raise SystemExit(f"Invalid {tool} runtime dependency entry in FFmpeg metadata.")
else:
    raise SystemExit(f"Unsupported FFmpeg linkage model for {target}: {metadata['linkage']!r}.")
if metadata.get("nonfree_components"):
    raise SystemExit("FFmpeg metadata declares nonfree components; refusing to package.")

binaries = [
    (str(ffmpeg.resolve()), f"ffmpeg/ffmpeg{extension}"),
    (str(ffprobe.resolve()), f"ffmpeg/ffprobe{extension}"),
]
datas = [
    (str(licenses.resolve()), "licenses/ffmpeg"),
    (str(build_info.resolve()), "licenses/ffmpeg"),
]

a = Analysis(
    [str(project / "packaging" / "pyinstaller" / "entry.py")],
    pathex=[str(project / "src")],
    binaries=binaries,
    datas=datas,
    hiddenimports=[],
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.datas,
    [],
    name="HexGlitcher",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
)
if sys.platform == "darwin":
    app = BUNDLE(
        exe,
        name="HexGlitcher.app",
        icon=None,
        bundle_identifier="io.github.willbearfruits.HexGlitcher",
        info_plist={"NSHighResolutionCapable": "True"},
        codesign_identity=None,
        entitlements_file=None,
    )
