#!/usr/bin/env python3
"""Stage the exact AOSP prebuilts needed by the Samsung Kleaf build."""

import argparse
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path


def git(directory, *arguments, capture=False):
    result = subprocess.run(
        ["git", "-C", directory, *arguments],
        check=True,
        stdout=subprocess.PIPE if capture else None,
        text=True,
    )
    return result.stdout.strip() if capture else None


def prepare(source, aosp, prebuilt):
    destination = source / "kernel_platform" / prebuilt["path"]
    commit = prebuilt["commit"]
    repository = f"{aosp['repository_origin']}/{prebuilt['project']}"
    sparse = prebuilt["project"] == "platform/prebuilts/clang/host/linux-x86"
    destination.mkdir(parents=True, exist_ok=True)

    if not (destination / ".git").is_dir():
        if any(destination.iterdir()):
            raise ValueError(f"expected an empty prebuilt directory: {destination}")
        git(destination, "init", "--quiet")
        git(destination, "remote", "add", "origin", repository)
    elif git(destination, "remote", "get-url", "origin", capture=True) != repository:
        raise ValueError(f"unexpected repository in {destination}")

    if sparse:
        git(destination, "config", "remote.origin.promisor", "true")
        git(destination, "config", "remote.origin.partialclonefilter", "blob:none")
        git(destination, "sparse-checkout", "set", f"clang-{aosp['clang_build']}", "kleaf")
    fetch_options = ["--no-tags", "--depth=1"]
    if sparse:
        fetch_options.append("--filter=blob:none")
    git(destination, "fetch", *fetch_options, "origin", commit)
    git(destination, "checkout", "--quiet", "--detach", commit)
    if git(destination, "rev-parse", "HEAD", capture=True) != commit:
        raise ValueError(f"prebuilt checkout did not match its lock: {destination}")
    print(f"Verified {prebuilt['path']} at {commit}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    source = args.source.resolve()
    if not (source / "kernel_platform" / "common" / "Makefile").is_file():
        parser.error(f"expected a prepared Samsung source tree: {source}")
    lock = Path(__file__).with_name("sources.lock.json")
    aosp = json.loads(lock.read_text())["aosp"]
    with ThreadPoolExecutor(max_workers=4) as executor:
        jobs = [executor.submit(prepare, source, aosp, item) for item in aosp["prebuilts"]]
        for job in jobs:
            job.result()


if __name__ == "__main__":
    main()
