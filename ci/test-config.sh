#!/bin/bash
# Exercise the pinned image's real scripts without writing to the input tree.
set -euo pipefail
src=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$(dirname "$0")"
mkdir -p "$tmp"/{etc/containers/registries.d,etc/systemd/system,usr/share/tb9707f,usr/lib/modules/7.3.0}
touch "$tmp"/usr/lib/modules/7.3.0/{vmlinuz,initramfs.img}
(
    cd "$src"
    cp --parents usr/libexec/armada/device-env etc/containers/policy.json usr/lib/armada/update-lib usr/libexec/armada/armada-update \
        usr/lib/ostree/prepare-root.conf usr/lib/bootc/{install,kargs.d}/*.toml "$tmp"
)
install -Dm644 ../overlay/usr/lib/armada/devices/lenovo-tb9707f.conf "$tmp/usr/lib/armada/devices/lenovo-tb9707f.conf"
key=$tmp/usr/share/tb9707f/ota.pub
configure() {
    python3 -B -c 'import runpy,sys,pathlib; runpy.run_path("configure-ota.py")["configure"](pathlib.Path(sys.argv[1]))' "$tmp"
}
echo invalid > "$key"
if configure 2>/dev/null; then exit 1; fi
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 | openssl pkey -pubout > "$key"
configure
profile=$tmp/usr/lib/armada/devices/lenovo-tb9707f.conf
grep -qx ARMADA_PANEL_ORIENTATION=left "$profile"
grep -qx ARMADA_GPU_STOCK_MAX_MHZ=670 "$profile"
grep -q ^ARMADA_IP_TARGETS=xbox-elite, "$profile"
source "$tmp/usr/lib/armada/update-lib"
expected=ghcr.io/shioumiusi/tb-9707f_armada
for ref in ostree-unverified-image:oci:/tmp/test ostree-image-signed:docker://ghcr.io/armada-os/armada:latest "ostree-image-signed:docker://$expected:latest" ""; do
    test "$(armada_update_target "$ref")" = "$expected latest"
done
if armada_token_to_channel beta; then exit 1; fi
test "$(armada_token_to_channel rel)" = stable
test -x "$tmp/usr/libexec/armada/armada-update"
test "$(readlink "$tmp/etc/systemd/system/armada-bootimg-sync.service")" = /dev/null
python3 - "$tmp" "$expected" <<'PY'
import json, sys, pathlib, tomllib
root=pathlib.Path(sys.argv[1])
docker=json.loads((root/"etc/containers/policy.json").read_text())["transports"]["docker"]
assert docker[sys.argv[2]] == [{"type":"sigstoreSigned","keyPath":"/usr/share/tb9707f/ota.pub","signedIdentity":{"type":"matchRepository"}}]
assert "ghcr.io/armada-os/armada" in docker
for p in (root/"usr/lib/bootc").glob("*/*.toml"):
    tomllib.loads(p.read_text())
    assert "btrfs" not in p.read_text() and "compress=" not in p.read_text()
print("PASS policy, channel, ext4, origin routing, invalid key, boot image mask")
PY
