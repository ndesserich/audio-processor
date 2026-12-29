#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XSA="$REPO_ROOT/build/hw/aup_zu3.xsa"
SDT_DIR="$REPO_ROOT/build/sdt"

if ! command -v sdtgen >/dev/null 2>&1; then
    echo "ERROR: sdtgen not found in PATH. Source <vitis_install>/settings64.sh first."
    exit 1
fi

rm -rf "$SDT_DIR"
mkdir -p "$SDT_DIR"

sdtgen -xsa "$XSA" -dir "$SDT_DIR"
