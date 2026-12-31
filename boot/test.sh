#!/bin/bash
# Run from repo/boot in WSL as root, with an unpacked aarch64 Armada sysroot.
set -euo pipefail
umask 022
if [[ $1 != --private ]]; then exec unshare -m --propagation private bash "$0" --private "$1"; fi
r=$2
test -x "$r/usr/lib/ostree/ostree-prepare-root"
t=$(mktemp -d)
trap 'umount -l "$t"; rmdir "$t"' EXIT
mount -t tmpfs tmpfs "$t"
aarch64-linux-gnu-gcc -static -Os -s test.c -o "$t/test"
cd "$t"
mkdir dev proc sys newroot
mount -t proc proc proc
echo 'androidboot.slot_suffix=_a rootwait' > original
mount --bind original proc/cmdline
truncate -s 256M userdata.ext4
mkfs.ext4 -q userdata.ext4
mount -o loop userdata.ext4 newroot

cp /usr/bin/qemu-aarch64-static dev/qemu
for i in null random urandom; do touch dev/$i; mount --bind /dev/$i dev/$i; done
b=newroot/var/lib/tb9707f/ota35
s=$b/stage
h=$(printf 'a%.0s' {1..64})
p=$s/ostree/deploy/armada/deploy/$h.0
e=$s/boot/loader.1/entries
mkdir -p "$e" "$s/ostree/boot.1/armada/$h" "$s/ostree/deploy/armada/var/home" "$s/ostree/repo" "$p"/{usr,sysroot,etc,var,dev,proc,sys,run,boot} newroot/{var/home,usr/lib/armada/devices}
(cd "$r"; cp --parents -L usr/lib/ostree/ostree-prepare-root usr/lib/systemd/system-generators/ostree-system-generator usr/lib/systemd/systemd usr/lib/os-release usr/lib/armada/devices/lenovo-tb9707f.conf usr/lib/ld-linux-aarch64.so.1 "$OLDPWD/$p"; mkdir -p "$OLDPWD/$p/usr/lib64"; for prog in usr/lib/ostree/ostree-prepare-root usr/lib/systemd/system-generators/ostree-system-generator; do qemu-aarch64-static -L . usr/lib/ld-linux-aarch64.so.1 --list "$prog"; done | grep -oE "/lib64/[^ ]+" | while read -r lib; do cp -L "usr$lib" "$OLDPWD/$p/usr/lib64/"; done)
ln -s usr/lib64 "$p/lib64"; ln -s usr/lib "$p/lib"
ln -s sysroot/ostree "$p/ostree"
ln -s usr/sbin "$p/sbin"
mkdir "$p/usr/bin"
ln -s bin "$p/usr/sbin"
ln -s ../lib/systemd/systemd "$p/usr/bin/init"
ln -s loader.1 "$s/boot/loader"
ln -s "../../../deploy/armada/deploy/$h.0" "$s/ostree/boot.1/armada/$h/0"
printf '[core]\nrepo_version=1\nmode=bare\n[sysroot]\nreadonly=true\n' > "$s/ostree/repo/config"
echo "options ostree=/ostree/boot.1/armada/$h/0" > "$e/ostree-2.conf"
echo "options invalid" > "$e/ostree-1.conf"
touch newroot/var/home/sentinel newroot/usr/lib/armada/devices/lenovo-tb9707f.conf
run(){ chroot . /dev/qemu /test; }
legacy(){
  if run; then exit 1; else test $? = 1; fi
  test ! -e newroot/run/ostree-booted
  cmp proc/cmdline original
  echo "legacy OK $1"
}
echo ID=ubuntu > newroot/usr/lib/os-release
legacy ubuntu
echo trial-v1 > "$b/activate"
legacy ubuntu-with-marker-and-valid-deployment
test -f "$b/activate"
echo ID=armada > newroot/usr/lib/os-release
chmod 666 "$b/activate"
legacy unsafe-marker
mv "$b/activate" "$b/disabled"
legacy armada-disabled
echo trial-v1 > "$b/activate"
echo 'options ostree=../../' > "$e/ostree-3.conf"
legacy invalid-default
mv "$e/ostree-3.conf" "$b/bad"
mv dev/qemu dev/q
if chroot . /dev/q /test; then exit 1; else test $? = 1; fi
test -e "$b/activate" && test ! -e newroot/run/ostree-booted
echo 'legacy OK helper-failure'
mv dev/q dev/qemu
run
test -s newroot/run/ostree-booted
test "$(readlink newroot/ostree/root.a)" = "deploy/armada/deploy/$h.0"
cp dev/qemu newroot/run/qemu
mkdir newroot/run/{normal,early,late}
chroot newroot /run/qemu /usr/lib/systemd/system-generators/ostree-system-generator /run/normal /run/early /run/late
find newroot/run/{normal,early,late} -type l -o -name '*.mount'
grep -q androidboot.slot_suffix=_a newroot/proc/cmdline
test -f newroot/var/home/sentinel
test -f newroot/sysroot/ostree/repo/config
grep -q "ostree=/ostree/boot.1/armada/$h/0" newroot/proc/cmdline
cmp proc/cmdline original
findmnt -n -o OPTIONS -M newroot/usr | grep -w ro
findmnt -n -o OPTIONS -M newroot/sysroot | grep -w ro
findmnt -n -o OPTIONS -M newroot/var | grep -w rw
echo 'OSTree root, sysroot, var, home, run and proc OK'
umount -l newroot
test -f "$b/trial-used"
legacy consumed-trial
echo enabled-v1 > "$b/activate"
echo 'androidboot.slot_suffix=_b rootwait' > original
run
test "$(readlink newroot/ostree/root.b)" = "deploy/armada/deploy/$h.0"
grep -q androidboot.slot_suffix=_b newroot/proc/cmdline
echo "PASS Android slot B"
umount -l newroot
test "$(cat "$b/activate")" = enabled-v1
echo "PASS persistent enabled"
echo ID=ubuntu > newroot/usr/lib/os-release
legacy ubuntu-after-enabled-armada
test "$(cat "$b/activate")" = enabled-v1
