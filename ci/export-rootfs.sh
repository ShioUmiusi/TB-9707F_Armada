#!/bin/bash
# Called only after cosign verification. The deployment itself also requires
# the in-image containers policy to verify the exact same digest.
set -euo pipefail
digest=${1:?signed digest}
[[ $EUID == 0 && $(uname -m) == aarch64 && $digest =~ ^sha256:[a-f0-9]{64}$ ]]
ref=ghcr.io/shioumiusi/tb-9707f_armada@$digest
work=$(mktemp -d /mnt/tb9707f-XXXXXXXX)
root=$work/root
mkdir "$root"
podman pull "$ref"
id=$(podman create "$ref" /bin/true)
base=$(podman mount "$id")
cmp overlay/usr/share/tb9707f/ota.pub "$base/usr/share/tb9707f/ota.pub"
cmp ci/overlay-release.json "$base/usr/share/tb9707f/overlay-release.json"
# Copy the merged filesystem, retaining the physical fallback on userdata.
cp -a "$base/." "$root/"
podman unmount "$id"
podman rm "$id"
test -x "$root/usr/lib/systemd/systemd"
test -x "$root/usr/bin/qbootctl"
test -f "$root/usr/lib/armada/devices/lenovo-tb9707f.conf"
test ! -s "$root/etc/machine-id"
test ! -s "$root/etc/fstab"
test -d "$root/var/home"
test -z "$(find "$root/var/home" -name .ssh -print -quit)"
stage=$root/var/lib/tb9707f/ota35
test ! -e "$stage"
install -d -m700 "$stage"
# Use the distribution's ostree-ext rather than Ubuntu's minimal ostree.
podman run --rm --user 0 --entrypoint /bin/bash -v "$stage:/target:rw" "$ref" -seu -c '
    s=/target/stage
    mkdir -m700 "$s"
    ostree admin init-fs --modern "$s"
    ostree --repo="$s/ostree/repo" config set sysroot.bootloader none
    ostree --repo="$s/ostree/repo" config set sysroot.readonly true
    ostree admin os-init --sysroot="$s" armada
    ostree container image deploy --sysroot="$s" --stateroot armada \
      --imgref "ostree-image-signed:docker://$1" --auth-anonymous --write-commitid-to /target/commit
    ostree admin status --sysroot="$s"
    ostree --repo="$s/ostree/repo" fsck
' bash "$ref"
commit=$(<"$stage/commit")
[[ $commit =~ ^[0-9a-f]{64}$ ]]
sys=$stage/stage
os=$sys/ostree/deploy/armada
target=$os/deploy/$commit.0
test -f "$target/usr/lib/armada/devices/lenovo-tb9707f.conf"
test -f "$target/etc/containers/policy.json"
test -x "$target/usr/lib/ostree/ostree-prepare-root"
grep -Fq "ostree=/ostree/boot." "$sys"/boot/loader/entries/ostree-*.conf
install -d "$os/var/home" "$os/var/log" "$os/var/cache"
install -d -m1777 "$os/var/tmp"
printf 'enabled-v1\n' > "$stage/activate"
chmod 600 "$stage/activate"
bash ci/pack.sh "$root" TB-9707F-Armada-arm64
printf '%s\n' "$ref" > dist/OCI.txt
