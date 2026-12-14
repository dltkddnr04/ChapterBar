# ChapterBar

**한국어** | [English](README.en.md)

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

Safari의 YouTube를 위한 macOS Touch Bar 앱. 챕터 탐색, 다시보기 히트맵, 재생 제어를 지원합니다.

![ChapterBar 실제 Touch Bar 화면](assets/touch-bar-preview-v0.1.26.webp)

<details>
<summary>Safari 재생 화면 보기</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

예시 영상: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc) (19:23).

</details>

## 사용법

- **탭 (챕터 이동):** 재생바의 원하는 챕터를 가볍게 터치하면 해당 챕터의 시작 지점으로 이동합니다.
- **롱터치 / 드래그 (정밀 탐색):** 원하는 위치를 0.5초 이상 누르거나 재생바를 좌우로 드래그한 후 손을 떼면 챕터 경계에 구애받지 않고 해당 재생 위치로 이동합니다.

## 설치

Touch Bar가 있는 Mac과 Safari가 필요합니다.

### 원커맨드 설치 및 업데이트 (권장)

```bash
( installer=$(mktemp) && trap 'rm -f "$installer"' EXIT && curl -fsSL https://raw.githubusercontent.com/dltkddnr04/ChapterBar/main/install.sh -o "$installer" && bash "$installer" )
```

최신 공식 릴리스 다운로드, SHA-256 및 코드 서명 검사, 기존 앱 종료 및 교체, 실행까지 진행합니다. 동일 명령을 다시 실행하면 업데이트됩니다. 관리자 권한이나 Homebrew는 필요하지 않습니다. 기본 설치 위치는 `/Applications`이며, 쓰기 권한이 없고 기존 설치가 없다면 `~/Applications`를 사용합니다.

공증되지 않은 앱이므로 격리 속성 제거는 신뢰 여부를 명시적으로 확인한 뒤 ChapterBar에 한해서만 수행합니다. Safari 개발자 설정과 macOS 자동화 권한은 최초 설치 시 직접 승인해야 합니다. 최초 설치 시 앱의 Safari 연결 설정 마법사가 안내합니다. 메뉴 막대의 **Safari 연결 설정…**에서도 다시 열 수 있습니다. Safari 설정값은 자동으로 변경하지 않습니다.

[설치 스크립트 소스 확인](install.sh)

### 앱에서 업데이트

v0.1.33부터 메뉴 막대 ChapterBar 아이콘 → **업데이트 확인…**에서 최신 버전을 확인하고 설치할 수 있습니다. `/Applications` 또는 `~/Applications`에 설치되어 있고 쓰기 권한이 필요합니다. 업데이트 중 잠시 종료되며 자동으로 다시 실행됩니다. Safari 설정은 변경하지 않습니다. 이전 버전은 위 설치 명령으로 먼저 업데이트하세요.

### 수동 설치

> [!IMPORTANT]
> 아래 초기 설정을 완료해야 작동합니다.

1. [최신 릴리스](https://github.com/dltkddnr04/ChapterBar/releases/latest) → ZIP 다운로드 → 압축 해제 → 응용 프로그램 폴더로 이동
2. Safari → 설정 → 고급 → **웹 개발자용 기능 보기** 켜기
3. Safari → 설정 → 개발자 → 자동화 → **Apple Events의 JavaScript 허용** 켜기
4. ChapterBar 실행 → Safari에서 YouTube 영상 열기
5. Safari 제어 권한 요청 → **허용**

구버전 Safari: 3번 설정은 메뉴 막대의 개발자용 메뉴에 있습니다.

### 문제 해결

- 실행 차단: 시스템 설정 → 개인정보 보호 및 보안 → 출처 확인 후 ChapterBar 허용
- 권한 거부: 시스템 설정 → 개인정보 보호 및 보안 → 자동화 → ChapterBar → Safari 켜기
- 표시 안 됨: 메뉴 막대 아이콘 → Touch Bar 다시 열기

자동화 권한은 신뢰하는 앱에만 부여하세요.

#### 실행이 계속 차단될 때

공증되지 않은 앱이므로 업데이트 후에도 실행이 차단될 수 있습니다. [공식 릴리스](https://github.com/dltkddnr04/ChapterBar/releases/latest)에서 받은 ZIP의 SHA-256을 `SHA256SUMS.txt`와 비교한 뒤, 신뢰할 수 있는 앱임을 확인한 경우에만 실행하세요.

```bash
codesign --verify --deep --strict /Applications/ChapterBar.app &&
xattr -dr com.apple.quarantine /Applications/ChapterBar.app &&
open /Applications/ChapterBar.app
```

서명 검사가 실패하거나 실제 악성코드 경고가 표시되면 실행하지 마세요. 이 명령은 ChapterBar의 격리 속성만 제거합니다.

## 소스 빌드

Xcode Command Line Tools가 필요합니다.

```sh
bash build.sh
open build/ChapterBar.app
```

비공개 macOS API를 사용하며, 배포 앱은 ad-hoc 서명되어 있습니다(공증되지 않음). macOS 버전에 따라 호환성이 다를 수 있습니다.
