#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp src/update.sh install.sh "$tmp/"
source "$tmp/update.sh"
newer 0.1.33 0.1.32
newer 0.10.0 0.9.99
newer 1.0.0 0.99.99
! newer 0.1.32 0.1.33
! newer 0.1.33 0.1.33
! newer 0.01.33 0.1.32
! newer 0.1.33-beta 0.1.32
! newer '0.1.33/../../' 0.1.32
! newer 999999999999.0.0 0.1.32
echo 'PASS: updater version validation'
