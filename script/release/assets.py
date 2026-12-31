"""Check the exact Apple Silicon release payload before upload and after download."""

import hashlib
import stat
from pathlib import Path
from zipfile import ZipFile

from source import check_info, require, version

ZIP = "air-aarch64-apple-darwin.zip"
CHECKSUM = ZIP + ".sha256"
FILES = (ZIP, CHECKSUM)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_zip(path, tag):
    version(tag)
    with ZipFile(path) as archive:
        entries = archive.infolist()
        require(sum(e.file_size for e in entries) <= 512 * 1024 * 1024, "Oversized app")
        paths = set()
        for entry in entries:
            name = entry.filename.rstrip("/")
            parts = name.split("/")
            require(not {"", ".", ".."}.intersection(parts) and "\\" not in name, "Unsafe ZIP path")
            require(parts[0] == "Air.app" or entry.filename in ("__MACOSX/", "__MACOSX/Air.app/") or
                    name == "__MACOSX/._Air.app" or name.startswith("__MACOSX/Air.app/"),
                    f"Unexpected ZIP entry {name!r}")
            require(name.casefold() not in paths, "Duplicate ZIP path")
            paths.add(name.casefold())
            require(not stat.S_ISLNK(entry.external_attr >> 16), "Unexpected link in ZIP")
        require(archive.testzip() is None, "ZIP integrity check failed")
        root = "Air.app/Contents/"
        check_info(archive.read(root + "Info.plist"), tag)
        binary = archive.getinfo(root + "MacOS/Air")
        require((binary.external_attr >> 16) & 0o111, "Missing executable bit")
        with archive.open(binary) as exe:
            # Thin Mach-O 64-bit, CPU_TYPE_ARM64. The Mac job also runs lipo and codesign.
            require(exe.read(8) == bytes.fromhex("cffaedfe0c000001"), "Expected an arm64 executable")
        require(archive.getinfo(root + "_CodeSignature/CodeResources").file_size > 0,
                "Missing signature resources")


def verify_assets(folder, tag, *, create_checksum=False):
    require(not folder.is_symlink(), "Unexpected release directory link")
    require(all(f.is_file() and not f.is_symlink() for f in folder.iterdir()), "Unexpected asset type")
    expected = {ZIP} if create_checksum else set(FILES)
    require({f.name for f in folder.iterdir()} == expected, "Unexpected release assets")
    verify_zip(folder / ZIP, tag)
    checksum = f"{digest(folder / ZIP)}  {ZIP}\n".encode()
    if create_checksum:
        with (folder / CHECKSUM).open("xb") as out:
            out.write(checksum)
    require((folder / CHECKSUM).read_bytes() == checksum, "Incorrect release checksum")


if __name__ == "__main__":
    import os
    verify_assets(Path("dist"), os.environ["GITHUB_REF_NAME"], create_checksum=True)
