#!/usr/bin/env python3
"""Reconstruct the Samsung kernel source from the locked base and overlay."""

import argparse
import hashlib
import json
import shutil
import tarfile
import tempfile
from pathlib import Path
from zipfile import ZipFile


def copy_verified(archive, member, destination, expected_sha256):
    digest = hashlib.sha256()
    with archive.open(member) as source, destination.open("wb") as output:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
            output.write(chunk)
    if digest.hexdigest() != expected_sha256:
        raise ValueError(f"SHA-256 mismatch for {member}")


def extract_kernel(payload, source, overlay):
    with tarfile.open(payload, "r:gz") as archive:
        for member in archive:
            if overlay:
                name = Path(member.name)
                if name == Path("Kernel") and member.isdir():
                    continue
                member = member.replace(name=name.relative_to("Kernel").as_posix())
            archive.extract(member, path=source, filter="tar")


def source_digest(source):
    digest = hashlib.sha256()
    for path in sorted(source.rglob("*")):
        name = path.relative_to(source).as_posix()
        if path.is_symlink():
            entry = [name, "symlink", str(path.readlink())]
        elif path.is_file():
            with path.open("rb") as data:
                content = hashlib.file_digest(data, "sha256").hexdigest()
            entry = [name, "file", bool(path.stat().st_mode & 0o111), content]
        else:
            continue
        digest.update(json.dumps(entry, ensure_ascii=True, separators=(",", ":")).encode())
        digest.update(b"\n")
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()

    lock_path = Path(__file__).with_name("sources.lock.json")
    samsung = json.loads(lock_path.read_text())["samsung"]
    destination = args.destination.resolve()
    if destination.exists() or args.destination.is_symlink():
        parser.error(f"destination already exists: {destination}")
    destination.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(dir=destination.parent) as temporary:
        work = Path(temporary)
        source = work / "source"
        source.mkdir()
        with ZipFile(args.archive) as outer:
            for index, item in enumerate(samsung["archives_in_apply_order"]):
                inner_zip = work / "samsung.zip"
                payload = work / "kernel.tar.gz"
                copy_verified(outer, item["zip_member"], inner_zip, item["zip_sha256"])
                with ZipFile(inner_zip) as inner:
                    copy_verified(inner, item["kernel_tar_member"], payload, item["kernel_tar_sha256"])
                extract_kernel(payload, source, overlay=index > 0)
                inner_zip.unlink()
                payload.unlink()
                print(f"Verified and extracted {item['firmware']}", flush=True)

        if not (source / "kernel_platform" / "common" / "Makefile").is_file():
            raise ValueError("extraction did not produce the Samsung kernel source tree")
        digest = source_digest(source)
        expected = samsung.get("merged_tree_sha256")
        if expected and digest != expected:
            raise ValueError(f"reconstructed source SHA-256 mismatch: {digest}")
        shutil.move(source, destination)
        print(f"Reconstructed source SHA-256: {digest}")


if __name__ == "__main__":
    main()
