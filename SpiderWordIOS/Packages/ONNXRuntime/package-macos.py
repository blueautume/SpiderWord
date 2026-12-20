"""Rebuild onnxruntimeMac.xcframework.zip on macOS with the Xcode command-line tools.

Download the official package from https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.32.0
and run: python3 package-macos.py microsoft.ml.onnxruntime.1.32.0.nupkg
"""

import argparse
import hashlib
import plistlib
import subprocess
import tempfile
import zipfile
from pathlib import Path


def package(nupkg, output):
    name = "onnxruntimeMac"
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(nupkg) as archive:
        framework = Path(tmp) / f"{name}.framework"
        version = framework / "Versions" / "A"
        for directory in ("Headers", "Modules", "Resources"):
            (version / directory).mkdir(parents=True)
        (framework / "Versions/Current").symlink_to("A")
        for item in (name, "Headers", "Modules", "Resources"):
            (framework / item).symlink_to(f"Versions/Current/{item}")

        data = archive.read("runtimes/osx-arm64/native/libonnxruntime.dylib")
        if hashlib.sha256(data).hexdigest() != "21ff304871400e846a30c8a1165d15173add56598afb45f98227e2dfc716a497":
            raise ValueError("Unexpected ONNX Runtime macOS binary")
        executable = version / name
        executable.write_bytes(data)
        executable.chmod(0o755)
        for entry in archive.namelist():
            if entry.startswith("build/native/include/") and not entry.endswith("/"):
                (version / "Headers" / Path(entry).name).write_bytes(archive.read(entry))
        (version / "Modules/module.modulemap").write_text(
            f'framework module {name} {{\n    header "onnxruntime_c_api.h"\n    export *\n}}\n'
        )
        info = {
            "CFBundleExecutable": name,
            "CFBundleIdentifier": "com.lihao.spiderword.onnxruntime",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": name,
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": "1.32.0",
            "CFBundleVersion": "1.32.0",
            "CFBundleSupportedPlatforms": ["MacOSX"],
            "LSMinimumSystemVersion": "14.0",
        }
        (version / "Resources/Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(["install_name_tool", "-id", f"@rpath/{name}.framework/Versions/A/{name}", executable], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", framework], check=True)
        xcframework = Path(tmp) / f"{name}.xcframework"
        subprocess.run(["xcodebuild", "-create-xcframework", "-framework", framework, "-output", xcframework], check=True)
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", xcframework, output], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("nupkg", type=Path)
    args = parser.parse_args()
    package(args.nupkg, Path(__file__).with_name("onnxruntimeMac.xcframework.zip"))
