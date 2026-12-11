# Galaxy S24 Ultra kernel

This project builds the boot kernel and an external-module kit for the Samsung Galaxy S24 Ultra SM-S928B (`e3q`). The current firmware baseline is `S928BXXS6EZK1`, with Linux 6.1.162 and Samsung's stock no-LTO configuration. See [PLAN.md](PLAN.md) for the completed checks and the pending phone test.

Git tracks the build scripts, [source lock](sources.lock.json), and stock config and export baselines. Keep Samsung archives, stock images, generated artifacts, and signing keys outside Git. The current stock image is in the extracted AP directory under `/Users/Shared`.

## Build a locked revision

Use the `android-kernel` Lima guest with Rosetta, Podman, Git, Python 3.12, and the pinned `linux/amd64` builder. Run these commands from the project checkout on the Mac. Use a new guest directory for each clean build so the previous build and its logs remain available.

```bash
guest_dir=s24u-kernel-S928BXXS6EZK1
limactl shell android-kernel -- bash -c 'mkdir -- "$HOME/$1"' bash "$guest_dir"
git archive HEAD | limactl shell android-kernel -- bash -c 'tar -xf - -C "$HOME/$1"' bash "$guest_dir"
limactl copy ../SM-S928B_kernel.zip "android-kernel:$guest_dir/"
limactl shell android-kernel
```

In Lima, prepare the Samsung source and AOSP prebuilts. The build itself runs with networking disabled.

```bash
cd ~/s24u-kernel-S928BXXS6EZK1
python3 prepare-source.py SM-S928B_kernel.zip source
python3 prepare-prebuilts.py source
bash build-control.sh "$PWD"
set -o pipefail
bash verify-control.sh "$PWD" | tee control-verify.log
(cd control-out/dist && sha256sum -c SHA256SUMS)
```

The build writes `control-build.log` and stages the kernel, config, headers, prepared build tree, and `Module.symvers` in `control-out/dist`. The verification script compares the image's embedded config, release, and built-in exports with the stock baseline. It then packages `boot-control-unsigned.img` and writes the checksums in `SHA256SUMS`. The original `boot.img` is only used when measuring or refreshing the stock baseline.

To build the modded baseline from the same inputs, pass `baseline` to both scripts. This applies [the GKI module config fragment](kernel-config/baseline_defconfig) and disables export trimming. The boot image and matching module kit are staged in `baseline-out/dist`.

```bash
bash build-control.sh "$PWD" baseline
set -o pipefail
bash verify-control.sh "$PWD" baseline | tee baseline-verify.log
(cd baseline-out/dist && sha256sum -c SHA256SUMS)
```

The build requires the exact `control_builder.image_id` from the lock. If that image is unavailable, restore it from an existing builder or rebuild [Containerfile](Containerfile) with the locked base image and Ubuntu package snapshot. Set `BASE_IMAGE` and `UBUNTU_SNAPSHOT` from `builder_base` and mount the guest's `/etc/ssl/certs/ca-certificates.crt` at `/run/ubuntu-snapshot-ca.pem` in `podman build`. Use `--platform linux/amd64` and the locked `source_date_epoch` as `--timestamp` for the current recipe. Inspect the resulting image ID before building. A different ID is an input change to review and record in the lock.

## Build on GitHub Actions

Run [Build kernel](.github/workflows/build-kernel.yml) manually from the Actions tab and choose `baseline` or `control`. It uses a native x86-64 Ubuntu 24.04 runner and the same pinned, offline Podman build as Lima. Download the boot image, matching module kit, and `SHA256SUMS` from the workflow's artifacts. The build and verification logs are uploaded separately. Workflow runs on the private repo use its Actions allowance.

The `vendor/samsung` branch tracks pristine Samsung drops. The job fetches the firmware tag pinned by `samsung.git_tag`, checks its commit, and verifies the exported tree against the SHA-256 captured from the original archives. Use the same tag to compare drops in Git. The builder OCI archive lives in the private release identified by `github_actions.inputs_release`. The job verifies its download hash and loaded image ID. AOSP prebuilts are cached by the [source lock](sources.lock.json). Each job compiles in a fresh workspace for comparison with a clean Lima build.

For a new source drop, rebuild the pristine tree from Samsung's archives, commit that snapshot on `vendor/samsung`, and tag it `osrc/<firmware>`. Record the tag and commit in the lock before dispatching the workflow. Reuse the existing builder archive if the builder still matches the lock. Keep the AP boot image and signing keys local.

## Update to a new Samsung source drop

1. **Identify the matching firmware.** Get Samsung's source archive and locate the matching AP `boot.img`. Read Samsung's instructions to identify the base, any overlay, and the reference compiler. Record the archive members in apply order and hash each nested ZIP and kernel tarball. [Current source lock](sources.lock.json)
2. **Refresh the stock baseline.** Measure the boot image hash, kernel release, image and payload sizes, header version, OS version, and patch level. Extract the config with Samsung's `common/scripts/extract-ikconfig`. On macOS use `LC_ALL=C sh /path/to/extract-ikconfig /path/to/boot.img`. Capture the built-in vmlinux exports from the same stock kernel, including CRC, export type, and namespace, and record both baseline file hashes in the lock. Export extraction is a manual step in the current workflow. [Current stock baseline](PLAN.md#1-verify-and-pin-the-stock-baseline)
3. **Lock the clean source tree and toolchain.** Update `sources.lock.json` and reconstruct the tree in a new guest directory using `prepare-source.py`. For the initial reconstruction of a new drop, remove the previous `merged_tree_sha256` from the candidate lock after filling in the new archive hashes. Record the digest printed by the script and confirm it with a clean extraction before building. Check the reference Clang and AOSP prebuilt commits against the new source instructions and manifest. Update pins where the new source requires it. If Samsung changes the archive layout, update the importer to match that layout before accepting the new lock.
4. **Build the control first.** Build from the new lock and stock config. The current script supports the no-LTO baseline. If Samsung changes LTO mode or the GKI target, update the build invocation to match the new stock profile. Compare the new control against its own firmware's config and export table. Compile a small external module with that build's prepared tree and `Module.symvers`, and verify its release and imported CRCs.
5. **Record the phone result.** Test boot, storage, Wi-Fi, Bluetooth, mobile data, audio, and camera with the matching firmware's driver partitions. Record the commit and artifact checksum with the outcome in [PLAN.md](PLAN.md). Use a hardware-verified Git tag once the phone passes. Compare hashes from two clean builds with stable signing inputs before recording bit-for-bit reproducibility.
6. **Reapply any project changes after the control passes.** Keep each change in its own commit and repeat the export and device checks. Build external modules against the kit from the exact release they will run on.
