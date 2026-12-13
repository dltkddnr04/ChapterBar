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
    tag=$(basename "$1")
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    printf '%s\n' "$tag"
}
verify_archive(){
    local expected actual
    expected=$(awk -v asset="$asset" 'NF==2 && $2==asset && length($1)==64 && $1 ~ /^[a-fA-F0-9]+$/ {n++; h=tolower($1)} END {if(n!=1)exit 1; print h}' "$2") || return 1
    actual=$(shasum -a 256 "$1" | awk '{print $1}') || return 1
    [[ "$actual" == "$expected" ]]
}
ask(){
    local answer
    printf '%s [y/N] ' "$1" >/dev/tty 2>/dev/null || return 1
    read -r answer </dev/tty || return 1
    [[ "$answer" == y || "$answer" == Y || "$answer" == yes || "$answer" == YES ]]
}
main(){
    if [[ "$#" == 1 && "$1" == --help ]]; then
        say "Usage: bash install.sh [--skip-setup]"
        say "Installs or updates ChapterBar; --skip-setup skips Safari guidance, not security consent."
        return 0
    fi
    local setup=1
    if [[ "$#" == 1 && "$1" == --skip-setup ]]; then setup=0
    elif [[ "$#" != 0 ]]; then die "Unknown argument. Use --help."; fi
    [[ "$(uname -s)" == Darwin ]] || die "macOS required."
    [[ "$(id -u)" != 0 ]] || die "Run as your normal user, not with sudo."
    local tag url version bundle dest
    old_moved=0; finished=0
    work=$(mktemp -d)
    stage=; backup=; app=
    cleanup(){
        local rc=$?
        trap - EXIT
        if [[ "$finished" == 0 && "$old_moved" == 1 && ! -e "$app" && -e "$backup" ]]; then
            mv "$backup" "$app" || say "Restore manually / 수동 복구: $backup -> $app" >&2
        fi
        if [[ -n "$stage" && -d "$stage" ]]; then
            # Preserve a backup if rollback itself failed.
            if [[ -n "$backup" && -e "$backup" && "$finished" == 0 ]]; then
                say "Previous version preserved at: $backup" >&2
            else
                rm -rf "$stage"
            fi
        fi
        rm -rf "$work"
        exit "$rc"
    }
    # EXIT trap must run while main's local variables still exist.
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    say "[1/6] Latest release / 최신 릴리스 확인"
    url=$(curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 90 -o /dev/null -w '%{url_effective}' "$repo/releases/latest")
    tag=$(release_tag "$url") || die "Unexpected release URL: $url"
    version=$(printf '%s' "$tag" | cut -c2-)
    say "ChapterBar $tag"
    say "[2/6] Download & verify / 다운로드 및 검증"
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
    say "[3/6] Prepare installation / 설치 준비"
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
    backup="$stage/previous.app"
    ditto "$bundle" "$stage/ChapterBar.app"
    codesign --verify --deep --strict "$stage/ChapterBar.app" || die "Staged signature verification failed."
    say "ChapterBar is ad-hoc signed and not Apple-notarized."
    say "SHA-256 and code integrity checks do not certify that an app is malware-free."
    if ask "Trust this official release and remove quarantine from ChapterBar only? / 이 릴리스를 신뢰하고 ChapterBar의 격리 속성만 제거할까요?"; then
        # Remove only an existing attribute on this verified staged bundle.
        if xattr -lr "$stage/ChapterBar.app" | grep 'com.apple.quarantine' >/dev/null; then
            xattr -dr com.apple.quarantine "$stage/ChapterBar.app" || die "Could not remove quarantine."
        fi
    else
        say "Quarantine unchanged. If blocked, use macOS Privacy & Security after verifying the source."
    fi
    say "[4/6] Install or update / 설치 또는 업데이트"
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
    if [[ -e "$app" ]]; then mv "$app" "$backup"; old_moved=1; fi
    mv "$stage/ChapterBar.app" "$app"
    if ! codesign --verify --deep --strict "$app"; then
        mv "$app" "$stage/failed.app"
        die "Installed signature verification failed; restoring previous app."
    fi
    finished=1
    say "Installed: $app ($tag)"
    say "[5/6] Safari setup / Safari 초기 설정"
    if [[ "$setup" == 1 ]]; then
        say "Safari requires two settings. Existing permissions are preserved."
        say "1. Safari > Settings > Advanced > Show features for web developers"
        say "   Safari > 설정 > 고급 > 웹 개발자용 기능 보기"
        say "2. Safari > Settings > Developer > Automation > Allow JavaScript from Apple Events"
        say "   Safari > 설정 > 개발자 > 자동화 > Apple Events의 JavaScript 허용"
        say "   Older Safari: Develop menu."
        if ask "Open Safari to check these settings? / Safari 설정을 확인할까요?"; then
            open -a Safari || say "Open Safari manually."
            printf '%s' "Press Return after enabling both settings / 설정 완료 후 Enter: " >/dev/tty
            read -r _ </dev/tty || true
        fi
    else
        say "Setup guidance skipped. Safari settings must already be enabled."
    fi
    say "[6/6] Launch / 실행"
    if ! open "$app"; then
        say "Installed successfully, but macOS could not launch the app."
        say "Check System Settings > Privacy & Security; never override a malware warning."
        exit 1
    fi
    say "Open a YouTube video in Safari and choose Allow if macOS asks whether ChapterBar may control Safari."
    say "Safari에서 YouTube를 열고 ChapterBar의 Safari 제어 권한 요청에 허용을 선택하세요."
    say "If denied: System Settings > Privacy & Security > Automation > ChapterBar > Safari."
    say "Update / 업데이트: run this same installer again."
    exit 0
}
if [[ "$0" == "$BASH_SOURCE" ]]; then main "$@"; fi
