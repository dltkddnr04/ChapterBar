# Touch Duration Lab

독립 macOS 앱. ChapterBar를 종료한 뒤 실행하고, 데모 창을 활성화한 상태에서 Touch Bar의 측정 영역을 짧게 또는 길게 터치하세요.

- 실제 Touch Bar direct touch 이벤트의 시작/종료 timestamp 차이를 ms 단위로 기록합니다.
- 탭/롱프레스 분류 또는 학습 없음. 동일한 원시 지속 시간 표본으로 저장합니다.
- 최대 수평 변위 5pt 이상, 취소된 입력은 제외합니다.
- 실시간 빈도 히스토그램: 초기 25ms 구간, 긴 입력에 따라 표시 범위 및 구간 폭 확장.
- CSV 저장: 표본 번호, 지속 시간(ms), 최대 수평 변위(pt). 앱 종료 전 저장하세요.
- Safari, 자동화, 손쉬운 사용 권한 불필요.
- macOS 설정에서 Touch Bar가 앱 제어를 표시하도록 설정해야 합니다.

빌드: `bash demo/touch-duration/build.sh`
실행: `open demo/touch-duration/build/TouchDurationLab.app`

CI 빌드 결과는 Actions의 Touch Duration Lab 작업에서 다운로드할 수 있습니다. 공개 AppKit Touch Bar API를 사용하며 실제 하드웨어 동작은 실기기에서 검증해야 합니다.
