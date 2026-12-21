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

# Publisher continuity and prepared stage deletion fencing.
codesign(){
    case "$1" in
        -dv) cat "$2" >/dev/null 2>&1 || true
             local last
             for last in "$@"; do :; done
             cat "$last/signature" >&2 ;;
        --verify) return 0 ;;
        *) return 1 ;;
    esac
}
mkdir "$tmp/old" "$tmp/new"
printf 'Signature=adhoc\nTeamIdentifier=not set\n' > "$tmp/old/signature"
printf 'Signature=adhoc\nTeamIdentifier=not set\n' > "$tmp/new/signature"
verify_publisher "$tmp/old" "$tmp/new"
printf 'TeamIdentifier=ABCDE12345\n' > "$tmp/old/signature"
! verify_publisher "$tmp/old" "$tmp/new"
printf 'TeamIdentifier=ABCDE12345\n' > "$tmp/new/signature"
verify_publisher "$tmp/old" "$tmp/new"
printf 'TeamIdentifier=ABCDE54321\n' > "$tmp/new/signature"
! verify_publisher "$tmp/old" "$tmp/new"
app="$tmp/ChapterBar.app"; stage="$tmp/.chapterbar-update.ABCDE123"
mkdir "$stage"; printf '%s\n' "$$" > "$stage/prepared-owner"
discardable_stage "$app" "$stage" "$$"
! discardable_stage "$app" "$stage" 1234567
touch "$stage/transaction"
! discardable_stage "$app" "$stage" "$$"
rm "$stage/transaction"; ln -s "$stage" "$tmp/.chapterbar-update.FGHIJ123"
! discardable_stage "$app" "$tmp/.chapterbar-update.FGHIJ123" "$$"
echo 'PASS: publisher continuity and prepared-stage transaction fencing'

# A dead parent without a separate approval is not an authorized update.
! approval_matches "$stage" "$$" 0.3.26
printf '%s\n%s\n' "$$" 0.3.26 > "$stage/apply-go"
approval_matches "$stage" "$$" 0.3.26
! approval_matches "$stage" "$$" 0.3.27
rm "$stage/apply-go"; ln -s "$stage/prepared-owner" "$stage/apply-go"
! approval_matches "$stage" "$$" 0.3.26
echo 'PASS: explicit update handoff approval'

latest_release_version(){ if [[ "${1:-stable}" == prerelease ]]; then echo 0.3.48; else echo 0.3.47; fi; }
[[ "$(check_latest 0.3.48)" == 0.3.48 ]]
[[ "$(check_latest 0.3.46)" == 0.3.47 ]]
latest_release_version(){ echo 0.3.49; }
[[ "$(check_latest 0.3.48)" == 0.3.49 ]]
latest_release_version(){ echo 0.3.26; }
[[ "$(check_latest 0.3.26)" == 0.3.26 ]]
# die exits the updater subprocess, so exercise failures in a subshell.
if (check_latest 0.3.27); then echo 'Incorrectly accepted stale server result' >&2; exit 1; fi
latest_release_version(){ echo 0.3.28; }
[[ "$(check_latest 0.3.27)" == 0.3.28 ]]
latest_release_version(){ return 1; }
if (check_latest 0.3.27); then echo 'Incorrectly accepted failed lookup' >&2; exit 1; fi
echo 'PASS: older or unavailable server metadata cannot report up-to-date'

# A cancelled quiet handoff retains the archive, but cannot reset an
# approved or transactional update.
rm "$stage/apply-go"
touch "$stage/lock-ready" "$stage/apply-ready" "$stage/.apply-ready.tmp"
mkdir "$stage/unpacked"
printf 'verified app' > "$stage/unpacked/fixture"
reset_unapproved_handoff "$app" "$stage" "$$"
[[ ! -e "$stage/lock-ready" && ! -e "$stage/apply-ready" && ! -e "$stage/.apply-ready.tmp" && -f "$stage/unpacked/fixture" ]]
touch "$stage/apply-ready" "$stage/apply-go"
! reset_unapproved_handoff "$app" "$stage" "$$"
[[ -f "$stage/apply-ready" ]]
rm "$stage/apply-go"; touch "$stage/transaction"
! reset_unapproved_handoff "$app" "$stage" "$$"
[[ -f "$stage/apply-ready" ]]
rm "$stage/transaction"
echo 'PASS: cancelled unapproved handoff retains verified stage without touching transactions'
