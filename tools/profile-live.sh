#!/bin/bash
# Observe an already-running ChapterBar. No Safari control, no sudo.
set -euo pipefail
[[ $(uname -s) == Darwin ]] || { echo "macOS required" >&2; exit 2; }
seconds="${1:-120}"
[[ "$seconds" =~ ^[1-9][0-9]*$ ]] || { echo "usage: $0 [seconds] [output-directory]" >&2; exit 2; }
out="${2:-chapterbar-profile-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$out"
pid=$(pgrep -u "$(id -u)" -x ChapterBar || true)
[[ "$pid" =~ ^[1-9][0-9]*$ ]] || { echo "Exactly one running ChapterBar required" >&2; exit 1; }
identity=$(ps -p "$pid" -o lstart=)
[[ -n "$identity" ]] || exit 1
printf 'timestamp,pid,cpu_percent,rss_kib\n' > "$out/resources.csv"
start=$(date +%s)
while (( $(date +%s)-start < seconds )); do
    [[ "$(ps -p "$pid" -o lstart= 2>/dev/null)" == "$identity" ]] || { echo "Process exited or restarted; stopped" >&2; break; }
    row=$(ps -p "$pid" -o pid=,pcpu=,rss= 2>/dev/null || true)
    [[ -n "$row" ]] || break
    printf '%s,%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(echo "$row" | awk '{print $1","$2","$3}')" >> "$out/resources.csv"
    sleep 1
done
/usr/bin/log show --last "$(( $(date +%s)-start+1 ))s" --style compact --predicate 'process == "ChapterBar" AND (eventMessage CONTAINS "transition " OR eventMessage CONTAINS "Safari bridge" OR eventMessage CONTAINS "fullscreen read disabled" OR eventMessage CONTAINS "cached handler" OR eventMessage CONTAINS "scrub sample" OR eventMessage CONTAINS "scrub trace")' > "$out/transition.log" 2>/dev/null || true
echo "Profile: $out"
