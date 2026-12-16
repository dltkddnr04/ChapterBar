<h1 align="center"><img src="assets/chapterbar-heatmap.svg" width="112" height="112" alt="ChapterBar"><br>ChapterBar</h1>

**한국어** | [English](README.en.md)

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

Safari의 YouTube를 위한 macOS Touch Bar 앱. 챕터 탐색, 다시보기 히트맵, 재생 제어를 지원합니다.

한국어와 영어를 지원합니다. 기본적으로 macOS의 선호 언어 순서를 따르며, 두 언어 모두 목록에 없으면 영어로 표시합니다. 앱 언어만 바꾸려면 시스템 설정 → 일반 → 언어 및 지역 → 응용 프로그램에서 ChapterBar를 추가하고 언어를 선택한 뒤 앱을 다시 여세요.

**타임라인**

![타임라인](assets/timeline.png)

**와이드**

![와이드](assets/wide.png)

**챕터 캐러셀**

![챕터 캐러셀](assets/chapter_carousel.png)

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

### 연결 방식

Safari의 Apple Events JavaScript 허용 및 macOS 자동화 권한만 필요합니다. 확장 프로그램, WebSocket, 로컬 서버는 필요하지 않습니다. 일반 창에서는 저수준 Apple Events로 명령과 상태를 한 번에 교환하고, 전체 화면 대상 확인에는 기존 AppleScript 경로를 유지합니다. 통신은 가변 속도이며 렌더링과 분리됩니다. 0.2.x에서 업데이트한 경우 YouTube를 한 번 새로고침하세요.

## 사용법

Safari에서 YouTube 영상을 재생하세요.

- **탭:** 챕터 시작 지점으로 이동
- **롱터치:** 원하는 재생 위치로 이동 (초기 176.5ms, 터치 습관에 맞춰 자동 조정)
- **드래그:** YouTube 재생바의 탐색 UI를 직접 조작하고 종료 시 기존 재생 상태 복원. YouTube 재생바를 드래그해도 Touch Bar가 가변 갱신 빈도로 따라갑니다.
- **재생 버튼:** 재생 / 일시 정지

터치 학습 데이터는 최근 7일간 최대 128개의 유효 터치만 보관합니다. 메뉴 막대의 **터치 학습 초기화**를 선택하면 기본값 176.5 ms로 돌아갑니다.

### 표시 모드

메뉴 막대의 ChapterBar 아이콘 → **표시 모드**에서 선택합니다. 설정은 재시작 후에도 유지됩니다.

- **타임라인 (기본값):** 기존 챕터·히트맵·상단 제목과 시간 표시.
- **와이드:** 왼쪽 큰 챕터명, 가운데 기존 재생바, 오른쪽 큰 시간 표시. 제목 너비가 바뀌면 재생바가 부드럽게 조절되며 긴 제목의 오른쪽은 페이드아웃합니다.
- **챕터 캐러셀:** 챕터 카드 탭으로 이동하고 좌우 드래그로 탐색합니다. 재생 진행에 따라 카드가 흰색으로 채워지고 현재 챕터가 가능한 한 중앙으로 이동합니다. 모든 카드가 화면에 들어가면 전체를 중앙 정렬하고 스크롤하지 않습니다. 카드를 롱터치하면 전체 캐러셀 영역으로 확장되어 해당 챕터 내부를 정밀 탐색할 수 있으며, 손을 떼면 재생 위치를 확정하고 원래 캐러셀로 복귀합니다.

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

