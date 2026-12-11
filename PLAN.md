# Independent Galaxy S24 Ultra kernel

Build a boot-image-only custom kernel for the Galaxy S24 Ultra SM-S928B (`e3q`) on One UI 9.0 firmware `S928BXXS6EZK1`. Keep Samsung’s stock driver partitions and produce a matching kit for out-of-tree modules. Build from Samsung’s source and build tooling in Lima or on native x86-64 GitHub Actions. Bushman’s repository is a reference for prior measurements only.

See [README.md](README.md) for clean builds and Samsung source updates.

## Milestones

### 0. Create the project

**Complete.** The local Git repository tracks the build scripts, input lock, stock baseline, and documentation. Work through the milestones in order and record the evidence before advancing.

### 1. Verify and pin the stock baseline

**Complete.** The extracted Samsung source is in `../SM-S928B_kernel_extracted/EZK1-kernel`. Samsung’s instructions specify the `S928BXXU6EZIF` base and the `S928BXXS6EZK1` overlay. The source specifies Clang `r487747c` and Android 14 GKI 6.1 KMI generation 11.

The [source lock](sources.lock.json) records hashes for the Samsung base and overlay and the exact AOSP prebuilt commits selected from the [Android 14 GKI manifest](https://android.googlesource.com/kernel/manifest/+/044de8a1852fcf7cba788c633baf538e440f4f82/default.xml). The [source preparation script](prepare-source.py) verified and reconstructed both archives in Lima and recorded the merged source digest before adding build dependencies. The Ubuntu `linux/amd64` base image ran successfully through Rosetta in Lima. The full builder uses the pinned base image and a dated Ubuntu package snapshot.

The `vendor/samsung` branch tracks pristine imports. GitHub Actions fetches the locked firmware tag, exports the vendor tree, and compares its digest with the tree reconstructed from Samsung's archives.

- **Stock image verified.** The `boot.img` in the extracted `S928BXXS6EZK1` AP directory in `/Users/Shared` carries Samsung’s AVB footer and the matching `6.1.162-android14-11-34343818-abS928BXXS6EZK1` banner. Its [embedded config](stock-S928BXXS6EZK1.config) confirms `CONFIG_LTO_NONE=y`. The [export table](stock-S928BXXS6EZK1.vmlinux.symvers) contains 8,346 symbols and CRCs read from the compiled kernel. The image stays in its existing directory.
- Use the existing firmware files for recovery. Before any on-device changes, verify the phone’s build and boot partition size and confirm that a recovery image is available. ADB reported no connected device during setup.
- The [prebuilt preparation script](prepare-prebuilts.py) fetched and verified all eight pinned AOSP repositories. The pinned builder ran the exact Android Clang 17.0.2 (`r487747c`, build `10087095`) in Lima with networking disabled.

**Acceptance:** verified stock config and boot image, plus a complete build input lock.

### 2. Build and verify the control kernel

**Booted on the phone. Hardware checks failed.** The [control build script](build-control.sh) runs Samsung’s `//common:kernel_aarch64` and module preparation targets in the pinned container with `--lto=none` and networking disabled. The Lima instance is `android-kernel`, with the build in `~/s24u-kernel-build`.

The first build used Samsung’s `pineapple gki` wrapper. Its graph included the separate Qualcomm kernel and driver images. The control build now selects the GKI kernel directly and keeps the Qualcomm KMI symbol list from the wrapper. The original run ended when the VM was stopped for the rename. Its log is `~/s24u-kernel-build/pineapple-wrapper-build.log`.

The control build finished locally in about 35 minutes after the restart. The build log is `artifacts/control/control-build.log` on the Mac.

- The built `Image` has the stock release string and its embedded config matches stock with zero Kconfig differences. All 8,346 built-in stock exports match by CRC, export type, and namespace. There were zero missing, changed, or added built-in exports. See `artifacts/control/control-verify.log`.
- A fresh offline container used the prepared build tree, the built `Module.symvers`, and the built `vmlinux` to compile an AArch64 module with BTF. Its release and its `module_layout` CRC matched the control build. See `artifacts/control/control-module-smoke.log`.
- The [verification script](verify-control.sh) packaged a 38,146,064-byte unsigned v4 boot image with the stock header settings, `14.0.0` and patch level `2026-11`. It adds the stock 16-byte `SEANDROIDENFORCE` marker directly after the page-aligned kernel payload. The packaging update preserved every byte before the marker. `artifacts/control/boot-control-unsigned.img` has SHA-256 `59f44b9845f1951f7ee594900fbe2f25609e52a4471650e8d02a95bfe8741dab`.
- The build generated a module-signing certificate with fingerprint `9d21f730f7fd375b89cb1e510f182506fa676be53fb0db8dae34f4d0de6a30e0`. The stock fingerprint is `b3b2bc99e5cd490deb6b93c9f4482059458289a9ee999a7203aeb5020873892a`. Stock module loading still needs a phone check. Comparing two clean builds requires stable signing inputs.
- The owner reported that the control booted, with Wi-Fi, S Pen, and other functions failing. The matched config and CRCs established the built-in ABI, while stock module trust remained unverified. Bushman documented a similar Wi-Fi failure when his rebuilt kernel retained GKI module protection with a newly generated key. See milestone 3 for the compatibility build.

**Acceptance:** compare the built config and the CRC, export type, and namespace for each stock driver dependency. Check that the image fits the boot partition. Verify boot, storage, Wi-Fi, Bluetooth, camera, and audio on the phone with its existing driver partitions and setup. Match hashes from two clean builds before labeling the artifacts reproducible.

### 3. Establish the modded baseline

**Built and verified locally. Phone validation is pending.**

Disable `CONFIG_MODULE_SIG_PROTECT` to address the suspected signing-key mismatch when reusing the firmware's GKI modules. Use Kleaf's `--notrim` to keep the exports compiled by the baseline config. The verification step checks the complete config delta, stock built-in export parity, and the presence of restored exports. The baseline retains Samsung's uH, RKP, KDP, DEFEX, PROCA, and FIVE settings, plus module versioning, CFI, GPL-only export restrictions, and the stock driver partitions.

- The built kernel kept all 8,346 stock exports with their original CRCs, types, and namespaces, and exposes 7,113 additional built-in symbols.
- A test AArch64 module compiled against the prepared tree and `Module.symvers`, including the restored `filp_open` export. Its three imported CRCs matched the baseline. This was a build-time test.
- `artifacts/baseline/boot-baseline-unsigned.img` has SHA-256 `c84c6a2db0c1ddc19de27490304bae841bfae8a9219dd8d041402aae5b481214`. The kernel payload and Samsung marker were verified after copying it to the Mac.

**Acceptance:** preserve the stock driver ABI and verify Wi-Fi, S Pen, and the other hardware reported as failing on the control. Build a small external module that imports a restored symbol. Test module loading on the phone when its hardware passes. Evaluate OpenZFS and any further changes to module policy separately.

### 4. Evaluate ThinLTO

If the stock build uses another mode, build an otherwise identical ThinLTO variant. Compare image size, peak build memory, boot time, and stock driver and external-module behavior. Promote ThinLTO only if the same compatibility checks pass and measurements show a benefit. Keep the stock LTO mode available as a fallback.

## Build artifacts

The full control build and module kit are in `~/s24u-kernel-build/control-out/dist` on `android-kernel`. All files passed the check against `SHA256SUMS` there. The Mac project holds the unsigned boot image, its checksum, and the logs in `artifacts/control`. The modded baseline uses `baseline-out/dist` and `artifacts/baseline`.

## References

- [Samsung source instructions](../SM-S928B_kernel_extracted/Samsung-README/S928BXXS6EZK1_kernel.txt)
- [Android kernel ABI monitoring](https://source.android.com/docs/core/architecture/kernel/abi-monitor)
- [Linux external module build documentation](https://docs.kernel.org/kbuild/modules.html)
- [LLVM ThinLTO documentation](https://clang.llvm.org/docs/ThinLTO.html)
