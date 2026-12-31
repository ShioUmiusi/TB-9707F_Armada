#!/bin/bash
# Compare a pristine, unpacked arm64 base with the signed board file inventory.
set -euo pipefail
src=$(realpath "${1:?pass the unpacked Armada root}")
cd "$(dirname "$0")/.."
repo=$PWD
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
grep -qx 'BUILD_ID="20261231.bf38366"' "$src/usr/lib/os-release"
paths=(usr/libexec/armada/{armada-game-launch,armada-control,controller-type}
       usr/share/decky-plugins/armada-control/py_modules/armada_control/controller.py)
(cd "$src"; cp --parents "${paths[@]}" "$t")
cp -r packages/g3/root/. "$t/"
(
    cd "$t"
    for patch in "$repo"/packages/armada/patches/*.patch; do
        git apply --whitespace=error "$patch"
    done
    while IFS= read -r -d '' f; do
        expected=$(awk -v f="$f" '$2==f {print $1}' "$repo/ci/board-inputs.sha256")
        test "${#expected}" -eq 64
        echo "$expected  $f" | sha256sum -c -
    done < <(find . -type f -print0)
    python3 -m py_compile "${paths[@]}"
)
bash ci/test-config.sh "$src"
