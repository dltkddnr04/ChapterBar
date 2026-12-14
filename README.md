# ChapterBar Transport Lab

**실험 전용 브랜치. 정식 제품에 병합하거나 릴리스하지 않습니다.**

[Actions](https://github.com/dltkddnr04/ChapterBar/actions)에서 이 브랜치의 Transport Lab 워크플로 아티팩트를 내려받아 ZIP을 풉니다. 정식 ChapterBar를 종료하고 별도 앱 `ChapterBarTransportLab.app`을 실행하세요. 정식 앱을 덮어쓰지 않으며, 앱 내부 업데이트 기능은 제공하지 않습니다. 두 앱은 같은 YouTube 페이지와 Touch Bar를 사용하므로 동시에 실행하지 마세요. Safari 페이지를 새로고침하고 A/B/C/D/E를 비교합니다. C에는 별도의 ChapterBar Transport Lab Bridge 확장을 활성화해야 합니다. 복귀하려면 Lab을 종료하고 페이지를 새로고침한 다음 정식 앱을 실행합니다.

<h1 align="center"><img src="assets/chapterbar-heatmap.svg" width="112" height="112" alt="ChapterBar"><br>ChapterBar</h1>

**한국어** | [English](README.en.md)

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

Safari의 YouTube를 위한 macOS Touch Bar 앱. 챕터 탐색, 다시보기 히트맵, 재생 제어를 지원합니다.

![ChapterBar 실제 Touch Bar 화면](assets/touch-bar-preview-v0.1.26.webp)

<details>
<summary>Safari 재생 화면 보기</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

예시 영상: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc) (19:23).

</details>

## 설치

Touch Bar가 있는 Mac과 Safari가 필요합니다.

### 설치 명령어

터미널에 아래 명령어를 붙여넣고 실행하세요.

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release
```

앱이 열리면 Safari 연결 설정 마법사의 안내를 따라 주세요.

<sub>공식 배포본을 신뢰하는 경우에만 실행하세요. `--trust-release`는 ChapterBar의 격리 속성 제거를 허용합니다. [설치 스크립트](install.sh)</sub>

<details>
<summary>수동 설치</summary>

1. [최신 릴리스](https://github.com/dltkddnr04/ChapterBar/releases/latest)에서 ZIP을 다운로드합니다.
2. 압축을 풀고 ChapterBar를 응용 프로그램 폴더로 옮깁니다.
3. ChapterBar를 실행합니다.
4. 메뉴 막대의 ChapterBar 아이콘 → **Safari 연결 설정…**을 선택하고 안내를 따릅니다.

</details>

### 0.2.0 실시간 연결 (선택 사항)

Safari 설정 → 개발자에서 서명되지 않은 확장 허용을 선택한 후, 확장 프로그램에서 **ChapterBar Live Bridge**를 활성화하고 YouTube 접근을 허용하세요. 이 기능은 로컬 WebSocket을 사용하며 외부 서버가 필요하지 않습니다. 확장이 연결되지 않으면 기존 Apple Events 경로를 사용합니다. 개발자 설정이 필요 없는 서명된 배포는 아직 지원하지 않습니다.

### 통신 방식 비교 (0.2.4)

메뉴 막대의 통신 방식 비교에서 A(기본값: 트리거 기반 Apple Events), B(활성 구간 60Hz 상한), C(WebSocket, 미연결 시 Apple Events), D(실제 영상 제어 없는 로컬 렌더링)를 선택할 수 있습니다. 같은 영상에서 각 모드로 동일한 조작을 5초 이상 반복하고 통신 성능 측정값 복사를 선택하세요. 확장 경로 비교 전에는 페이지를 새로고침하세요. CPU는 앱 자체 평균이며 drawRect는 물리 화면 주사율이 아닙니다.

## 사용법

Safari에서 YouTube 영상을 재생하세요.

- **탭:** 챕터 시작 지점으로 이동
- **롱터치:** 원하는 재생 위치로 이동 (초기 176.5ms, 터치 습관에 맞춰 자동 조정)
- **드래그:** YouTube 재생바의 탐색 UI를 직접 조작하고 종료 시 기존 재생 상태 복원. YouTube 재생바를 드래그해도 Touch Bar가 가변 갱신 빈도로 따라갑니다.
- **재생 버튼:** 재생 / 일시 정지

터치 학습 데이터는 최근 7일간 최대 128개의 유효 터치만 보관합니다. 메뉴 막대의 **터치 학습 초기화**를 선택하면 기본값 176.5 ms로 돌아갑니다.

## 문제 해결

<details>
<summary>Touch Bar가 표시되지 않을 때</summary>

메뉴 막대의 ChapterBar 아이콘 → **Touch Bar 다시 열기**

</details>

<details>
<summary>Safari 연결이 되지 않을 때</summary>

메뉴 막대의 ChapterBar 아이콘 → **Safari 연결 설정…**

자동화 권한을 거부했다면 시스템 설정 → 개인정보 보호 및 보안 → 자동화 → ChapterBar → Safari를 켜세요.

</details>

<details>
<summary>앱 실행이 차단될 때</summary>

ChapterBar는 Apple 공증을 받지 않은 앱입니다. 공식 릴리스의 ZIP과 `SHA256SUMS.txt`를 비교하여 확인하고, 신뢰하는 경우에만 시스템 설정 → 개인정보 보호 및 보안에서 실행을 허용하세요.

응용 프로그램 폴더에 설치한 앱의 격리 속성만 제거하려면 다음 명령어를 사용하세요.

```bash
codesign --verify --deep --strict /Applications/ChapterBar.app &&
xattr -dr com.apple.quarantine /Applications/ChapterBar.app &&
open /Applications/ChapterBar.app
```

서명 검사가 실패하거나 악성코드 경고가 표시되면 실행하지 마세요.

</details>

## 개발

<details>
<summary>소스 빌드</summary>

Xcode Command Line Tools가 필요합니다.

```bash
bash build.sh
open build/ChapterBar.app
```

비공개 macOS API를 사용합니다. macOS 버전에 따라 호환성이 다를 수 있습니다.

</details>

### E 모드: 통합 요청

A와 E에서 같은 영상의 Touch Bar 스크러빙을 각각 5초 이상 반복하고 측정값을 복사합니다. E는 명령과 상태 조회를 같은 Safari JavaScript 호출에서 실행합니다. 통합 RTT와 전체 Apple Events 트랜잭션 빈도를 별도로 표시합니다. 외부 브라우저 조작의 감지 Polling은 여전히 필요합니다.

### 자동 벤치마크 (F1–F4)

Safari 일반 창에서 10초 이상 영상을 일시정지하고 Transport Lab 메뉴의 **자동 벤치마크 시작**을 선택합니다. 다른 앱이나 탭으로 전환하지 마세요. 120개의 동일 좌표를 방식별로 실행하고 결과를 자동 복사합니다. 정식 앱과 확장 설치가 필요하지 않습니다. 실패한 저수준 경로는 대체 실행하지 않고 UNAVAILABLE로 표시합니다. 원래 일시정지 위치 복구는 페이지가 그대로일 때만 시도합니다. 실제 물리적 Touch Bar 지연은 측정하지 않습니다.
