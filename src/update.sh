#!/bin/bash
# Bundled updater: never downloads executable scripts. Only official release ZIPs.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
unset CDPATH
here=$(cd "$(dirname "$BASH_SOURCE")" && pwd -P)
source "$here/install.sh"
valid_version(){ [[ "$1" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]]; }
newer(){
    valid_version "$1" && valid_version "$2" || return 1
    local a b c x y z
    IFS=. read -r a b c <<< "$1"
    IFS=. read -r x y z <<< "$2"
    (( a>x || (a==x && b>y) || (a==x && b==y && c>z) ))
}
bundle_version(){ /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist"; }
bundle_id(){ /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist"; }
check_app(){
    [[ -d "$1" && ! -L "$1" && -x "$1/Contents/MacOS/ChapterBar" ]] &&
    [[ "$(bundle_id "$1")" == local.touchbarchapters.app ]] &&
    [[ "$(bundle_version "$1")" == "$2" ]] &&
    codesign --verify --deep --strict "$1"
}
# Preserve a real signing identity when one exists.
signed_team(){
    local details team
    details=$(codesign -dv --verbose=4 "$1" 2>&1) || return 1
    team=$(printf '%s\n' "$details" | sed -n 's/^TeamIdentifier=//p')
    if [[ "$team" =~ ^[A-Z0-9]{10}$ ]]; then printf '%s\n' "$team"
    elif [[ "$team" == 'not set' ]] && printf '%s\n' "$details" | grep -q '^Signature=adhoc$'; then printf '%s\n' adhoc
    else return 1; fi
}
verify_publisher(){
    local team next_team
    team=$(signed_team "$1") || return 1
    if [[ "$team" == adhoc ]]; then return 0; fi
    next_team=$(signed_team "$2") || return 1
    [[ "$team" == "$next_team" ]] &&
    codesign --verify --deep --strict -R "anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$2"
}
installed_path(){
    [[ "$1" == /Applications/ChapterBar.app || "$1" == "$HOME/Applications/ChapterBar.app" ]] &&
    [[ -d "$1" && ! -L "$1" && -w "$(dirname "$1")" ]]
}
download(){
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 --connect-timeout 15 --max-time 180 "$@"
}
check_latest(){
    local current="${1:-}" v
    v=$(latest_release_version) || die "Could not establish the latest complete release."
    valid_version "$v" || die "Invalid release version"
    if [[ -n "$current" ]]; then
        valid_version "$current" || die "Invalid installed version"
        if newer "$current" "$v"; then
            die "Server returned older v$v than installed v$current; latest version not established."
        fi
    fi
    printf '%s\n' "$v"
}
prepare(){
    local app="$1" current="$2" target="$3" owner="${4:-}"
    [[ -z "$owner" || "$owner" =~ ^[1-9][0-9]*$ ]] || die "Invalid preparation owner."
    installed_path "$app" || die "Install to /Applications or ~/Applications first; the containing directory must be writable."
    newer "$target" "$current" || die "Update must be newer than the installed version."
    check_app "$app" "$current" || die "Current app verification failed."
    # Stage beside the installed app, so the final rename stays on one volume.
    stage=$(mktemp -d "$(dirname "$app")/.chapterbar-update.XXXXXXXX")
    ready=0
    trap 'if [[ "$ready" == 0 ]]; then rm -rf "$stage"; fi' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    download -o "$stage/$asset" "$repo/releases/download/v$target/$asset"
    download -o "$stage/SHA256SUMS.txt" "$repo/releases/download/v$target/SHA256SUMS.txt"
    verify_archive "$stage/$asset" "$stage/SHA256SUMS.txt" || die "SHA-256 mismatch."
    mkdir "$stage/unpacked"
    ditto -x -k "$stage/$asset" "$stage/unpacked"
    check_app "$stage/unpacked/ChapterBar.app" "$target" || die "Downloaded app verification failed."
    verify_publisher "$app" "$stage/unpacked/ChapterBar.app" || die "Publisher verification failed."
    # The app has explicitly asked the user to trust this non-notarized release.
    if xattr -lr "$stage/unpacked/ChapterBar.app" | grep 'com.apple.quarantine' >/dev/null; then
        xattr -dr com.apple.quarantine "$stage/unpacked/ChapterBar.app" || die "Could not remove app quarantine."
    fi
    cp "$here/update.sh" "$here/install.sh" "$stage/"
    cp "$app/Contents/MacOS/ChapterBarSwap" "$stage/ChapterBarSwap"
    [[ -x "$stage/ChapterBarSwap" ]] || die "Atomic replacement helper unavailable."
    rm -f "$stage/$asset" "$stage/SHA256SUMS.txt"
    if [[ -n "$owner" ]]; then printf '%s\n' "$owner" > "$stage/prepared-owner"; fi
    ready=1
    printf '%s\n' "$stage"
}
# Explicit parent approval prevents a normal Quit or a crash from being
# mistaken for permission to install. Shell strips the final newline.
approval_matches(){
    local stage="$1" parent="$2" target="$3"
    [[ -f "$stage/apply-go" && ! -L "$stage/apply-go" && -O "$stage/apply-go" &&
       "$(cat "$stage/apply-go")" == "$(printf '%s\n%s\n' "$parent" "$target")" ]]
}
# Reset a cancelled, never-approved handoff while still holding the lock.
# Do not touch transactional stages or an explicit approval.
reset_unapproved_handoff(){
    local app="$1" stage="$2" owner="$3"
    discardable_stage "$app" "$stage" "$owner" || return 1
    [[ ! -e "$stage/apply-go" && ! -L "$stage/apply-go" ]] || return 1
    rm -f "$stage/lock-ready" "$stage/apply-ready" "$stage/.apply-ready.tmp"
}
# Only delete a known prepared stage with no exchange journal.
discardable_stage(){
    local app="$1" stage="$2" owner="$3"
    [[ "$owner" =~ ^[1-9][0-9]*$ && "$(dirname "$stage")" == "$(dirname "$app")" &&
       "$(basename "$stage")" =~ ^\.chapterbar-update\.[A-Za-z0-9]{8}$ &&
       -d "$stage" && ! -L "$stage" && -O "$stage" &&
       -f "$stage/prepared-owner" && ! -L "$stage/prepared-owner" &&
       "$(cat "$stage/prepared-owner")" == "$owner" &&
       ! -e "$stage/transaction" && ! -L "$stage/transaction" &&
       ! -e "$stage/committed" && ! -L "$stage/committed" &&
       ! -e "$stage/ready" && ! -L "$stage/ready" ]]
}
discard_prepared(){
    local app="$1" stage="$2" owner="$3" tmp
    installed_path "$app" || die "Invalid installed app path."
    discardable_stage "$app" "$stage" "$owner" || die "Unidentified or transactional stage; retained."
    tmp=$(mktemp -d); mutation_pid=; discard_tmp="$tmp"
    trap 'release_mutation_lock; rm -rf "$discard_tmp"' EXIT
    take_mutation_lock "$app/Contents/MacOS/ChapterBarSwap" "$(dirname "$app")" "$tmp/ready"
    discardable_stage "$app" "$stage" "$owner" || die "Stage changed; retained."
    rm -rf "$stage"
}
reap_prepared(){
    local app="$1" d owner
    for d in "$(dirname "$app")"/.chapterbar-update.*; do
        [[ -f "$d/prepared-owner" && ! -L "$d/prepared-owner" ]] || continue
        owner=$(cat "$d/prepared-owner")
        discardable_stage "$app" "$d" "$owner" || continue
        if ! kill -0 "$owner" 2>/dev/null; then rm -rf "$d"; fi
    done
}
apply_update(){
    local app="$1" current="$2" target="$3" parent="$4" mode="${5:-legacy}"
    [[ "$mode" == quiet || "$mode" == interactive || "$mode" == legacy ]] || die "Invalid update launch mode."
    launch_app(){
        if [[ "$mode" == quiet ]]; then open -g "$@"; else open "$@"; fi
    }
    [[ "$parent" =~ ^[1-9][0-9]*$ ]] || die "Invalid parent process."
    installed_path "$app" || die "Invalid installed app path."
    newer "$target" "$current" || die "Invalid version transition."
    [[ "$(dirname "$here")" == "$(cd "$(dirname "$app")" && pwd -P)" && "$(basename "$here")" == .chapterbar-update.* && -O "$here" ]] || die "Invalid staging directory."
    local next="$here/unpacked/ChapterBar.app" i ready_version ready_pid
    mutation_pid=
    take_mutation_lock "$here/ChapterBarSwap" "$(dirname "$app")" "$here/lock-ready"
    apply_finished=0; apply_authorized=0; apply_parent="$parent"; apply_app="$app"; apply_current="$current"; apply_mode="$mode"
    if [[ "$mode" == legacy ]]; then apply_authorized=1; fi
    apply_cleanup(){
        local rc=$?
        trap - EXIT
        if [[ "$apply_mode" == quiet && "$apply_finished" == 0 && "$apply_authorized" == 0 ]]; then
            reset_unapproved_handoff "$apply_app" "$here" "$apply_parent" || true
        fi
        release_mutation_lock
        if [[ "$rc" != 0 && "$apply_finished" == 0 && "$apply_authorized" == 1 ]] && ! kill -0 "$apply_parent" 2>/dev/null &&
            ! pgrep -u "$(id -u)" -x ChapterBar >/dev/null && recovery_bundle_version "$apply_app" >/dev/null 2>&1; then
            launch_app "$apply_app" || true
        fi
        exit "$rc"
    }
    trap apply_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    check_app "$app" "$current" || die "Installed app changed during update."
    check_app "$next" "$target" || die "Staged app verification failed."
    verify_publisher "$app" "$next" || die "Publisher verification failed."
    [[ -x "$here/ChapterBarSwap" && ! -e "$here/ready" && ! -L "$here/ready" && ! -e "$here/apply-ready" && ! -L "$here/apply-ready" && ! -e "$here/apply-go" && ! -L "$here/apply-go" ]] || die "Invalid update staging."
    printf '%s\n%s\n' "$parent" "$target" > "$here/.apply-ready.tmp"
    mv "$here/.apply-ready.tmp" "$here/apply-ready"
    for i in $(seq 1 200); do
        if ! kill -0 "$parent" 2>/dev/null; then break; fi
        sleep 0.1
    done
    ! kill -0 "$parent" 2>/dev/null || die "App did not quit."
    if [[ "$mode" != legacy ]]; then
        approval_matches "$here" "$parent" "$target" || die "Parent exited without explicit update approval."
        apply_authorized=1
    fi
    recover_transactions "$app" "$here/ChapterBarSwap" "" "$here"
    check_app "$app" "$current" || die "Installed app changed during update."
    check_app "$next" "$target" || die "Staged app verification failed."
    verify_publisher "$app" "$next" || die "Publisher verification failed."
    [[ -x "$here/ChapterBarSwap" && ! -e "$here/ready" && ! -L "$here/ready" ]] || die "Invalid update staging."
    printf '%s\n%s\n' "$current" "$target" > "$here/transaction"
    # After exchange, next holds the complete old app. Even SIGKILL cannot
    # create an interval with no app at the installed path.
    "$here/ChapterBarSwap" "$app" "$next" || die "Atomic replacement failed; installed version unchanged."
    rollback(){
        # Never replace a bundle while a ChapterBar process may be executing.
        if pgrep -u "$(id -u)" -x ChapterBar >/dev/null; then
            die "Startup uncertain; previous version preserved at $next"
        fi
        "$here/ChapterBarSwap" "$app" "$next" || die "Previous version preserved at $next; manual recovery required."
        launch_app "$app" || true
        die "Update failed; previous version restored."
    }
    check_app "$app" "$target" || rollback
    launch_app -n "$app" --args --update-ready "$here" || rollback
    await_startup "$here" "$target" || rollback
    apply_finished=1
    rm -rf "$here"
    return 0
}
recover_on_launch(){
    local app="$1" current="$2" pid="$3" helper tmp
    installed_path "$app" || return 0
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] && kill -0 "$pid" 2>/dev/null || return 0
    check_app "$app" "$current" || return 0
    helper="$app/Contents/MacOS/ChapterBarSwap"
    tmp=$(mktemp -d); mutation_pid=
    recovery_tmp="$tmp"
    trap 'release_mutation_lock; rm -rf "$recovery_tmp"' EXIT
    take_mutation_lock "$helper" "$(dirname "$app")" "$tmp/ready"
    recover_transactions "$app" "$helper" "$current" ""
    reap_prepared "$app"
}
run_updater(){
    [[ "$(uname -s)" == Darwin && "$(id -u)" != 0 ]] || die "Normal macOS user required."
    case "$1" in
        recover) [[ "$#" == 4 ]] || die "Invalid arguments"; recover_on_launch "$2" "$3" "$4" ;;
        check) [[ "$#" == 1 || "$#" == 2 ]] || die "Invalid arguments"; check_latest "${2:-}" ;;
        prepare) [[ "$#" == 4 || "$#" == 5 ]] || die "Invalid arguments"; prepare "$2" "$3" "$4" "${5:-}" ;;
        discard) [[ "$#" == 4 ]] || die "Invalid arguments"; discard_prepared "$2" "$3" "$4" ;;
        apply) [[ "$#" == 5 || "$#" == 6 ]] || die "Invalid arguments"; apply_update "$2" "$3" "$4" "$5" "${6:-legacy}" ;;
        *) die "Invalid mode" ;;
    esac
}
if [[ "$0" == "$BASH_SOURCE" ]]; then run_updater "$@"; fi
