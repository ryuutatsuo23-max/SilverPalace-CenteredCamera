"""Build and validate the release ZIP locally. No network or game files needed."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).absolute().parent
BUILD = ROOT / "build"
NAME = "CenteredCamera-V6.16.4-Install.zip"
MOD = "Files/ue4ss/Mods/CenteredCamera/"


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
        "LICENSE.txt": "LICENSE",
        "README.txt": "PackageReadme.txt",
        "Files/dwmapi.dll": "runtime/dwmapi.dll",
        "Files/ue4ss/UE4SS.dll": "runtime/UE4SS.dll",
        "Files/ue4ss/LICENSE": "runtime/LICENSE",
        "Files/ue4ss/UE4SS-settings.ini": "UE4SS-settings.ini",
        MOD + "Scripts/main.lua": "main.lua",
        MOD + "menu-v6164.dll": "build/menu-v6164.dll",
        MOD + "enabled.txt": "enabled.txt",
        MOD + "centered-v6157.dll": "build/centered-v6157.dll",
    }
    data = {rel: (ROOT / src).read_bytes() for rel, src in files.items()}
    data["Files/ue4ss/Mods/mods.txt"] = b"CameraUnlock : 0\r\n"
    return data


def archive(data, name, v5=None, v614=None, v6141=None, v6157=None):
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
        for archive_path, version, expected, files in (
            (v5, "v5", "2446dd603ca3de49c350bf5758f2da606da4fbf719f5853a8a634407d4d03ac5",
             ("centered-v5.dll",)),
            (v614, "v614", "e10aa496a8f2ca9ba5eb060494bb27843aeee710cfa10514c548708e0549c994",
             ("centered-v614.dll", "menu-v614.dll")),
            (v6141, "v6141", "5c1589a71d86d545274a515b2324ab35050ab7dd911bd828f368003a19a370d3",
             ("centered-v614.dll", "menu-v6141.dll")),
            (v6157, "v6157", "4f191f720b2f2ff26d2a628c9a20e5c68926328857b9c4caa2b6194e7288d084",
             ("centered-v6157.dll", "menu-v6151.dll")),
        ):
            if not archive_path:
                continue
            if digest(Path(archive_path).read_bytes()) != expected:
                raise ValueError(f"Expected the original {version} installer ZIP")
            legacy = work / version
            legacy.mkdir()
            with zipfile.ZipFile(archive_path) as old:
                for file in ("Scripts/main.lua", *files):
                    (legacy / Path(file).name).write_bytes(old.read(MOD + file))
                (legacy / "UE4SS-settings.ini").write_bytes(old.read("Files/ue4ss/UE4SS-settings.ini"))
        subprocess.run(args, check=True, cwd=BUILD)
        os.replace(temp, out)
    checksum = f"{digest(out.read_bytes())}  {name}\n"
    target(name + ".sha256").write_bytes(checksum.encode("ascii"))
    print(checksum.strip(), out.stat().st_size, "bytes")


if __name__ == "__main__":
    archive(payload(), NAME, *sys.argv[1:])
