#!/usr/bin/env bash

set -euo pipefail

work=$(cd "${1:?usage: bash build-control.sh BUILD_WORKSPACE [control|baseline]}" && pwd)
profile=${2:-control}
[[ "$profile" == control || "$profile" == baseline ]] || { echo "Unknown build profile $profile" >&2; exit 2; }
jobs=${BUILD_JOBS:-3}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "BUILD_JOBS must be a positive integer" >&2; exit 2; }

builder=$(python3 - "$work/source" "$work/sources.lock.json" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

source = Path(sys.argv[1]) / "kernel_platform"
lock = json.loads(Path(sys.argv[2]).read_text())
for item in lock["aosp"]["prebuilts"]:
    destination = source / item["path"]
    actual = subprocess.check_output(["git", "-C", destination, "rev-parse", "HEAD"], text=True).strip()
    if actual != item["commit"]:
        raise SystemExit(f"Unexpected prebuilt revision in {destination}: {actual}")
if lock["stock_boot"]["lto"] != "none":
    raise SystemExit("The declared control profile does not match the stock LTO setting")
print(lock["control_builder"]["image_id"], lock["control_builder"]["source_date_epoch"])
PY
)
read -r image epoch <<< "$builder"

podman run --rm --interactive --pull=never --platform linux/amd64 --network none \
    --volume "$work:/work" "$image" /bin/bash -s -- "$jobs" "$epoch" "$profile" <<'BUILD' 2>&1 | tee "$work/$profile-build.log"
set -euo pipefail
cd /work/source/kernel_platform

# Load the release and device settings shipped in the Samsung source archive.
while IFS= read -r line; do
    if [[ "$line" =~ ^([A-Z][A-Z0-9_]*):=(.*)$ ]]; then
        export "${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"
    fi
done < common/scripts/sec_env.mk

export MODEL=e3q PROJECT_NAME=e3q REGION=eur CARRIER=openx
export TARGET_PRODUCT=gki TARGET_BOARD_PLATFORM=gki
export SOURCE_DATE_EPOCH="$2" TZ=UTC LC_ALL=C

flags=(
    --lto=none
    --jobs="$1"
    --user_kmi_symbol_lists=//msm-kernel:android/abi_gki_aarch64_qcom
    --ignore_missing_projects
)

profile=$3
if [[ "$profile" == baseline ]]; then
    install -D -m 0644 /work/kernel-config/BUILD.bazel s24_kernel_config/BUILD.bazel
    install -D -m 0644 /work/kernel-config/baseline_defconfig s24_kernel_config/baseline_defconfig
    flags+=(--notrim --defconfig_fragment=//s24_kernel_config:baseline_defconfig)
fi

tools/bazel build "${flags[@]}" \
    //common:kernel_aarch64 \
    //common:kernel_aarch64_headers \
    //common:kernel_aarch64_modules_prepare

bazel_bin=$(tools/bazel info "${flags[@]}" bazel-bin)
common="$bazel_bin/common"
kernel="$common/kernel_aarch64"
dist="/work/$profile-out/dist"
mkdir -p "$dist"
install -m 0644 "$kernel/Image" "$kernel/vmlinux" "$kernel/Module.symvers" \
    "$kernel/include/config/kernel.release" \
    "$common/kernel_aarch64_headers/kernel-headers.tar.gz" \
    "$common/kernel_aarch64_modules_prepare/modules_prepare_outdir.tar.gz" "$dist/"
install -m 0644 "$common/kernel_aarch64_config/out_dir/.config" "$dist/kernel.config"
BUILD
