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

# Startup acknowledgement must survive the grace interval before commit.
mkdir "$tmp/stage"; printf '0.3.6\n123\n' > "$tmp/stage/ready"
startup_process_alive(){ return 0; }
sleep(){ :; }
await_startup "$tmp/stage" 0.3.6
[[ "$(cat "$tmp/stage/committed")" == 0.3.6 ]]
rm "$tmp/stage/committed"
startup_process_alive(){ return 1; }
! await_startup "$tmp/stage" 0.3.6
[[ ! -e "$tmp/stage/committed" ]]
echo 'PASS: startup receipt is not a transaction commit'
