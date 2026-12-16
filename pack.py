"""Build and validate the release ZIP locally. No network or game files needed."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).absolute().parent
BUILD = ROOT / "build"
NAME = "CenteredCamera-V5-Windows-x64.zip"
MOD = "Files/ue4ss/Mods/CenteredCamera/"
SOURCE = ("camera.cpp", "test.cpp", "main.lua", "test_lua.py", "Setup.cs", "SetupTests.cs",
          "UE4SS-settings.ini", "enabled.txt", "PackageReadme.txt", "build.ps1", "pack.py",
          "README.md", "LICENSE", ".gitattributes", ".gitignore")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def target(name):
    path = (BUILD / name).absolute()
    if path.parent != BUILD or path.resolve() != path or path.is_symlink() or path.is_junction():
        raise ValueError(f"Unexpected output path {path}")
    return path


def payload():
    files = {
        "Setup.exe": "build/Setup.exe",
        "README.txt": "PackageReadme.txt",
        "LICENSE.txt": "LICENSE",
        "Files/dwmapi.dll": "runtime/dwmapi.dll",
        "Files/ue4ss/UE4SS.dll": "runtime/UE4SS.dll",
        "Files/ue4ss/LICENSE": "runtime/LICENSE",
        "Files/ue4ss/UE4SS-settings.ini": "UE4SS-settings.ini",
        MOD + "Scripts/main.lua": "main.lua",
        MOD + "enabled.txt": "enabled.txt",
        MOD + "centered-v5.dll": "build/centered-v5.dll",
    }
    files.update({"Source/" + name: name for name in SOURCE})
    data = {rel: (ROOT / src).read_bytes() for rel, src in files.items()}
    data["Files/ue4ss/Mods/mods.txt"] = b"CameraUnlock : 0\r\n"
    return data


def archive(data, name, live=None):
    data = data.copy()
    data["SHA256SUMS.txt"] = "".join(
        f"{digest(data[p])}  {p}\n" for p in sorted(data)
    ).encode("ascii")
    out = target(name)
    with tempfile.TemporaryDirectory(dir=BUILD, prefix="camera-test-") as work:
        work = Path(work)
        if work.resolve().parent != BUILD or work.is_junction():
            raise ValueError("Unexpected test folder")
        temp = work / name
        with zipfile.ZipFile(temp, "x") as z:
            for rel, content in sorted(data.items()):
                if ".." in rel or "\\" in rel or ":" in rel or rel.startswith("/"):
                    raise ValueError(rel)
                item = zipfile.ZipInfo(rel, (2026, 12, 16, 0, 0, 0))
                item.create_system = 0
                item.external_attr = 32
                z.writestr(item, content, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        with zipfile.ZipFile(temp) as z:
            if sorted(data) != sorted(z.namelist()) or any(z.read(p) != b for p, b in data.items()):
                raise ValueError("ZIP verification failed")
            z.extractall(work)
        args = [BUILD / "SetupTests.exe", work]
        if live:
            args.append(live)
        subprocess.run(args, check=True, cwd=BUILD)
        os.replace(temp, out)
    checksum = f"{digest(out.read_bytes())}  {name}\n"
    target(name + ".sha256").write_bytes(checksum.encode("ascii"))
    print(checksum.strip(), out.stat().st_size, "bytes")


if __name__ == "__main__":
    archive(payload(), NAME)
