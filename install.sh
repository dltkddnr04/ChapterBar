#!/bin/bash
# Install or update the official ChapterBar release. No sudo or global security changes.
set -euo pipefail
repo=https://github.com/dltkddnr04/ChapterBar
asset=ChapterBar-macOS-universal.zip
say(){ printf '%s\n' "$*"; }
die(){ say "Error / 오류: $*" >&2; exit 1; }
release_tag(){
    local tag
    [[ "$1" == "$repo/releases/tag/"* ]] || return 1
    tag=${1#"$repo/releases/tag/"}
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    printf '%s\n' "$tag"
}
verify_archive(){
    local expected actual
    expected=$(awk -v asset="$asset" 'NF==2 && $2==asset && length($1)==64 && $1 ~ /^[a-fA-F0-9]+$/ {n++; h=tolower($1)} END {if(n!=1)exit 1; print h}' "$2") || return 1
    actual=$(shasum -a 256 "$1" | awk '{print $1}') || return 1
    [[ "$actual" == "$expected" ]]
}
# Both installer and updater use the same kernel lock. A crashed parent
# cannot strand the lock. The marker lives in our private temporary directory.
take_mutation_lock(){
    local helper="$1" dest="$2" marker="$3" i
    [[ ! -e "$dest/.chapterbar-mutation.lock" && ! -L "$dest/.chapterbar-mutation.lock" ]] || die "Legacy lock present; confirm no older updater is running before removing it."
    if ! "$helper" --supports-lock >/dev/null 2>&1; then
        [[ ! -e "$dest/.chapterbar-mutation.flock" ]] || die "Modern lock requires v0.3.4 or newer installer."
        mkdir "$dest/.chapterbar-mutation.lock" 2>/dev/null || die "Another installation/update is active."
        legacy_mutation_lock="$dest/.chapterbar-mutation.lock"
        return 0
    fi
    "$helper" --hold-lock "$dest/.chapterbar-mutation.flock" "$marker" "$$" >/dev/null 2>&1 &
    mutation_pid=$!
    for i in $(seq 1 40); do
        if [[ -f "$marker" && ! -L "$marker" ]] && kill -0 "$mutation_pid" 2>/dev/null; then return 0; fi
        kill -0 "$mutation_pid" 2>/dev/null || break
        sleep 0.05
    done
    release_mutation_lock
    die "Another installer/update is active or the mutation lock is unavailable."
}
release_mutation_lock(){
    if [[ -n "${legacy_mutation_lock:-}" ]]; then rmdir "$legacy_mutation_lock" 2>/dev/null || true; legacy_mutation_lock=; fi
    if [[ -n "${mutation_pid:-}" ]]; then kill "$mutation_pid" 2>/dev/null || true; wait "$mutation_pid" 2>/dev/null || true; mutation_pid=; fi
}
recovery_bundle_version(){
    [[ -d "$1" && ! -L "$1" && -x "$1/Contents/MacOS/ChapterBar" ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null)" == local.touchbarchapters.app ]] || return 1
    codesign --verify --deep --strict "$1" >/dev/null 2>&1 || return 1
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist"
}
# Caller holds mutation lock. Recovery never replaces a running app, follows a
# symlink or deletes an unidentified bundle. The installed app wins unless an
# unacknowledged exchange has a verified previous version and no running app.
recover_transactions(){
    local app="$1" helper="$2" running="$3" exclude="$4" d next old target installed saved ack
    for d in "$(dirname "$app")"/.chapterbar-update.* "$(dirname "$app")"/.chapterbar-install.*; do
        [[ "$d" != "$exclude" && -d "$d" && ! -L "$d" && -O "$d" && -f "$d/transaction" && ! -L "$d/transaction" ]] || continue
        old=$(sed -n '1p' "$d/transaction"); target=$(sed -n '2p' "$d/transaction")
        [[ "$old" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$target" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$old" != "$target" ]] || continue
        if [[ "$(basename "$d")" == .chapterbar-update.* ]]; then
            [[ -d "$d/unpacked" && ! -L "$d/unpacked" ]] || continue
            next="$d/unpacked/ChapterBar.app"
        else next="$d/ChapterBar.app"; fi
        installed=$(recovery_bundle_version "$app" || true); saved=$(recovery_bundle_version "$next" || true)
        ack=
        if [[ -f "$d/committed" && ! -L "$d/committed" ]]; then ack=$(sed -n '1p' "$d/committed"); fi
        if [[ "$installed" == "$old" && "$saved" == "$target" ]]; then
            # No exchange occurred, or it already rolled back.
            rm -rf "$d"
        elif [[ "$installed" == "$target" && "$saved" == "$old" ]]; then
            if [[ "$ack" == "$target" ]]; then rm -rf "$d"
            elif [[ "$running" == "$target" ]]; then
                say "Uncommitted previous version preserved at $next" >&2
            elif [[ -z "$running" ]] && ! pgrep -u "$(id -u)" -x ChapterBar >/dev/null; then
                "$helper" "$app" "$next" || die "Interrupted update preserved at $d"
                [[ "$(recovery_bundle_version "$app")" == "$old" ]] || die "Recovery verification failed: $d"
                rm -rf "$d"
            fi
        fi
    done
}
# A startup receipt alone is not a commit.
write_commit(){
    local stage="$1" version="$2" marker
    marker=$(mktemp "$stage/.commit.XXXXXXXX") || return 1
    if ! printf '%s\n' "$version" > "$marker" || ! mv -f "$marker" "$stage/committed"; then
        rm -f "$marker"; return 1
    fi
}
startup_process_alive(){
    local pid="$1" comm
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] && kill -0 "$pid" 2>/dev/null &&
    [[ "$(ps -p "$pid" -o uid= | tr -d ' ')" == "$(id -u)" ]] || return 1
    comm=$(ps -p "$pid" -o comm=) || return 1
    [[ "$comm" == */ChapterBar || "$comm" == ChapterBar ]]
}
await_startup(){
    local stage="$1" target="$2" i ready_version ready_pid j
    for i in $(seq 1 100); do
        if [[ -f "$stage/ready" && ! -L "$stage/ready" ]]; then
            ready_version=$(sed -n '1p' "$stage/ready")
            ready_pid=$(sed -n '2p' "$stage/ready")
            if [[ "$ready_version" == "$target" ]] && startup_process_alive "$ready_pid"; then
                for j in 1 2 3 4 5; do sleep .2; startup_process_alive "$ready_pid" || return 1; done
                write_commit "$stage" "$target"
                return $?
            fi
        fi
        sleep .1
    done
    return 1
}
main(){
    if [[ "$#" == 1 && "$1" == --help ]]; then
        say "Usage: bash install.sh [--trust-release]"
        say "--trust-release: remove quarantine only from the verified ChapterBar bundle."
        return 0
    fi
    local trust=0 setup=1
    while [[ "$#" -gt 0 ]]; do
        case "$1" in
            --trust-release) trust=1 ;;
            --skip-setup) setup=0 ;;
            *) die "Unknown argument. Use --help." ;;
        esac
        shift
    done
    [[ "$(uname -s)" == Darwin ]] || die "macOS required."
    [[ "$(id -u)" != 0 ]] || die "Run as your normal user, not with sudo."
    local tag url version bundle dest
    finished=0
    work=$(mktemp -d)
    stage=; backup=; app=; mutation_pid=; swapped=0; swap_attempted=0; swap_helper=
    cleanup(){
        local rc=$?
        trap - EXIT
        if [[ "$finished" == 0 && "$swapped" == 1 && -d "$backup" && -d "$app" ]]; then
            if ! pgrep -u "$(id -u)" -x ChapterBar >/dev/null && "$swap_helper" "$app" "$backup"; then swapped=0; open "$app" || true; else say "Previous version preserved at: $backup" >&2; fi
        fi
        if [[ -n "$stage" && -d "$stage" ]]; then
            # Preserve both directories after an interrupted/ambiguous exchange.
            if [[ "$swap_attempted" == 1 && ( "$finished" == 0 || -f "$stage/transaction" ) ]]; then
                say "Installation staging preserved at: $stage" >&2
            else
                rm -rf "$stage"
            fi
        fi
        release_mutation_lock
        rm -rf "$work"
        exit "$rc"
    }
    # Cleanup state is global so error exits can restore the previous bundle.
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    say "최신 버전 확인 중…"
    url=$(curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 90 -o /dev/null -w '%{url_effective}' "$repo/releases/latest")
    tag=$(release_tag "$url") || die "Unexpected release URL: $url"
    version=$(printf '%s' "$tag" | cut -c2-)
    say "ChapterBar $tag"
    say "다운로드 중…"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 180 -o "$work/$asset" "$repo/releases/download/$tag/$asset"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 60 -o "$work/SHA256SUMS.txt" "$repo/releases/download/$tag/SHA256SUMS.txt"
    verify_archive "$work/$asset" "$work/SHA256SUMS.txt" || die "SHA-256 mismatch. Nothing installed."
    mkdir "$work/unpacked"
    ditto -x -k "$work/$asset" "$work/unpacked"
    bundle="$work/unpacked/ChapterBar.app"
    [[ -d "$bundle" && ! -L "$bundle" && -x "$bundle/Contents/MacOS/ChapterBar" ]] || die "Invalid app bundle."
    codesign --verify --deep --strict "$bundle" || die "Code signature verification failed."
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle/Contents/Info.plist")" == local.touchbarchapters.app ]] || die "Unexpected bundle identifier."
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$bundle/Contents/Info.plist")" == "$version" ]] || die "Release version mismatch."
    # Update the existing location rather than silently creating a duplicate.
    if [[ -e /Applications/ChapterBar.app || -L /Applications/ChapterBar.app ]]; then
        dest=/Applications
    elif [[ -e "$HOME/Applications/ChapterBar.app" || -L "$HOME/Applications/ChapterBar.app" ]]; then
        dest="$HOME/Applications"
    elif [[ -w /Applications ]]; then
        dest=/Applications
    else
        dest="$HOME/Applications"
    fi
    mkdir -p "$dest"
    [[ -w "$dest" ]] || die "Cannot update $dest; ask its administrator to move or remove the previous app first."
    app="$dest/ChapterBar.app"
    [[ ! -L "$app" ]] || die "Refusing to replace a symbolic link: $app"
    if [[ -e "$app" ]]; then
        [[ -d "$app" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" == local.touchbarchapters.app ]] || die "Unexpected existing app: $app"
    fi
    stage=$(mktemp -d "$dest/.chapterbar-install.XXXXXXXX")
    backup="$stage/ChapterBar.app"
    ditto "$bundle" "$backup"
    codesign --verify --deep --strict "$stage/ChapterBar.app" || die "Staged signature verification failed."
    # Explicit command-line opt-in; never prompt or change global security settings.
    if [[ "$trust" == 1 ]]; then
        if xattr -lr "$stage/ChapterBar.app" | grep 'com.apple.quarantine' >/dev/null; then
            xattr -dr com.apple.quarantine "$stage/ChapterBar.app" || die "Could not remove quarantine."
        fi
    fi
    swap_helper="$work/unpacked/ChapterBar.app/Contents/MacOS/ChapterBarSwap"
    [[ -x "$swap_helper" ]] || die "Atomic installation helper missing."
    take_mutation_lock "$swap_helper" "$dest" "$stage/lock-ready"
    say "설치 중…"
    # Stop only ChapterBar processes belonging to this user.
    if pgrep -u "$(id -u)" -x ChapterBar >/dev/null; then
        pkill -TERM -u "$(id -u)" -x ChapterBar || true
        local i
        for i in 1 2 3 4 5 6 7 8 9 10; do
            if ! pgrep -u "$(id -u)" -x ChapterBar >/dev/null; then break; fi
            sleep 0.5
        done
        if pgrep -u "$(id -u)" -x ChapterBar >/dev/null; then die "ChapterBar is still running. Quit it and rerun."; fi
    fi
    recover_transactions "$app" "$swap_helper" "" "$stage"
    [[ ! -L "$app" ]] || die "Destination changed to a symbolic link."
    if [[ -e "$app" ]]; then
        [[ -d "$app" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" == local.touchbarchapters.app ]] || die "Destination changed during installation."
        old_version=$(recovery_bundle_version "$app") || die "Installed bundle failed verification."
        if [[ "$old_version" != "$version" ]]; then printf '%s\n%s\n' "$old_version" "$version" > "$stage/transaction"; fi
        swap_attempted=1
        "$swap_helper" "$app" "$backup" || die "Atomic replacement failed; installed app unchanged."
        swapped=1
    else
        mv "$backup" "$app"
    fi
    if ! codesign --verify --deep --strict "$app"; then
        if [[ "$swapped" == 0 ]]; then mv "$app" "$stage/failed.app"; fi
        die "Installed signature verification failed; restoring previous app when available."
    fi
    # New bundles support install-stage startup receipts. Keep the older
    # installer path compatible while the release workflow is publishing.
    local major minor patch
    IFS=. read -r major minor patch <<< "$version"
    if [[ "$swapped" == 1 ]] && (( major>0 || minor>3 || (minor==3 && patch>=6) )); then
        if ! open -n "$app" --args --update-ready "$stage" || ! await_startup "$stage" "$version"; then
            say "Startup not confirmed; previous version retained for recovery." >&2
            exit 1
        fi
        finished=1
        rm -rf "$stage"; stage=
        say "설치 완료: ChapterBar $tag"
        exit 0
    fi
    finished=1
    # Safari setup belongs entirely to the app, not the terminal.
    launch_app(){
        if [[ "$setup" == 1 && ! -e "$backup" ]]; then
            open "$app" --args --setup
        else
            open "$app"
        fi
    }
    if ! launch_app; then
        finished=0
        say "Installed bundle could not be launched; attempting rollback when available."
        say "Check System Settings > Privacy & Security; never override a malware warning."
        exit 1
    fi
    say "설치 완료: ChapterBar $tag"
    exit 0
}
if [[ "$0" == "${BASH_SOURCE[0]:-$0}" ]]; then main "$@"; fi
