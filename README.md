# ChapterBar

**한국어** | [English](README.en.md)

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

Safari의 YouTube를 위한 macOS Touch Bar 앱. 챕터 탐색, 다시보기 히트맵, 재생 제어를 지원합니다.

## 설치

[최신 릴리스](https://github.com/dltkddnr04/ChapterBar/releases/latest)에서 Universal ZIP을 받아 압축을 풀고 ChapterBar를 실행하세요.

- Touch Bar가 있는 Intel 또는 Apple Silicon Mac과 Safari 필요
- Safari 개발자 설정에서 **Apple Events의 JavaScript 허용** 활성화
- macOS가 실행을 차단하면 시스템 설정 → 개인정보 보호 및 보안에서 앱을 확인 후 허용

챕터를 탭하면 시작 지점으로 이동하고, 재생바를 드래그하면 연속 탐색합니다.

## 소스 빌드

Xcode Command Line Tools가 필요합니다.

```sh
bash build.sh
open build/ChapterBar.app
```

비공개 macOS API를 사용하며, 배포 앱은 ad-hoc 서명되어 있습니다(공증되지 않음). macOS 버전에 따라 호환성이 다를 수 있습니다.
