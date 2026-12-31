# TB-9707F common boot and Armada OTA development candidate

The unmodified ext4 root on sda18 remains mandatory. Ubuntu and unmarked Armada use its original /sbin/init. The PID 1 selector checks the physical root identity, board profile, trusted staging hierarchy and root-owned activation file. The directory /var/lib/tb9707f/ota35 on the physical Armada root contains stage/ (an OSTree sysroot with bootloader=none) and the optional file activate. The latter contains one line ending in LF. Missing or invalid values select the physical root.

- trial-v1 consumes the marker by renaming it to trial-used before handoff. The next boot uses the physical root even after a successful trial.
- enabled-v1 persists across reboots. Disable it by removing activate from the physical root while offline. A late systemd or application failure does not trigger automatic rollback in persistent mode.

The highest numbered ostree-N.conf is the default for this single stateroot. The active Android slot alias inside stage/ostree follows the BLS target. A dedicated proc mount exposes the original arguments plus ostree= only inside the new deployment. The kernel itself still uses the Android boot image command line. The deployment supplies the dynamic prepare-root and libraries. Its /var is separate, with /var/home bound from the original root. Changes to shared user files survive rollback. There is no new verified-boot boundary for local writable userdata.

Build with aarch64-linux-gnu-gcc -Os -static -s -Wall -Werror -o init init.c and python3 repack.py TEMPLATE init OUTPUT.img from boot/. The template must be an unsigned Android v2 image with gzip newc ramdisk. Run bash test.sh ABSOLUTE_ARMADA_TREE as root in a disposable Linux build environment with qemu-aarch64-static, mount namespaces and loop devices. This test invokes the selector, distribution prepare-root and generator, without executing systemd as PID 1.

## Release inputs

1. Assemble reviewed board files from clean builds. Include the TB-9707F firmware package contents, qbootctl, gamescope-spi, service and input integration. Do not use a live machine export. The repository overlay alone is incomplete. Supply the reviewed raw Image as vmlinuz and the matching gzip cpio as initramfs.img in a separate kernel directory.
2. From the repo root run python3 ci/assemble-overlay.py --root BOARD_TREE --kernel-dir KERNEL_DIR --source-commit REVIEWED_GIT_ID. Review the manifest and redistribution rights before publishing the archive under its locked release tag. Commit the resulting out/board-overlay-release.json as ci/overlay-release.json only after validating that release.
3. Pin the project Cosign public PEM at overlay/usr/share/tb9707f/ota.pub. Bootstrap the same policy and public key through a trusted channel before the first remote switch. Keep COSIGN_PRIVATE_KEY and COSIGN_PASSWORD in the ota-publish environment restricted to protected main. Enable GHCR package writes and anonymous reads for public clients.
4. The native ARM64 workflow verifies the release and builds from a digest-pinned image. It signs the candidate by digest, verifies it and promotes that digest to latest. Test invalid signatures, bootc status, upgrades, shutdown finalization and rollback on a test device before release. The local OCI transition deployment does not have this trust configuration. Remove its vendor boot image finalizer before enabling network updates.

Only the derived userland is updated through bootc. Firmware partitions, Android boot_a and the running kernel require independent maintenance. Keep the embedded kernel payload compatible with the common boot. No production signing key, device credentials or activation file belong in this tree.
