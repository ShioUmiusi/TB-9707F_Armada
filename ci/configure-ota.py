"""Apply TB-9707F policy inside the derived OCI image."""
import json
import re
import shutil
import subprocess
from pathlib import Path

repo = "ghcr.io/shioumiusi/tb-9707f_armada"
key = "/usr/share/tb9707f/ota.pub"


def configure(root):
    pub = root / key[1:]
    if pub.is_symlink() or not re.fullmatch(
        rb"-----BEGIN PUBLIC KEY-----\n[A-Za-z0-9+/=\n]+-----END PUBLIC KEY-----\n?",
        pub.read_bytes(),
    ):
        raise ValueError("expected exactly one PEM public key")
    subprocess.run(["openssl", "pkey", "-pubin", "-in", pub, "-noout"], check=True)
    etc = root / "etc"
    usr = root / "usr/lib"
    policy = etc / "containers/policy.json"
    data = json.loads(policy.read_text())
    data["transports"]["docker"][repo] = [dict(type="sigstoreSigned", keyPath=key,
                                               signedIdentity={"type": "matchRepository"})]
    policy.write_text(json.dumps(data, indent=2) + "\n")
    (etc / "containers/registries.d/tb9707f.yaml").write_text(
        f"docker:\n  {repo}:\n    use-sigstore-attachments: true\n")

    def replace(f, old, new):
        text = f.read_text()
        if old not in text:
            raise ValueError(f"unexpected upstream {f}, missing {old}")
        f.write_text(text.replace(old, new))

    device = root / "usr/libexec/armada/device-env"
    model = '    "Lenovo Legion Y700 - TB-9707F") profile=lenovo-tb9707f ;;'
    if model not in device.read_text():
        replace(device, 'case "$model" in', 'case "$model" in\n' + model)
    subprocess.run(["bash", "-n", device], check=True)
    profile = usr / "armada/devices/lenovo-tb9707f.conf"
    lines = [line for line in profile.read_text().splitlines()
             if not line.startswith(("ARMADA_IP_TARGETS=", "ARMADA_GPU_STOCK_MAX_MHZ="))]
    lines.extend(["ARMADA_IP_TARGETS=xbox-elite,xbox-series,xb360,ds5,deck-uhid",
                  "ARMADA_GPU_STOCK_MAX_MHZ=670"])
    profile.write_text("\n".join(lines) + "\n")
    lib = usr / "armada/update-lib"
    replace(lib, "ghcr.io/armada-os/armada", repo)
    replace(lib, "ghcr.io/virtudude/armada", repo)
    replace(lib, 'ARMADA_CHANNELS="stable beta testing"', 'ARMADA_CHANNELS="stable"')
    # A local OCI import or a foreign origin must never choose the remote target.
    for function, body in {
        "armada_update_target": 'printf "%s latest\\n" "$ARMADA_CANONICAL_REGISTRY"',
        "armada_desired_channel": "echo stable",
        "armada_token_to_channel": 'case "$1" in rel|latest|stable) echo stable ;; *) return 1 ;; esac',
    }.items():
        text = lib.read_text()
        start = text.index(function + "() {")
        end = text.index("\n}", start)
        lib.write_text(text[:start] + function + "() {\n    " + body + text[end:])
    update = root / "usr/libexec/armada/armada-update"
    replace(update, "ostree-image-signed:*) verified=1",
            '"ostree-image-signed:docker://$repository:$desired") verified=1')
    if "bootc switch --enforce-container-sigpolicy" not in update.read_text():
        raise ValueError("review changed signature enforcement")
    replace(update, "# Shutdown regenerates /KERNEL after deployment finalization.",
            "# boot_a is maintained independently.")
    update.chmod(0o755)
    for script in (lib, update):
        subprocess.run(["bash", "-n", script], check=True)
    replace(usr / "bootc/install/00-armada.toml", '"btrfs"', '"ext4"')
    replace(usr / "bootc/kargs.d/10-armada.toml", '"rootflags=noatime,compress=zstd:1"',
            '"rootflags=relatime", "rootfstype=ext4"')
    (usr / "ostree/prepare-root.conf").write_text(
        "[composefs]\nenabled=no\n[sysroot]\nreadonly=true\n")
    # Keep OSTree finalization, omit Armada's EFI/Android firmware writes.
    (usr / "systemd/system/ostree-finalize-staged.service.d/10-armada-bootimg.conf").unlink(missing_ok=True)
    system = etc / "systemd/system"
    for unit in ("armada-bootimg-sync.service", "armada-efi-update.service",
                 "armada-abl-update.service", "bootc-fetch-apply-updates.timer",
                 "bootc-fetch-apply-updates.service", "rpm-ostreed-automatic.timer",
                 "rpm-ostreed-automatic.service"):
        mask = system / unit
        if mask.is_symlink():
            mask.unlink()
        mask.symlink_to("/dev/null")
    for unit in ("ostree-remount", "ostree-finalize-staged", "bootc-finalize-staged"):
        if (system / (unit + ".service")).resolve() == Path("/dev/null"):
            raise ValueError(f"{unit} is masked")
    modules = usr / "modules"
    for file in ("vmlinuz", "initramfs.img"):
        if not (modules / "7.3.0" / file).is_file():
            raise ValueError(f"missing board {file}")
    for tree in modules.iterdir():
        if tree.name != "7.3.0":
            shutil.rmtree(tree)
    if any(modules.rglob("*.ko*")):
        raise ValueError("unexpected modules in built-in kernel")
    print("OTA target", repo + ":latest")


if __name__ == "__main__":
    configure(Path("/"))
