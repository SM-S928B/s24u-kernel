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

### 2. Build and verify the baseline

**The initial no-LTO build passed build checks. The owner reports that the phone boots and stock features work with its original `init_boot`, and that boot fails with a patched `init_boot`.** The [build script](build-kernel.sh) runs Samsung’s `//common:kernel_aarch64` and module preparation targets in the pinned container with networking disabled. It keeps the Qualcomm KMI symbol list used by Samsung’s build wrapper. The Lima instance is `android-kernel`, with the build in `~/s24u-kernel-build`.

The initial baseline disables `CONFIG_MODULE_SIG_PROTECT` to allow reuse of the firmware's GKI modules with the rebuilt kernel. Kleaf's `--notrim` keeps the exports compiled by the baseline config. The [verification script](verify-kernel.sh) checks the config delta, release string, and export compatibility, then packages the kernel with Samsung's boot header settings and `SEANDROIDENFORCE` marker. The initial baseline uses the stock driver partitions and retains Samsung's uH, RKP, KDP, DEFEX, PROCA, and FIVE settings, module versioning, CFI, and GPL-only export restrictions.

- The built kernel kept all 8,346 stock exports with their original CRCs, types, and namespaces, and exposes 7,113 additional built-in symbols.
- A test AArch64 module compiled against the prepared tree and `Module.symvers`, including the restored `filp_open` export. Its three imported CRCs matched the baseline. This was a build-time test.
- `artifacts/baseline/boot-baseline-unsigned.img` has SHA-256 `c84c6a2db0c1ddc19de27490304bae841bfae8a9219dd8d041402aae5b481214`. The kernel payload and Samsung marker were verified after copying it to the Mac.

### 3. Validate baseline stability and module loading

The `init_boot` compatibility build follows Bushman's config changes for uH, RKP, KDP, DEFEX, PROCA, and FIVE. It also permits non-GPL modules to import GPL-only exports, with matching `modpost` behavior. Boot the compatibility image with the matching patched `init_boot` and verify that the root manager works. Check stock features along with module loading.

Collect a healthy boot log and run the [phone validation checks](README.md#validate-on-the-phone). Review kernel and Android logs after exercising hardware and suspend/resume. Test loading an external module that imports a restored GPL-only symbol. Record the firmware, image checksum, and results for comparison as the baseline evolves.

Compare hashes from two clean builds with stable signing inputs before labeling the artifacts reproducible. Use the baseline as the starting point for later variants and run the same compatibility and device checks on each.

### 4. Verify the ThinLTO baseline

ThinLTO is the build default. Verify the complete config delta and stock export compatibility, then test the ThinLTO image with the matching `init_boot` and stock driver partitions. Compare image size, boot time, and sustained workload performance against the no-LTO compatibility build under the same conditions.

## Build artifacts

The ThinLTO build and matching module kit use `~/s24u-kernel-build/baseline-thin-out/dist` on `android-kernel`. Save the Mac image, checksum, and logs in `artifacts/baseline-thin`. The no-LTO compatibility build uses `baseline-out/dist` and `artifacts/init-boot-compat`. The original build's module kit is under `~/s24u-kernel-build/baseline-out-known-good/dist`. Its Mac image, checksum, and logs are in `artifacts/baseline`.

## References

- [Samsung source instructions](../SM-S928B_kernel_extracted/Samsung-README/S928BXXS6EZK1_kernel.txt)
- [Android kernel ABI monitoring](https://source.android.com/docs/core/architecture/kernel/abi-monitor)
- [Linux external module build documentation](https://docs.kernel.org/kbuild/modules.html)
- [LLVM ThinLTO documentation](https://clang.llvm.org/docs/ThinLTO.html)
