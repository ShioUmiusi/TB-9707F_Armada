#!/bin/bash
# RPM signatures are not needed for these local inputs. Their exact bytes are pinned.
set -euo pipefail
cd /usr/share/tb9707f/rpms
sha256sum -c - <<'EOF'
81bd2252b19eeb217cf00232c5d5cd52f55af17bf54088ee3e1fa2899620f6ab  tb9707f-firmware-15.0.361-1.fc44.armada.noarch.rpm
6b84e0c5c220ea1028fc2c0defb779ed066fad6db62d8029d6a4523468cb9aff  tb9707f-gamescope-spi-test-3.17.0-2.fc44.armada.aarch64.rpm
f704df5988efd5689b20e4f7807e4991779e7583b13a6fda50ca06d2c7110cdd  tb9707f-boot-successful-0.1.0-1.git39a6e6d.fc44.aarch64.rpm
EOF
rpms=(*.rpm)
test "${#rpms[@]}" = 3
rpm -U --nosignature --define "_pkgverify_level digest" --noscripts --notriggers "${rpms[@]}"
rpm -V --noscripts tb9707f-firmware tb9707f-gamescope-spi-test tb9707f-boot-successful
docs=/usr/share/doc/tb9707f-shared
(cd /usr/lib/firmware/updates && sha256sum --strict -c "$docs/sha256sums.txt")
(cd /usr/share/tb9707f/ssc && sha256sum --strict -c "$docs/ssc.sha256")
cd /
install -d /usr/lib/firmware/cirrus /etc/inputplumber/devices.d /etc/modules-load.d
ln -sfn /run/tb9707f-factory/tb9707f-speakers.bin /usr/lib/firmware/cirrus/tb9707f-speakers.bin
for f in /usr/lib/modules-load.d/*.conf; do
    [[ -f "$f" ]] && ln -sfn /dev/null "/etc/modules-load.d/$(basename "$f")"
done
for f in /usr/libexec/openabl-updater/armada-abl-{update,finalize} /usr/libexec/armada/armada-{installer,boot-update,bootimg-update,abl-update,abl-finalize,bootimg-finalize,efi-update}; do
    if [[ -f "$f" && ! -L "$f" ]]; then chmod 000 "$f"; fi
done
test -x /usr/libexec/tb9707f-g3
test -x /usr/libexec/steamos-manager-tb9707f
test -x /usr/libexec/tb9707f-slot
test -x /usr/bin/reboot-fb
test -e /usr/share/armada/splash/font.ttf
test -e /usr/share/alsa/ucm2/Lenovo/tb9707f/HiFi.conf
test "$(find /usr/share/tb9707f/ssc/sensors/config -name '*.json' | wc -l)" = 49
grep -qx '  - xbox-elite' /etc/inputplumber/g3.yaml
grep -qx '  persist: true' /etc/inputplumber/g3.yaml
# A pre-existing %config(noreplace) file can silently divert the SPI session.
test ! -e /etc/gamescope-session-plus/sessions.d/steam.rpmnew
echo '6693a0b38926998e66f1602f100efcbe6fdd199918d5ba39e7763f70c7c2f919  /etc/gamescope-session-plus/sessions.d/steam' | sha256sum -c -
