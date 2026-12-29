#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
YOCTO_DIR="$REPO_ROOT/build/yocto"

mkdir -p "$YOCTO_DIR"
cd "$YOCTO_DIR"

# 1. Fetch AMD EDF Yocto layers (recovers cleanly if .repo exists without a full sync)
if [ ! -d ".repo/manifests" ]; then
    repo init -u https://github.com/Xilinx/yocto-manifests.git -b rel-v2025.2 -m default-edf.xml
fi
if [ ! -f "edf-init-build-env" ]; then
    repo sync -j"$(nproc)"
fi

# 2. Initialize build directory (creates/enters build-aup-zu3)
# Disable nounset (-u) because edf-init-build-env checks unset variables like ZSH_NAME
set +u
source ./edf-init-build-env build-aup-zu3
set -u

grep -q '^DL_DIR ' conf/local.conf || echo 'DL_DIR ?= "/yocto-cache/downloads"' >> conf/local.conf
grep -q '^SSTATE_DIR ' conf/local.conf || echo 'SSTATE_DIR ?= "/yocto-cache/sstate-cache"' >> conf/local.conf

# 3. Add custom meta-layer before parsing/building (idempotent check)
if ! bitbake-layers show-layers | grep -q "meta-aup-zu3"; then
    bitbake-layers add-layer "$REPO_ROOT/yocto/meta-aup-zu3"
fi

# 4. Pre-build kconfig-frontends-native (provides mconf) before gen-machine-conf
bitbake kconfig-frontends-native

# 5. Generate machine config from SDT
gen-machine-conf parse-sdt \
    --hw-description "$REPO_ROOT/build/sdt" \
    -c conf/ \
    -l conf/local.conf \
    --machine-name aup-zu3

sed -i -E 's/^MACHINE[[:space:]]*:?=[[:space:]]*/MACHINE ?= /' conf/local.conf
