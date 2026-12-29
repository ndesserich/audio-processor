#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -d "$REPO_ROOT/build/yocto" ]]; then
    echo "ERROR: $REPO_ROOT/build/yocto does not exist. Run 'make yocto-setup' first."
    exit 1
fi

cd "$REPO_ROOT/build/yocto"

set +u
source ./edf-init-build-env build-aup-zu3
set -u

# 1. Board-specific boot firmware (produces boot.bin)
MACHINE=aup-zu3 bitbake xilinx-bootbin

# 2. Common EDF Linux disk image (produces .rootfs.wic)
MACHINE=amd-cortexa53-mali-common bitbake edf-linux-disk-image

# 3. Inject boot.bin into partition 1 (EFI) of the WIC image for SD boot
# 3. Inject boot.bin into partition 1 (EFI) of the WIC image for SD boot
WIC_IMG="tmp/deploy/images/amd-cortexa53-mali-common/edf-linux-disk-image-amd-cortexa53-mali-common.rootfs.wic"
if [[ ! -f "$WIC_IMG" ]]; then
    echo "ERROR: Expected WIC image not found at $WIC_IMG"
    ls -lh tmp/deploy/images/amd-cortexa53-mali-common/
    exit 1
fi

oe-run-native wic-native wic cp \
    tmp/deploy/images/aup-zu3/boot.bin \
    "${WIC_IMG}:1"

oe-run-native wic-native wic ls "${WIC_IMG}:1"
