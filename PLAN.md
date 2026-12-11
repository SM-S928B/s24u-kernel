# Independent Galaxy S24 Ultra kernel

Build a boot-image-only custom kernel for the Galaxy S24 Ultra SM-S928B (`e3q`) on One UI 9.0 firmware `S928BXXS6EZK1`. Keep Samsung’s stock driver partitions and produce a matching kit for out-of-tree modules. Build locally in Lima from Samsung’s source and build tooling. Bushman’s repository is a reference for prior measurements only.

See [README.md](README.md) for clean builds and Samsung source updates.

## Milestones

### 0. Create the project

**Complete.** The local Git repository tracks the build scripts, input lock, stock baseline, and documentation. Work through the milestones in order and record the evidence before advancing.

### 1. Verify and pin the stock baseline

**Complete.** The extracted Samsung source is in `../SM-S928B_kernel_extracted/EZK1-kernel`. Samsung’s instructions specify the `S928BXXU6EZIF` base and the `S928BXXS6EZK1` overlay. The source specifies Clang `r487747c` and Android 14 GKI 6.1 KMI generation 11.

The [source lock](sources.lock.json) records hashes for the Samsung base and overlay and the exact AOSP prebuilt commits selected from the [Android 14 GKI manifest](https://android.googlesource.com/kernel/manifest/+/044de8a1852fcf7cba788c633baf538e440f4f82/default.xml). The [source preparation script](prepare-source.py) verified and reconstructed both archives in Lima and recorded the merged source digest before adding build dependencies. The Ubuntu `linux/amd64` base image ran successfully through Rosetta in Lima. The full builder uses the pinned base image and a dated Ubuntu package snapshot.

- **Stock image verified.** The `boot.img` in the extracted `S928BXXS6EZK1` AP directory in `/Users/Shared` carries Samsung’s AVB footer and the matching `6.1.162-android14-11-34343818-abS928BXXS6EZK1` banner. Its [embedded config](stock-S928BXXS6EZK1.config) confirms `CONFIG_LTO_NONE=y`. The [export table](stock-S928BXXS6EZK1.vmlinux.symvers) contains 8,346 symbols and CRCs read from the compiled kernel. The image stays in its existing directory.
- Use the existing firmware files for recovery. Before any on-device changes, verify the phone’s build and boot partition size and confirm that a recovery image is available. ADB reported no connected device during setup.
- The [prebuilt preparation script](prepare-prebuilts.py) fetched and verified all eight pinned AOSP repositories. The pinned builder ran the exact Android Clang 17.0.2 (`r487747c`, build `10087095`) in Lima with networking disabled.

**Acceptance:** verified stock config and boot image, plus a complete build input lock.

### 2. Build and verify the control kernel

**Built and verified locally. Phone validation is pending.** The [control build script](build-control.sh) runs Samsung’s `//common:kernel_aarch64` and module preparation targets in the pinned container with `--lto=none` and networking disabled. The Lima instance is `android-kernel`, with the build in `~/s24u-kernel-build`.

The first build used Samsung’s `pineapple gki` wrapper. Its graph included the separate Qualcomm kernel and driver images. The control build now selects the GKI kernel directly and keeps the Qualcomm KMI symbol list from the wrapper. The original run ended when the VM was stopped for the rename. Its log is `~/s24u-kernel-build/pineapple-wrapper-build.log`.

The control build finished locally in about 35 minutes after the restart. The build log is `artifacts/control/control-build.log` on the Mac.

- The built `Image` has the stock release string and its embedded config matches stock with zero Kconfig differences. All 8,346 built-in stock exports match by CRC, export type, and namespace. There were zero missing, changed, or added built-in exports. See `artifacts/control/control-verify.log`.
- A fresh offline container used the prepared build tree, the built `Module.symvers`, and the built `vmlinux` to compile an AArch64 module with BTF. Its release and its `module_layout` CRC matched the control build. See `artifacts/control/control-module-smoke.log`.
- The [verification script](verify-control.sh) packaged a 38,146,064-byte unsigned v4 boot image with the stock header settings, `14.0.0` and patch level `2026-11`. It adds the stock 16-byte `SEANDROIDENFORCE` marker directly after the page-aligned kernel payload. The packaging update preserved every byte before the marker. `artifacts/control/boot-control-unsigned.img` has SHA-256 `59f44b9845f1951f7ee594900fbe2f25609e52a4471650e8d02a95bfe8741dab`.
- The build generated a module-signing certificate with fingerprint `9d21f730f7fd375b89cb1e510f182506fa676be53fb0db8dae34f4d0de6a30e0`. The stock fingerprint is `b3b2bc99e5cd490deb6b93c9f4482059458289a9ee999a7203aeb5020873892a`. Stock module loading still needs a phone check. Comparing two clean builds requires stable signing inputs.

**Acceptance:** compare the built config and the CRC, export type, and namespace for each stock driver dependency. Check that the image fits the boot partition. Verify boot, storage, Wi-Fi, Bluetooth, camera, and audio on the phone with its existing driver partitions and setup. Match hashes from two clean builds before labeling the artifacts reproducible.

### 3. Broaden module support

Disable export trimming as the sole new kernel change. Retain module versioning, CFI, GPL-only export restrictions, the driver layout, and the control build’s loading policy. Rebuild OpenZFS to identify remaining compatibility work.

**Acceptance:** preserve the control build’s stock driver ABI and hardware behavior. Load and unload an external test module that imports a restored symbol. Record the OpenZFS result in this file.

### 4. Evaluate ThinLTO

If the stock build uses another mode, build an otherwise identical ThinLTO variant. Compare image size, peak build memory, boot time, and stock driver and external-module behavior. Promote ThinLTO only if the same compatibility checks pass and measurements show a benefit. Keep the stock LTO mode available as a fallback.

## Build artifacts

The full control build and module kit are in `~/s24u-kernel-build/control-out/dist` on `android-kernel`. All files passed the check against `SHA256SUMS` there. The Mac project holds the unsigned boot image, its checksum, and the logs in `artifacts/control`.

## References

- [Samsung source instructions](../SM-S928B_kernel_extracted/Samsung-README/S928BXXS6EZK1_kernel.txt)
- [Android kernel ABI monitoring](https://source.android.com/docs/core/architecture/kernel/abi-monitor)
- [Linux external module build documentation](https://docs.kernel.org/kbuild/modules.html)
- [LLVM ThinLTO documentation](https://clang.llvm.org/docs/ThinLTO.html)
