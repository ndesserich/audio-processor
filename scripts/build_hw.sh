#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Source Vivado environment if not already on PATH
if ! command -v vivado >/dev/null 2>&1; then
    echo "ERROR: vivado not found in PATH. Source <vivado_install>/settings64.sh first."
    exit 1
fi

mkdir -p "$REPO_ROOT/build/hw"
cd "$REPO_ROOT/build/hw"

vivado -mode batch -notrace \
    -source "$REPO_ROOT/hw/scripts/build.tcl" \
    -log "$REPO_ROOT/build/hw/vivado.log" \
    -journal "$REPO_ROOT/build/hw/vivado.jou"