### 자동 업데이트 (v0.3.26 이상)
메뉴 막대의 **자동 업데이트**를 한 번 활성화하면 앱 시작 약 20초 후 및 이후 30분 간격으로 공식 릴리스를 확인합니다. 새 버전이 확인되면 즉시 백그라운드에서 다운로드하고 검증합니다. v0.3.29부터 Safari 활성 여부나 백그라운드 YouTube 탭은 설치 조건이 아닙니다. ChapterBar의 Touch Bar 표시·표시 대기·제어 작업 및 메뉴·설정 사용이 없는 상태가 15초 이상 지속되면 설치합니다. 읽기 전용 탐색은 유휴 시간을 초기화하지 않으며, 교체 승인 직전 진행 중인 탐색 결과까지 반영합니다. 사용 중 상태로 돌아가면 기존 앱을 종료하지 않고 승인되지 않은 준비 단계를 정리해 검증된 다운로드를 가능한 한 보존합니다. 자동 재시작은 `open -g`로 포커스 활성화를 요청하지 않습니다. 준비된 업데이트는 6시간 후 재확인하며 실패한 동일 버전의 자동 설치는 24시간 동안 재시도하지 않습니다. 수동 업데이트는 계속 사용할 수 있습니다. 자동 업데이트는 기본 비활성화이며 ad-hoc 배포의 신뢰 범위를 안내한 뒤 활성화합니다. 독립적인 릴리스 서명과 공증은 현재 제공하지 않습니다.

v0.3.27부터 최신 버전 확인은 캐시된 웹 리다이렉트 대신 GitHub 릴리스 API를 캐시 우회하여 조회하고, 정식 버전과 두 설치 파일의 업로드 완료 상태를 검증합니다. 서버 조회 실패, 불완전한 릴리스 또는 설치 버전보다 오래된 응답은 최신 버전으로 표시하지 않습니다.

### 업데이트 복구 및 배포 신뢰

v0.3.3 이후의 내장 업데이트는 동일 볼륨에서 앱 디렉터리를 원자적으로 교환하고 시작 확인 전까지 이전 앱을 보관합니다. 실패 후 이전 버전은 `.chapterbar-update.*` 아래에 보존될 수 있습니다. 설치/업데이트가 중단되어 `.chapterbar-mutation.lock`이 남았다면 진행 중인 작업이 없는지 먼저 확인하고 수동 복구하세요. v0.3.2 이하에서 처음 업데이트할 때에는 기존 업데이트 코드가 실행됩니다. 현재 배포는 ad-hoc 서명과 GitHub HTTPS 및 체크섬을 신뢰하며 Developer ID 발행자 인증이나 공증은 제공하지 않습니다.

통신 프로토콜은 문서·표시 세대와 버전을 확인하며, 챕터 메타데이터는 정확한 토큰이 확인된 경우에만 생략합니다. 업데이트 중단 시 이전 앱이 보존되지만 강제 종료 후 잠금 및 스테이징 폴더 정리는 수동일 수 있습니다.

### v0.3.4 안정화

렌더링은 정적 배경과 동적 표시를 별도로 갱신합니다. 업데이트는 OS 파일 잠금과 교체 저널을 사용하며 정상 시작이나 다음 설치 시 검증 가능한 중단 트랜잭션을 복구합니다. 기존 v0.3.3의 소유자 없는 디렉터리 잠금은 안전상 자동 제거하지 않습니다. 구버전에서 첫 업데이트는 해당 구버전의 업데이트 도구를 사용합니다.

오프라인 세션 내구 시험: `bash tools/soak-session.sh 3600` (실제 Safari/Touch Bar 시험은 별도). 앱의 입력, 렌더링, 플랫폼, 통신 및 업데이트 구현은 개별 모듈로 분리했습니다.

재생 시간은 전체 영상 길이에 맞춰 `M:SS`, `MM:SS`, `H:MM:SS`, `HH:MM:SS` 등으로 표시합니다. 재생 중에는 자릿수와 시간 영역 폭을 고정하며 기존 제목 충돌 및 페이드 정책을 유지합니다.

### 화면 전환 응답성 (v0.3.30)
Space 및 Safari 활성화 이벤트가 기존 저빈도 스케줄러를 즉시 깨우며 600ms 동안 최대 40Hz의 탐색 스케줄링을 사용합니다. 안정화 대기 50ms, 문서/모드 재표시 대기 40ms, 첫 패널 재시도 150ms입니다. 화면 전환 후 전체화면 탐색 제한을 초기화하되 실제 전체화면 탐색은 100~200ms로 제한하고, 평상시 폴링과 명령 검증은 유지합니다. `transition` 로그에서 이벤트, Safari 조회/디코딩, 표시 요청, 패널 부착 시간을 구분할 수 있습니다. 실제 지연은 Safari와 macOS의 응답에 따라 달라집니다.

