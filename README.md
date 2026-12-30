<p align="center"><img src="assets/chapterbar-heatmap.svg" width="96" height="96" alt=""></p>

<h1 align="center">ChapterBar</h1>

<p align="center">Safari에서 보는 YouTube 영상의 챕터와 다시보기 히트맵을 Touch Bar에서 바로 탐색하세요.</p>

<p align="center"><a href="README.md">한국어</a> · <a href="README.en.md">English</a></p>

[![타임라인 · 챕터별 재생 위치와 히트맵 — 데모 열기](assets/timeline.png)](https://dltkddnr04.github.io/ChapterBar/)

<p align="center"><strong><a href="https://dltkddnr04.github.io/ChapterBar/">데모 체험하기</a>　·　<a href="https://github.com/dltkddnr04/ChapterBar/releases/latest">최신 버전 다운로드</a>　·　<a href="#설치">설치하기</a></strong></p>

<p align="center"><a href="https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg"></a> <a href="https://github.com/dltkddnr04/ChapterBar/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/dltkddnr04/ChapterBar"></a></p>

웹 데모에서는 Touch Bar 없이도 세 가지 모드를 체험할 수 있습니다. 위 재생바나 아래 Touch Bar를 드래그하면 두 곳의 재생 위치가 함께 바뀝니다.

## 표시 모드

메뉴 막대에서 **ChapterBar → 표시 모드**를 선택하세요. 마지막으로 사용한 모드는 앱을 다시 열어도 유지됩니다.

타임라인과 스탠다드의 재생바에서 흰색은 재생한 구간입니다. 현재 위치에서 끊김 없이 미리 불러온 부분만 중간 회색으로 표시합니다. 앞뒤로 탐색한 뒤 버퍼가 다른 위치에 남아 있어도 그곳까지는 어두운 회색이 이어집니다.

영상에 따라 재생바의 세로 위치가 자동으로 달라집니다. 아래에 표시할 챕터명이 없으면 히트맵이 그 공간까지 넓어지고, 히트맵도 없으면 재생바가 가운데에 놓입니다. 챕터의 시작점을 알면 이름이 없어도 구간 사이의 틈은 유지됩니다.

새로 설치하면 스탠다드가 선택됩니다. 기존에 선택한 모드는 업데이트해도 유지됩니다.

**챕터**를 선택했을 때 일반 영상에 챕터 정보가 없거나 YouTube 쇼츠를 보고 있다면 스탠다드로 표시합니다. 챕터 정보가 들어오면 자동으로 챕터로 돌아갑니다. 타임라인은 직접 선택한 그대로 유지됩니다.

쇼츠에서도 재생, 일시 정지, 탐색을 지원합니다. 히트맵은 현재 플레이어에서 확인된 데이터가 있을 때만 표시됩니다.

### 스탠다드 · 기본값

[![스탠다드 · 현재 챕터 제목과 시간](assets/wide.png)](https://dltkddnr04.github.io/ChapterBar/)

현재 챕터 제목과 시간을 크게 표시합니다. 제목 길이에 맞춰 가운데 재생바가 늘어나거나 줄어듭니다. 긴 제목은 좌우로 밀어 읽을 수 있습니다.

### 챕터

[![챕터 · 카드별 진행률](assets/chapter_carousel.png)](https://dltkddnr04.github.io/ChapterBar/)

좌우로 밀어 챕터를 둘러보고 카드를 탭해 이동하세요. 카드를 길게 누르면 해당 챕터가 펼쳐집니다. 드래그한 뒤 손을 떼면 위치가 확정되고 카드 목록으로 돌아갑니다.

### 타임라인

맨 위 캡처처럼 영상 전체의 챕터와 다시보기 히트맵을 한눈에 볼 수 있습니다. 챕터를 탭하면 시작점으로 이동합니다. 원하는 장면을 찾으려면 길게 누른 뒤 드래그하세요.

<details>
<summary>Safari 재생 화면 보기</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

예시 영상: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc&t=1163) (19:23).

</details>

## 설치

**Touch Bar가 있는 Mac과 Safari**가 필요합니다. Safari 확장 프로그램이나 별도 서버는 필요하지 않습니다.

1. [최신 ZIP 다운로드](https://github.com/dltkddnr04/ChapterBar/releases/latest/download/ChapterBar-macOS-universal.zip)를 누르고 압축을 풉니다.
2. **ChapterBar**를 **응용 프로그램** 폴더로 옮기고 두 번 클릭합니다.
3. Apple 공증을 받지 않아 개발자를 확인할 수 없다는 경고가 뜰 수 있습니다. 공식 배포본을 신뢰하고 파일이 변조되지 않았다고 확신할 때만 경고를 닫고 **시스템 설정 → 개인정보 보호 및 보안**으로 이동합니다. 아래쪽 **보안**에서 ChapterBar 옆의 **그래도 열기**를 누른 뒤 **열기**를 선택합니다. 손상이나 악성코드 경고가 뜨면 실행을 중단하세요. [Apple 안내](https://support.apple.com/ko-kr/102445)
4. 화면 상단의 ChapterBar 아이콘을 눌러 **설정 → Safari 연결 설정…**을 선택하고 안내를 따릅니다.

<details>
<summary>터미널로 설치</summary>

공식 배포본을 신뢰한다면 터미널에서 아래 명령을 실행하세요. `--trust-release`는 ChapterBar의 격리 속성 제거를 허용합니다. [설치 스크립트 확인](install.sh)

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release
```

</details>

<details>
<summary>프리릴리스 설치</summary>

가장 높은 버전의 공개 프리릴리스만 선택합니다. 이 옵션은 이번 설치에만 적용되며 앱은 이후 정식 업데이트를 확인합니다. 이전 버전으로의 덮어쓰기는 차단됩니다.

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release --prerelease
```

</details>

### Safari 연결

1. 앱을 열고 설정 도우미를 따르세요. 다시 열려면 메뉴 막대에서 **ChapterBar → 설정 → Safari 연결 설정…**을 선택합니다.
2. Safari 설정 → 개발자 → 자동화에서 **Apple Events의 JavaScript 허용**을 켭니다. 구버전에서는 개발자용 메뉴에 있습니다.
3. macOS가 ChapterBar의 Safari 제어 권한을 요청하면 허용하고, Safari에서 YouTube 영상을 재생하세요.

## 재생과 설정

- **재생과 탐색** — 재생 버튼으로 재생하거나 일시 정지합니다. 드래그를 마치면 이전 재생 상태로 돌아갑니다. YouTube에서 직접 탐색해도 Touch Bar가 따라갑니다.
- **재생바 구성**에서 타임라인과 스탠다드의 챕터명과 히트맵을 각각 켜거나 끌 수 있습니다. 영상에 해당 정보가 없어도 설정은 저장됩니다. 재생바는 항상 표시됩니다.
- **시간 표시** — 스탠다드나 챕터에서 시간을 탭하면 세 모드 모두 현재 재생 시간과 남은 시간 사이를 전환합니다. 메뉴 막대에서 표시 방식을 고르거나 터치 전환을 잠글 수 있습니다.
- **터치 학습** — 길게 누르기 기준은 176.5ms에서 시작하며 최근 7일간 최대 128개의 터치를 바탕으로 조정됩니다. **설정 → 터치 학습 초기화**로 기본값을 복원합니다.
- **업데이트 → 자동 업데이트** — 기본값은 꺼짐입니다. 켜면 시작 약 20초 뒤부터 30분 간격으로 확인하고, 앱이 유휴 상태일 때 설치합니다.

한국어와 영어를 지원합니다. 기본적으로 macOS의 선호 언어 순서를 따르며, 두 언어 모두 목록에 없으면 영어로 표시합니다. 앱 언어만 바꾸려면 시스템 설정 → 일반 → 언어 및 지역 → 응용 프로그램에서 ChapterBar를 추가하고 언어를 선택한 뒤 앱을 다시 여세요.

## 호환성과 문제 해결

ChapterBar는 macOS 비공개 인터페이스를 사용하므로 운영체제 버전에 따라 동작이 달라질 수 있습니다. 영상에 따라 챕터나 히트맵이 제공되지 않을 수 있습니다. 0.2.x에서 업데이트했다면 YouTube 탭을 한 번 새로고침하세요.

<details>
<summary>Touch Bar가 표시되지 않을 때</summary>

메뉴 막대에서 **ChapterBar 활성화**를 체크하세요. 이미 체크되어 있으면 해제한 뒤 다시 체크하세요.

</details>

<details>
<summary>Safari 연결이 되지 않을 때</summary>

메뉴 막대의 ChapterBar 아이콘 → **설정 → Safari 연결 설정…**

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

시계 렌더링은 `bash tools/profile-clock.sh wide 12`로 Safari 없이 측정할 수 있습니다. [성능 비교와 재현 방법](docs/clock-performance.md)에서 v0.3.47 기준선, 순정 숫자 전환과 대체 모드의 실행 옵션을 확인하세요.

세션과 화면 갱신은 `bash tools/profile-runtime.sh play 7.2 wide 14 5`로 측정할 수 있습니다. [1차 실행 성능 보고서](docs/runtime-performance.md)에는 세션, Safari 통신, 긴 챕터 목록의 병목과 개선 과정을 정리했습니다.

v0.4.0은 YouTube 진행 막대와 Touch Bar 양쪽에서 탐색할 때 화면 갱신 주기에 맞춰 최신 위치를 반영합니다. [실제 YouTube 스크러빙 측정](docs/scrub-performance.md)에 테스트 조건과 한계를 기록했습니다.

v0.4.1에서는 상태 메뉴가 넓게 표시될 때 행 높이를 24pt로 맞춥니다. 키보드로 하위 메뉴를 열면 처음 선택할 수 있는 항목이 강조됩니다. [상태 메뉴와 시간 전환, 스크롤 검증](docs/interaction-motion.md)에 메뉴 동작과 숫자 이동 방향, 관성과 끝단 복귀 측정 결과를 정리했습니다.

v0.4.2에서는 Safari 일반 창에서 Touch Bar로 탐색할 때 YouTube 재생바와 미리보기가 더 부드럽게 움직입니다. 좁은 챕터에서도 소수 픽셀 단위로 위치를 전달하고 손을 떼면 마지막 위치를 바로 확정합니다. [실물 Touch Bar와 Safari 측정](docs/player-scrub-performance.md)에서 모드별 결과와 초기 로딩 중의 한계를 확인하세요.

v0.4.3은 재생 상태와 입력에 따라 다음 갱신 시점을 정합니다. 챕터에서는 자주 보이는 제목의 글자 배치를 재사용하고, 스탠다드에서는 폭이 고정되면 진행 막대를 매번 새로 그리는 작업을 줄였습니다. 순정 숫자 전환과 스크롤 물리는 유지했습니다. [렌더링 비용과 전력 분석](docs/performance-0.4.3.md)에서 v0.4.2와 비교한 결과와 실물 Touch Bar 및 저전력 모드의 측정값을 확인하세요.

</details>

<details>
<summary>업데이트 복구 및 버전별 기술 기록</summary>

#### 자동 업데이트 (v0.3.26 이상)
메뉴 막대에서 **업데이트 → 자동 업데이트**를 한 번 활성화하면 앱 시작 약 20초 후 및 이후 30분 간격으로 공식 릴리스를 확인합니다. 새 버전이 확인되면 즉시 백그라운드에서 다운로드하고 검증합니다. v0.3.29부터 Safari 활성 여부나 백그라운드 YouTube 탭은 설치 조건이 아닙니다. ChapterBar의 Touch Bar 표시·표시 대기·제어 작업 및 메뉴·설정 사용이 없는 상태가 15초 이상 지속되면 설치합니다. 읽기 전용 탐색은 유휴 시간을 초기화하지 않으며, 교체 승인 직전 진행 중인 탐색 결과까지 반영합니다. 사용 중 상태로 돌아가면 기존 앱을 종료하지 않고 승인되지 않은 준비 단계를 정리해 검증된 다운로드를 가능한 한 보존합니다. 자동 재시작은 `open -g`로 포커스 활성화를 요청하지 않습니다. 준비된 업데이트는 6시간 후 재확인하며 실패한 동일 버전의 자동 설치는 24시간 동안 재시도하지 않습니다. 수동 업데이트는 계속 사용할 수 있습니다. 자동 업데이트는 기본 비활성화이며 ad-hoc 배포의 신뢰 범위를 안내한 뒤 활성화합니다. 독립적인 릴리스 서명과 공증은 현재 제공하지 않습니다.

v0.3.27부터 최신 버전 확인은 캐시된 웹 리다이렉트 대신 GitHub 릴리스 API를 캐시 우회하여 조회하고, 정식 버전과 두 설치 파일의 업로드 완료 상태를 검증합니다. 서버 조회 실패, 불완전한 릴리스 또는 설치 버전보다 오래된 응답은 최신 버전으로 표시하지 않습니다.

#### 업데이트 복구 및 배포 신뢰

v0.3.3 이후의 내장 업데이트는 동일 볼륨에서 앱 디렉터리를 원자적으로 교환하고 시작 확인 전까지 이전 앱을 보관합니다. 실패 후 이전 버전은 `.chapterbar-update.*` 아래에 보존될 수 있습니다. 설치/업데이트가 중단되어 `.chapterbar-mutation.lock`이 남았다면 진행 중인 작업이 없는지 먼저 확인하고 수동 복구하세요. v0.3.2 이하에서 처음 업데이트할 때에는 기존 업데이트 코드가 실행됩니다. 현재 배포는 ad-hoc 서명과 GitHub HTTPS 및 체크섬을 신뢰하며 Developer ID 발행자 인증이나 공증은 제공하지 않습니다.

통신 프로토콜은 문서·표시 세대와 버전을 확인하며, 챕터 메타데이터는 정확한 토큰이 확인된 경우에만 생략합니다. 업데이트 중단 시 이전 앱이 보존되지만 강제 종료 후 잠금 및 스테이징 폴더 정리는 수동일 수 있습니다.

#### v0.3.4 안정화

렌더링은 정적 배경과 동적 표시를 별도로 갱신합니다. 업데이트는 OS 파일 잠금과 교체 저널을 사용하며 정상 시작이나 다음 설치 시 검증 가능한 중단 트랜잭션을 복구합니다. 기존 v0.3.3의 소유자 없는 디렉터리 잠금은 안전상 자동 제거하지 않습니다. 구버전에서 첫 업데이트는 해당 구버전의 업데이트 도구를 사용합니다.

오프라인 세션 내구 시험: `bash tools/soak-session.sh 3600` (실제 Safari/Touch Bar 시험은 별도). 앱의 입력, 렌더링, 플랫폼, 통신 및 업데이트 구현은 개별 모듈로 분리했습니다.

재생 시간은 전체 영상 길이에 맞춰 `M:SS`, `MM:SS`, `H:MM:SS`, `HH:MM:SS` 등으로 표시합니다. 재생 중 숫자가 바뀌어도 구분선과 전체 시간은 제자리에 있습니다.

스탠다드에서는 챕터 제목 길이에 따라 재생바 왼쪽 끝이 움직입니다. 현재 재생 시간과 남은 시간을 전환하면 오른쪽 끝이 `−` 부호가 차지하는 만큼 움직입니다. 챕터도 같은 간격을 유지하도록 카드 표시 영역을 조절합니다. 스크롤이나 스크러빙 중에는 위치가 흔들리지 않도록 조작과 관성 이동이 끝난 뒤에 시간 형식 변경을 반영합니다.

#### 화면 전환 응답성 (v0.3.30)
Space 및 Safari 활성화 이벤트가 기존 저빈도 스케줄러를 즉시 깨우며 600ms 동안 최대 40Hz의 탐색 스케줄링을 사용합니다. 안정화 대기 50ms, 문서/모드 재표시 대기 40ms, 첫 패널 재시도 150ms입니다. 화면 전환 후 전체화면 탐색 제한을 초기화하되 실제 전체화면 탐색은 100~200ms로 제한하고, 평상시 폴링과 명령 검증은 유지합니다. `transition` 로그에서 이벤트, Safari 조회/디코딩, 표시 요청, 패널 부착 시간을 구분할 수 있습니다. 실제 지연은 Safari와 macOS의 응답에 따라 달라집니다.

#### 안정성 개선 (v0.3.31)
자동 업데이트 승인 직전 읽기 전용 Safari 재검증과 화면/명령 세대 확인을 수행합니다. 화면에 표시된 watch 페이지는 광고·로딩 중에도 보수적으로 대기하며 숨겨진 탭은 설치를 막지 않습니다. 일시적인 릴리스 조회 실패 시 검증된 다운로드를 보존하고 재확인 후 설치합니다. 독립 설치에도 버전 역행 방지와 기존 정식 서명 연속성 검증을 적용합니다. 만료된 입력 의도를 정리하고, 큐에서 대기 중인 오래된 읽기를 생략합니다. 일반 Apple Events 읽기 제한은 1초입니다.

히트맵 PNG는 제한된 백그라운드 큐에서 디코딩하고, 현재 문서·영상·래스터 토큰이 일치할 때만 메인 스레드에서 반영합니다. 빠른 상태 조회의 챕터 검색을 이진 검색으로 변경했습니다. 독립 배포 서명, 무응답 프로세스의 강제 종료와 복구, 실기기 장시간 프로파일링은 아직 별도 검증 대상입니다.

#### 챕터 경계 페이드 (v0.3.32)
좌우 끝의 페이드는 각 경계에서 숨겨진 콘텐츠가 있는지에 따라 독립적으로 켜지고 꺼집니다. 이동 거리와 투명도는 무관하며, 경계 진입·이탈 시 전역 `CB_FADE_IN_SECONDS` / `CB_FADE_OUT_SECONDS` (각 200ms)를 사용합니다. 중간에 방향을 바꿔도 현재 알파에서 이어지고, 전체 카드가 들어오면 양쪽 페이드가 없습니다.

#### 통신 및 렌더링 최적화 (v0.3.33)
`--experimental-raw-fullscreen`은 실제 설치된 Safari의 SDEF에서 탭 코드를 읽어 전체화면 읽기 경로에 Raw Apple Events를 시험합니다. 오류 시 해당 실행 세션에서 비활성화하며 명령에는 적용하지 않습니다. `--experimental-cached-applescript`는 고정 AppleScript 핸들러를 컴파일해 재사용하는 실험 옵션입니다. 실제 Safari 검증 전에는 기존 통신 경로가 기본입니다. 스탠다드/챕터 공통 글꼴·색상 속성 캐시 및 동일한 절대 시각의 대기 타이머 재사용을 적용했습니다. `bash tools/soak-session.sh`는 기본 86400초 오프라인 회귀 스트레스를 실행합니다(실제 Touch Bar 검증과 별개).

실기기에서는 앱을 실행한 상태에서 `bash tools/profile-live.sh 120`을 실행하고 화면 전환을 반복하면 프로세스 CPU/RSS 및 전환 로그가 기록됩니다. `tests/apple-events.test.m`은 Safari를 실행하지 않고 컴파일된 핸들러 인자 전달과 Apple Event 객체 지정자 생성을 검증합니다.

#### 스크럽 응답성 (v0.3.34)
Safari의 실제 미리보기와 포인터가 일치할 때 소수점 좌표를 보존하고, 정밀 스크럽처럼 서로 다른 매핑이면 YouTube의 시간값을 유지합니다. 외부 스크럽의 표시만 최근 수신 간격에 따라 1~4 렌더 프레임 동안 선형 보간하며 외삽하지 않습니다. 네이티브 터치 좌표 및 최종 seek에는 보간을 적용하지 않습니다. 두 입력 경로 모두 진행 중 챕터·히트맵 전체 조회를 연기하고, 종료 후 기존 검증 경로로 돌아갑니다. `--verbose`의 `scrub sample` 로그로 수신 간격 및 보간 시간을 확인할 수 있습니다.

고빈도 브라우저 포인터 이벤트는 최신 X 좌표만 저장해 폴링 시점에 한 번만 위치를 계산합니다. 반복적인 입력 취소 및 Busy 상태의 미리보기 네이티브 검사도 생략합니다. `profile-live.sh`에 스크럽 샘플/명령 계측 로그를 포함했습니다.

</details>

## 라이선스

저장소에 별도 라이선스 파일이 없습니다. 재배포나 다른 프로젝트에서의 사용은 저장소 소유자에게 문의해 주세요.
