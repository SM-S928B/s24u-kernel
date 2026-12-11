#!/usr/bin/env bash

set -euo pipefail

work=$(cd "${1:?usage: bash verify-control.sh BUILD_WORKSPACE [control|baseline]}" && pwd)
profile=${2:-control}
[[ "$profile" == control || "$profile" == baseline ]] || { echo "Unknown build profile $profile" >&2; exit 2; }
dist="$work/$profile-out/dist"
source="$work/source/kernel_platform"
scratch=$(mktemp -d "$dist/.verify.XXXXXX")
trap 'rm -r "$scratch"' EXIT

metadata=$(python3 - "$work/sources.lock.json" <<'PY'
import json
import sys
from pathlib import Path

stock = json.loads(Path(sys.argv[1]).read_text())["stock_boot"]
print(*(stock[key] for key in (
    "kernel_release", "config", "vmlinux_exports", "header_version",
    "os_version", "os_patch_level", "image_bytes",
)))
PY
)
read -r release stock_config stock_exports header os_version patch_level partition_bytes <<< "$metadata"

python3 - "$dist/Image" "$scratch/embedded.config" "$release" <<'PY'
import gzip
import sys
from pathlib import Path

image = Path(sys.argv[1]).read_bytes()
if image[56:60] != b"ARM\x64":
    raise SystemExit("Expected an uncompressed ARM64 kernel Image")
if b"Linux version " + sys.argv[3].encode() + b" " not in image:
    raise SystemExit("The kernel Image has a different release string than stock")
start = image.index(b"IKCFG_ST") + len(b"IKCFG_ST")
end = image.index(b"IKCFG_ED", start)
Path(sys.argv[2]).write_bytes(gzip.decompress(image[start:end]))
PY

test "$(cat "$dist/kernel.release")" = "$release"
expected_config="$work/$stock_config"
export_args=("$work/$stock_exports" "$dist/Module.symvers")
if [[ "$profile" == baseline ]]; then
    expected_config="$scratch/expected.config"
    cp "$work/$stock_config" "$expected_config"
    bash "$source/common/scripts/config" --file "$expected_config" \
        --disable MODULE_SIG_PROTECT --disable TRIM_UNUSED_KSYMS --undefine UNUSED_KSYMS_WHITELIST
    export_args+=(--require-added)
    printf 'Expected baseline changes\n'
    python3 "$source/common/scripts/diffconfig" "$work/$stock_config" "$expected_config"
fi
for config in "$expected_config" "$dist/kernel.config"; do
    changes=$(python3 "$source/common/scripts/diffconfig" "$config" "$scratch/embedded.config")
    if [[ -n "$changes" ]]; then
        printf 'Config differences against %s:\n%s\n' "$config" "$changes" >&2
        exit 1
    fi
done
printf 'Kernel release %s matches stock and embedded Kconfig matches the %s profile.\n' "$release" "$profile"
python3 "$work/check-stock-exports.py" "${export_args[@]}"

boot="boot-$profile-unsigned.img"
python3 "$source/tools/mkbootimg/mkbootimg.py" --header_version "$header" \
    --os_version "$os_version" --os_patch_level "$patch_level" \
    --kernel "$dist/Image" --output "$scratch/$boot"
# Samsung's stock boot format places this marker after the aligned kernel payload.
printf '%s' 'SEANDROIDENFORCE' >> "$scratch/$boot"
size=$(wc -c < "$scratch/$boot")
if (( size > partition_bytes )); then
    printf 'Boot image size %s exceeds the stock boot image size %s.\n' "$size" "$partition_bytes" >&2
    exit 1
fi

cd "$dist"
sha256sum Image vmlinux kernel.release kernel.config Module.symvers kernel-headers.tar.gz \
    modules_prepare_outdir.tar.gz > "$scratch/SHA256SUMS"
(cd "$scratch" && sha256sum "$boot") >> "$scratch/SHA256SUMS"
mv "$scratch/$boot" "$dist/$boot"
mv "$scratch/SHA256SUMS" SHA256SUMS
printf 'Packaged %s bytes as %s.\n' "$((size))" "$dist/$boot"
