# Galaxy S24 Ultra kernel

This project builds a baseline boot image and an external-module kit for the Samsung Galaxy S24 Ultra SM-S928B (`e3q`). The baseline targets `S928BXXS6EZK1` with Linux 6.1.162 and Clang ThinLTO. It disables GKI module signature protection and keeps untrimmed exports. The current revision includes compatibility changes for a separately patched `init_boot`. See [PLAN.md](PLAN.md) for build and phone validation status.

## GitHub Releases

Get `boot-baseline-thin-unsigned.img`, `s24u-kernel-module-kit.tar.gz`, and `SHA256SUMS` from the same release. Kernel release tags use `kernel-<lowercase firmware>-<short commit>`. The boot image is for the `boot` partition. The root manager supplies the separately patched `init_boot` from the matching firmware. [GitHub Releases](https://github.com/SM-S928B/s24u-kernel/releases)

Publishing a kernel release confirms that the build passed the automated configuration, kernel release string, export compatibility, and boot image packaging checks. Phone validation is recorded separately in [PLAN.md](PLAN.md). See [Validate on the phone](#validate-on-the-phone) for the device checks.

Build external modules with the kit and patched `source/kernel_platform/common` tree from the same kernel build. The separate OpenZFS project uses the matching kit to build its kernel modules. [OpenZFS for the Galaxy S24 Ultra](https://github.com/SM-S928B/s24u-openzfs)

## Build a locked revision

Git tracks the build scripts, [source lock](sources.lock.json), and stock config and export baselines. Keep local Samsung archives, stock images, generated artifacts, and signing keys outside Git.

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
bash build-kernel.sh "$PWD"
set -o pipefail
bash verify-kernel.sh "$PWD" | tee baseline-thin-verify.log
(cd baseline-thin-out/dist && sha256sum -c --strict SHA256SUMS)
```

The build applies [the GKI module config fragment](kernel-config/baseline_defconfig) and [the module loader and modpost patch](kernel-patches/allow-non-gpl-imports.patch), writes `baseline-thin-build.log`, and stages the kernel, config, headers, prepared build tree, and `Module.symvers` in `baseline-thin-out/dist`. The verifier checks [the expected config delta](kernel-config/baseline.diffconfig), including the exact ThinLTO settings, stock kernel release, and built-in export compatibility. It packages `boot-baseline-thin-unsigned.img` and writes `SHA256SUMS`. The original `boot.img` supplies the reference measurements when refreshing the firmware lock.

The config fragment disables Samsung uH, DEFEX, and FIVE. Turning off uH also disables RKP and KDP. Turning off FIVE disables PROCA. The loader allows modules with a non-GPL-compatible license to import GPL-only exports. The matching `modpost` warns about those imports and continues the build. Export classifications and proprietary module taint reporting still apply.

The build requires the exact `builder.image_id` from the lock. If that image is unavailable, restore it from an existing builder or rebuild [Containerfile](Containerfile) with the locked base image and Ubuntu package snapshot. Set `BASE_IMAGE` and `UBUNTU_SNAPSHOT` from `builder_base` and mount the guest's `/etc/ssl/certs/ca-certificates.crt` at `/run/ubuntu-snapshot-ca.pem` in `podman build`. Use `--platform linux/amd64` and the locked `source_date_epoch` as `--timestamp` for the current recipe. Inspect the resulting image ID before building. A different ID is an input change to review and record in the lock.

## Iterate in Lima

Run `BUILD_INCREMENTAL=1 bash build-kernel.sh "$PWD"` in the same prepared guest workspace, then run the usual verification and checksum commands. Kleaf persists the Kbuild objects under `source/kernel_platform/out/incremental/cache` on Lima's virtual disk. The first incremental build populates the cache. Later builds can reuse objects whose source, headers, config, and compiler inputs are unchanged. Config and toolchain changes can still trigger a broad rebuild. Use one build at a time per workspace. The default command and GitHub Actions use the sandboxed build with separate Bazel state.

## Build on GitHub Actions

The [Build kernel](.github/workflows/build-kernel.yml) workflow runs on every push to `main`. It builds the commit at the tip of the push on a native x86-64 Ubuntu 24.04 runner using the same pinned, offline Podman build as Lima. When the automated checks pass, it publishes a [GitHub release](#github-releases). The module kit contains the files from `baseline-thin-out/dist` and their build checksums.

For an artifact-only build, start the workflow manually from the Actions tab and clear **Publish the verified kernel to GitHub Releases**. The Actions artifacts contain the build output and separate build and verification logs.

The `vendor/samsung` branch tracks pristine Samsung drops. The job fetches the firmware tag pinned by `samsung.git_tag`, checks its commit, and verifies the exported tree against the SHA-256 captured from the original archives. Use the same tag to compare drops in Git. The builder OCI archive lives in the release identified by `github_actions.inputs_release`. The job verifies its download hash and loaded image ID. AOSP prebuilts are cached by the [source lock](sources.lock.json). Each job compiles in a fresh workspace for comparison with a clean Lima build.

For a new source drop, rebuild the pristine tree from Samsung's archives, commit that snapshot on `vendor/samsung`, and tag it `osrc/<firmware>`. Push the vendor tag and record it and its commit in the lock before pushing the lock update to `main`. Reuse the existing builder archive if the builder still matches the lock. Keep the AP boot image and signing keys local.

## Validate on the phone

1. **Capture a healthy boot.** Record the build commit, boot image SHA-256, firmware, and loaded kernel release. `uname -r` tracks Samsung's release for module compatibility, so record the artifact checksum separately. Save the full kernel log soon after boot, while early driver messages are still in the ring buffer.
2. **Exercise hardware and power management.** Check Wi-Fi reconnect and throughput, Bluetooth audio, mobile data and a call, cameras, audio and mic, S Pen hover and input, storage, and USB charging. Repeat the checks after screen-off idle and wake. Watch for unusual overnight drain, heat, and spontaneous reboots during normal use.
3. **Review events near the test time.** In `dmesg`, look for `Unknown symbol`, `disagrees about version`, module signature or key errors, and repeated probe or firmware-load failures. Also review kernel warnings with stack traces, oopses, watchdogs, subsystem resets, and storage or I/O errors. Use `logcat` or the bug report to check for Android service or HAL restarts, crashes, and failures that coincide with kernel messages. Compare findings with a capture from the last healthy baseline on the same firmware, with the same apps and modules where practical.
4. **Check external module loading.** Compile a small module against the kit from the exact image under test. Have it import a restored symbol, then load it on the phone, check `/proc/modules` and the kernel log, and unload it if the module and kernel support unloading. Record build and load results separately.

With ADB and an approved root shell, run these after boot. Save another set immediately after any symptom using different filenames.

```bash
adb shell uname -a > baseline-uname.txt
adb shell cat /proc/modules > baseline-modules.txt
adb shell 'su -c dmesg' > baseline-dmesg.txt
adb logcat -b all -d > baseline-logcat.txt
```

Without ADB or root, take a bug report in **Developer options → Take bug report**. With ADB, use `adb bugreport baseline-bugreport.zip`. Look for `KERNEL LOG` where available and correlate it with system logs and the time of the test. [Android bug report documentation](https://developer.android.com/studio/debug/bug-report)

After an unexpected reboot, capture the bug report promptly and check for `LAST KMSG`. With root, `adb shell 'su -c "ls -l /sys/fs/pstore"'` lists any retained crash records. Copy any `dmesg-ramoops*` or `console-ramoops*` files before another reboot. Availability depends on the device's pstore backend and how it reset. [Linux ramoops documentation](https://docs.kernel.org/admin-guide/ramoops.html)

## Update to a new Samsung source drop

1. **Identify the matching firmware.** Get Samsung's source archive and locate the matching AP `boot.img`. Read Samsung's instructions to identify the base, any overlay, and the reference compiler. Record the archive members in apply order and hash each nested ZIP and kernel tarball. [Current source lock](sources.lock.json)
2. **Refresh the stock baseline.** Measure the boot image hash, kernel release, image and payload sizes, header version, OS version, and patch level. Extract the config with Samsung's `common/scripts/extract-ikconfig`. On macOS use `LC_ALL=C sh /path/to/extract-ikconfig /path/to/boot.img`. Capture the built-in vmlinux exports from the same stock kernel, including CRC, export type, and namespace, and record both baseline file hashes in the lock. Export extraction is a manual step in the current workflow. [Current stock baseline](PLAN.md#1-verify-and-pin-the-stock-baseline)
3. **Lock the clean source tree and toolchain.** Update `sources.lock.json` and reconstruct the tree in a new guest directory using `prepare-source.py`. For the initial reconstruction of a new drop, remove the previous `merged_tree_sha256` from the candidate lock after filling in the new archive hashes. Record the digest printed by the script and confirm it with a clean extraction before building. Check the reference Clang and AOSP prebuilt commits against the new source instructions and manifest. Update pins where the new source requires it. If Samsung changes the archive layout, update the importer to match that layout before accepting the new lock.
4. **Build the baseline.** Update the baseline changes and expected config delta for the new stock reference. Verify that the new source supports the ThinLTO build and preserves stock export compatibility. Compile a small external module with that build's prepared tree and `Module.symvers`, and verify its release and imported CRCs.
5. **Record the phone result.** Run the [phone validation checks](#validate-on-the-phone) with the matching firmware's driver partitions. Record the commit and artifact checksum with the outcome in [PLAN.md](PLAN.md). Use a hardware-verified Git tag once the phone passes. Compare hashes from two clean builds with stable signing inputs before recording bit-for-bit reproducibility. For later changes or variants, repeat these checks against the known-good baseline.
