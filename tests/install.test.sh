#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./install.sh
# The short README command executes a completely downloaded script via bash -c.
[[ "$(bash -c "$(cat ./install.sh)" -- --help)" == *"--trust-release"* ]]
! grep -Eq "(/dev/tty|open -a Safari|read -r answer)" ./install.sh
[[ "$(release_tag "$repo/releases/tag/v0.1.29")" == v0.1.29 ]]
! release_tag 'https://example.com/releases/tag/v0.1.29'
! release_tag "$repo/releases/tag/not-a-version"
! release_tag "$repo/releases/tag/nested/v0.1.29"
! release_tag "$repo/releases/tag/v0.1.29?bad=1"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'test archive\n' >"$tmp/$asset"
(cd "$tmp" && shasum -a 256 "$asset" > SHA256SUMS.txt)
verify_archive "$tmp/$asset" "$tmp/SHA256SUMS.txt"
cp "$tmp/SHA256SUMS.txt" "$tmp/duplicate"
cat "$tmp/SHA256SUMS.txt" >>"$tmp/duplicate"
! verify_archive "$tmp/$asset" "$tmp/duplicate"
printf 'changed archive\n' >>"$tmp/$asset"
! verify_archive "$tmp/$asset" "$tmp/SHA256SUMS.txt"
printf 'PASS: installer release URL and checksum validation\n'

[[ "$(bash -c "$(cat ./install.sh)" -- --help)" == *"--prerelease"* ]]
release_page_fetch(){ printf '%s' "$1" > "$2"; }
release_page_parse(){
    [[ "$2" == prerelease ]] || return 1
    if [[ "$(cat "$1")" == 1 ]]; then echo '100 0.3.9 ready'; else echo '1 0.3.48 ready'; fi
}
[[ "$(latest_release_version prerelease)" == 0.3.48 ]]
! latest_release_version bogus
# Test API pagination, stale metadata, and partial publication without network.
release_page_fetch(){ printf '%s' "$1" > "$2"; }
release_page_parse(){
    case "$(cat "$1")" in
        1) echo '100 0.3.26 ready' ;;
        2) echo '3 0.3.27 ready' ;;
        *) return 1 ;;
    esac
}
[[ "$(latest_release_version)" == 0.3.27 ]]
release_page_parse(){ echo '1 0.3.28 pending'; }
! latest_release_version
release_page_parse(){ echo '0 none none'; }
! latest_release_version
release_page_fetch(){ return 22; }
! latest_release_version
echo 'PASS: metadata pagination and fail-closed API results'
# On macOS exercise the exact JXA parser used in production as well.
if [[ $(uname -s) == Darwin ]]; then
    printf '%s' '[{"tag_name":"v0.3.27","draft":false,"prerelease":false,"published_at":"2026-12-15T00:00:00Z","assets":[{"name":"ChapterBar-macOS-universal.zip","state":"uploaded","size":100},{"name":"SHA256SUMS.txt","state":"uploaded","size":97}]}]' > "$tmp/api.json"
    sed 's/"prerelease":false/"prerelease":true/' "$tmp/api.json" > "$tmp/preview.json"
    ( source ./install.sh
      [[ "$(release_page_parse "$tmp/preview.json" prerelease)" == '1 0.3.27 ready' ]]
      [[ "$(release_page_parse "$tmp/preview.json")" == '1 none none' ]]
    )
    # The earlier shell mock shadows this function; invoke the real command.
    [[ "$(/usr/bin/osascript -l JavaScript -e "$(release_selector_source)" "$tmp/api.json")" == '1 0.3.27 ready' ]]
fi

install_version_allowed 0.3.30 0.3.30
install_version_allowed 0.3.30 0.3.31
install_version_allowed 0.9.99 0.10.0
if install_version_allowed 0.3.30 0.3.29; then exit 1; fi
if install_version_allowed 0.10.0 0.9.99; then exit 1; fi
if install_version_allowed 0.3.30 '0.3.031'; then exit 1; fi
echo 'PASS: same-version repair and monotonic installer version policy'
