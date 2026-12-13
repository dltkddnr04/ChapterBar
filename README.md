# ChapterBar

**한국어** | [English](README.en.md)

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

Safari의 YouTube를 위한 macOS Touch Bar 앱. 챕터 탐색, 다시보기 히트맵, 재생 제어를 지원합니다.

## 설치 및 최초 설정

> [!IMPORTANT]
> 앱 설치만으로는 작동하지 않습니다. Safari의 Apple Events JavaScript 실행과 macOS 자동화 권한을 반드시 허용해야 합니다.

1. [최신 릴리스](https://github.com/dltkddnr04/ChapterBar/releases/latest)에서 `ChapterBar-macOS-universal.zip`을 받아 압축을 풀고, ChapterBar.app을 응용 프로그램 폴더로 옮깁니다.
2. Safari → 설정 → 고급 → **웹 개발자용 기능 보기**(Show features for web developers)를 켭니다. 이전 Safari에서는 개발자용 메뉴 보기 옵션을 켭니다.
3. Safari → 설정 → 개발자(Developer) → 자동화 → **Apple Events의 JavaScript 허용**(Allow JavaScript from Apple Events)을 켭니다. 이전 Safari에서는 메뉴 막대의 개발자용(Develop) 메뉴에서 같은 옵션을 찾으세요.
4. ChapterBar를 실행합니다. macOS가 실행을 차단하면 출처를 확인한 뒤 시스템 설정 → 개인정보 보호 및 보안에서 해당 앱만 허용합니다.
5. Safari에서 일반 YouTube 영상(`www.youtube.com/watch?v=...`)을 열고 Safari를 전면에 둡니다. ChapterBar가 Safari를 제어하도록 요청하는 macOS 팝업에서 **허용**을 선택합니다.

Touch Bar가 있는 Mac이 필요하며 Chrome 등 다른 브라우저는 지원하지 않습니다. 챕터를 탭하면 시작 지점으로 이동하고, 재생바를 드래그하면 연속 탐색합니다.

### 작동하지 않나요?

- 시스템 설정 → 개인정보 보호 및 보안 → 자동화(Automation) → ChapterBar → Safari를 허용합니다(요청 이후 항목이 나타납니다).
- Safari의 Apple Events JavaScript 허용 설정과 일반 YouTube 영상 탭을 다시 확인하세요.
- 메뉴 막대의 ChapterBar 아이콘에서 활성화 또는 Touch Bar 다시 열기를 선택한 뒤 Safari로 돌아갑니다.

Apple Events JavaScript 설정은 Safari 전체에 적용됩니다. 신뢰하는 자동화 앱에만 권한을 부여하세요. ChapterBar를 사용하지 않을 때는 해당 설정과 권한을 해제할 수 있습니다.

[Safari 개발자 설정 안내](https://developer.apple.com/documentation/safari-developer-tools/developer-settings)

## 소스 빌드

Xcode Command Line Tools가 필요합니다.

```sh
bash build.sh
open build/ChapterBar.app
```

비공개 macOS API를 사용하며, 배포 앱은 ad-hoc 서명되어 있습니다(공증되지 않음). macOS 버전에 따라 호환성이 다를 수 있습니다.
