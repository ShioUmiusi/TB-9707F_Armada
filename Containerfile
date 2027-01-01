# Derived TB-9707F Armada bootc image.
#
# The base is the same complete linux/arm64 upstream image used by the ota35
# reference (20261231.bf38366, 128 layers).  Pin the manifest digest so a tag
# moving upstream cannot change this build.
#
# Before building, run:
#   bash ci/prepare.sh
#
# prepare.sh downloads the audited board overlay from this repository's GitHub
# release, verifies the SHA-256 and size from the reviewed lock metadata, checks
# the archive members, and writes:
#   out/board-overlay.tar.gz
#   out/board-overlay-release.json
#
# The build context therefore must not be built from a device backup.  The
# only board inputs are the verified release archive, the reviewed files in
# overlay/, ci/configure-ota.py, and overlay/usr/share/tb9707f/ota.pub.

FROM ghcr.io/armada-os/armada@sha256:ae7f96e1ebc0c161a2b5c28aca894ce367cb3be46d3d1764bf598ae9d53a6587

ARG TB9707F_VERSION=20261231.bf38366-tb9707f.37

LABEL containers.bootc="1" \
      org.opencontainers.image.base.name="ghcr.io/armada-os/armada" \
      org.opencontainers.image.base.digest="sha256:ae7f96e1ebc0c161a2b5c28aca894ce367cb3be46d3d1764bf598ae9d53a6587" \
      org.opencontainers.image.version="${TB9707F_VERSION}" \
      ostree.bootable="true" \
      ostree.linux="7.3.0"

# bootc supports exactly one kernel directory under /usr/lib/modules.  Remove
# the locked upstream kernel tree before the board archive installs 7.3.0.
RUN set -eux; \
    rm -rf -- /usr/lib/modules; \
    install -d -m 0755 /usr/lib/modules; \
    touch -h -d @0 /usr/lib/modules

# The archive was verified by ci/prepare.sh.  Its paths and permissions are
# deterministic, and ADD preserves those tar metadata into the OCI layer.
ADD --chown=0:0 out/board-overlay.tar.gz /
COPY --chown=0:0 out/board-overlay-release.json /usr/share/tb9707f/overlay-release.json

# Local, reviewed overlay additions (notably usr/share/tb9707f/ota.pub).
# The signed SPI RPM owns the Steam session, including hardware rotation.
COPY --chown=0:0 overlay/usr/ /usr/

COPY --chown=0:0 ci/install-board.sh /tmp/install-board.sh
COPY --chown=0:0 out/shared/aw8697_haptic.bin /usr/lib/firmware/updates/aw8697_haptic.bin
COPY --chown=0:0 out/shared/sha256sums.txt out/shared/ssc.sha256 out/shared/NOTICE.md out/shared/MANIFEST.tsv /usr/share/doc/tb9707f-shared/
RUN bash /tmp/install-board.sh && rm -f /tmp/install-board.sh
COPY --chown=0:0 ci/configure-ota.py /tmp/configure-ota.py

RUN set -eux; \
    test -s /usr/lib/modules/7.3.0/vmlinuz; \
    test -s /usr/lib/modules/7.3.0/initramfs.img; \
    test -s /usr/share/tb9707f/overlay-manifest.json; \
    test -s /usr/share/tb9707f/overlay-release.json; \
    test "$(find /usr/lib/modules -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1; \
    test -s /usr/share/tb9707f/ota.pub; \
    test ! -L /usr/share/tb9707f/ota.pub; \
    if grep -Eq -- '-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----' /usr/share/tb9707f/ota.pub; then \
        echo "private key material is forbidden in ota.pub" >&2; \
        exit 1; \
    fi; \
    touch -h -d @0 \
        /usr/share/tb9707f/ota.pub \
        /usr/share/tb9707f/overlay-release.json \
        /usr/lib/armada/devices/lenovo-tb9707f.conf \
        /etc/gamescope-session-plus/sessions.d/steam; \
    test -x /usr/libexec/tb9707f/gamescope-spi; \
    test -x /usr/bin/qbootctl; \
    test -s /usr/lib/firmware/updates/qcom/sm8250/a650_zap.mbn; \
    export PYTHONDONTWRITEBYTECODE=1 SOURCE_DATE_EPOCH=0; \
    python3 /tmp/configure-ota.py; \
    rm -f /tmp/configure-ota.py

RUN bootc container lint
