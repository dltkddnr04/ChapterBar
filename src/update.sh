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
installed_path(){
    [[ "$1" == /Applications/ChapterBar.app || "$1" == "$HOME/Applications/ChapterBar.app" ]] &&
    [[ -d "$1" && ! -L "$1" && -w "$(dirname "$1")" ]]
}
download(){
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 --connect-timeout 15 --max-time 180 "$@"
}
check_latest(){
    local url tag
    url=$(download -o /dev/null -w '%{url_effective}' "$repo/releases/latest")
    tag=$(release_tag "$url") || die "Unexpected release URL"
    local v
    v=$(printf '%s' "$tag" | cut -c2-)
    valid_version "$v" || die "Invalid release version"
    printf '%s\n' "$v"
}
prepare(){
    local app="$1" current="$2" target="$3"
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
    # The app has explicitly asked the user to trust this non-notarized release.
    if xattr -lr "$stage/unpacked/ChapterBar.app" | grep 'com.apple.quarantine' >/dev/null; then
        xattr -dr com.apple.quarantine "$stage/unpacked/ChapterBar.app" || die "Could not remove app quarantine."
    fi
    cp "$here/update.sh" "$here/install.sh" "$stage/"
    cp "$app/Contents/MacOS/ChapterBarSwap" "$stage/ChapterBarSwap"
    [[ -x "$stage/ChapterBarSwap" ]] || die "Atomic replacement helper unavailable."
    rm -f "$stage/$asset" "$stage/SHA256SUMS.txt"
    ready=1
    printf '%s\n' "$stage"
}
apply_update(){
    local app="$1" current="$2" target="$3" parent="$4"
    [[ "$parent" =~ ^[1-9][0-9]*$ ]] || die "Invalid parent process."
    installed_path "$app" || die "Invalid installed app path."
    newer "$target" "$current" || die "Invalid version transition."
    [[ "$(dirname "$here")" == "$(cd "$(dirname "$app")" && pwd -P)" && "$(basename "$here")" == .chapterbar-update.* && -O "$here" ]] || die "Invalid staging directory."
    local next="$here/unpacked/ChapterBar.app" i ready_version ready_pid
    mutation_pid=
    take_mutation_lock "$here/ChapterBarSwap" "$(dirname "$app")" "$here/lock-ready"
    trap release_mutation_lock EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    for i in $(seq 1 100); do
        if ! kill -0 "$parent" 2>/dev/null; then break; fi
        sleep 0.1
    done
    ! kill -0 "$parent" 2>/dev/null || die "App did not quit."
    recover_transactions "$app" "$here/ChapterBarSwap" "" "$here"
    check_app "$app" "$current" || die "Installed app changed during update."
    check_app "$next" "$target" || die "Staged app verification failed."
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
        open "$app" || true
        die "Update failed; previous version restored."
    }
    check_app "$app" "$target" || rollback
    open -n "$app" --args --update-ready "$here" || rollback
    for i in $(seq 1 100); do
        if [[ -f "$here/ready" && ! -L "$here/ready" ]]; then
            ready_version=$(sed -n '1p' "$here/ready"); ready_pid=$(sed -n '2p' "$here/ready")
            if [[ "$ready_version" == "$target" && "$ready_pid" =~ ^[1-9][0-9]*$ ]]; then
                sleep 1
                if kill -0 "$ready_pid" 2>/dev/null && [[ "$(ps -p "$ready_pid" -o uid= | tr -d ' ')" == "$(id -u)" ]]; then rm -rf "$here"; return 0; fi
                rollback
            fi
        fi
        sleep 0.1
    done
    rollback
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
}
run_updater(){
    [[ "$(uname -s)" == Darwin && "$(id -u)" != 0 ]] || die "Normal macOS user required."
    case "$1" in
        recover) [[ "$#" == 4 ]] || die "Invalid arguments"; recover_on_launch "$2" "$3" "$4" ;;
        check) [[ "$#" == 1 ]] || die "Invalid arguments"; check_latest ;;
        prepare) [[ "$#" == 4 ]] || die "Invalid arguments"; prepare "$2" "$3" "$4" ;;
        apply) [[ "$#" == 5 ]] || die "Invalid arguments"; apply_update "$2" "$3" "$4" "$5" ;;
        *) die "Invalid mode" ;;
    esac
}
if [[ "$0" == "$BASH_SOURCE" ]]; then run_updater "$@"; fi