### 안정성 개선 (v0.3.31)
자동 업데이트 승인 직전 읽기 전용 Safari 재검증과 화면/명령 세대 확인을 수행합니다. 화면에 표시된 watch 페이지는 광고·로딩 중에도 보수적으로 대기하며 숨겨진 탭은 설치를 막지 않습니다. 일시적인 릴리스 조회 실패 시 검증된 다운로드를 보존하고 재확인 후 설치합니다. 독립 설치에도 버전 역행 방지와 기존 정식 서명 연속성 검증을 적용합니다. 만료된 입력 의도를 정리하고, 큐에서 대기 중인 오래된 읽기를 생략합니다. 일반 Apple Events 읽기 제한은 1초입니다.

히트맵 PNG는 제한된 백그라운드 큐에서 디코딩하고, 현재 문서·영상·래스터 토큰이 일치할 때만 메인 스레드에서 반영합니다. 빠른 상태 조회의 챕터 검색을 이진 검색으로 변경했습니다. 독립 배포 서명, 무응답 프로세스의 강제 종료와 복구, 실기기 장시간 프로파일링은 아직 별도 검증 대상입니다.

### 캐러셀 경계 페이드 (v0.3.32)
좌우 끝의 페이드는 각 경계에서 숨겨진 콘텐츠가 있는지에 따라 독립적으로 켜지고 꺼집니다. 이동 거리와 투명도는 무관하며, 경계 진입·이탈 시 전역 `CB_FADE_IN_SECONDS` / `CB_FADE_OUT_SECONDS` (각 200ms)를 사용합니다. 중간에 방향을 바꿔도 현재 알파에서 이어지고, 전체 카드가 들어오면 양쪽 페이드가 없습니다.

### 통신 및 렌더링 최적화 (v0.3.33)
`--experimental-raw-fullscreen`은 실제 설치된 Safari의 SDEF에서 탭 코드를 읽어 전체화면 읽기 경로에 Raw Apple Events를 시험합니다. 오류 시 해당 실행 세션에서 비활성화하며 명령에는 적용하지 않습니다. `--experimental-cached-applescript`는 고정 AppleScript 핸들러를 컴파일해 재사용하는 실험 옵션입니다. 실제 Safari 검증 전에는 기존 통신 경로가 기본입니다. 와이드/캐러셀 공통 글꼴·색상 속성 캐시 및 동일한 절대 시각의 대기 타이머 재사용을 적용했습니다. `bash tools/soak-session.sh`는 기본 86400초 오프라인 회귀 스트레스를 실행합니다(실제 Touch Bar 검증과 별개).

실기기에서는 앱을 실행한 상태에서 `bash tools/profile-live.sh 120`을 실행하고 화면 전환을 반복하면 프로세스 CPU/RSS 및 전환 로그가 기록됩니다. `tests/apple-events.test.m`은 Safari를 실행하지 않고 컴파일된 핸들러 인자 전달과 Apple Event 객체 지정자 생성을 검증합니다.

### 스크럽 응답성 (v0.3.34)
Safari의 실제 미리보기와 포인터가 일치할 때 소수점 좌표를 보존하고, 정밀 스크럽처럼 서로 다른 매핑이면 YouTube의 시간값을 유지합니다. 외부 스크럽의 표시만 최근 수신 간격에 따라 1~4 렌더 프레임 동안 선형 보간하며 외삽하지 않습니다. 네이티브 터치 좌표 및 최종 seek에는 보간을 적용하지 않습니다. 두 입력 경로 모두 진행 중 챕터·히트맵 전체 조회를 연기하고, 종료 후 기존 검증 경로로 돌아갑니다. `--verbose`의 `scrub sample` 로그로 수신 간격 및 보간 시간을 확인할 수 있습니다.

고빈도 브라우저 포인터 이벤트는 최신 X 좌표만 저장해 폴링 시점에 한 번만 위치를 계산합니다. 반복적인 입력 취소 및 Busy 상태의 미리보기 네이티브 검사도 생략합니다. `profile-live.sh`에 스크럽 샘플/명령 계측 로그를 포함했습니다.
