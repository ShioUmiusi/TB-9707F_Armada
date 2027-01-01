#!/bin/bash
# Keep the signed board archive and the shared firmware release in sync.
set -euo pipefail
cd "$(dirname "$0")/.."
rev=6877c3c407b471dc3222a4b047c660c56debe4a0
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git init -q "$tmp"
git -C "$tmp" fetch -q --depth=1 https://github.com/ShioUmiusi/TB-9707F_Firmware.git "$rev"
git -C "$tmp" checkout -q --detach "$rev"
(
    cd "$tmp"
    test "$(git rev-parse HEAD)" = "$rev"
    sha256sum --strict -c sha256sums.txt
    (cd ssc; sha256sum --strict -c sha256sums.txt)
    test "$(wc -l < sha256sums.txt)" = 19
    test "$(wc -l < ssc/sha256sums.txt)" = 50
)
diff -u <(sed -n 's|  ./usr/share/tb9707f/ssc/sensors/|  sensors/|p' ci/board-inputs.sha256 | LC_ALL=C sort) \
        <(LC_ALL=C sort "$tmp/ssc/sha256sums.txt")
install -Dm644 "$tmp/aw8697_haptic.bin" out/shared/aw8697_haptic.bin
install -Dm644 -t out/shared "$tmp"/{sha256sums.txt,NOTICE.md,MANIFEST.tsv}
cp "$tmp/ssc/sha256sums.txt" out/shared/ssc.sha256
touch -d @0 out/shared/*
