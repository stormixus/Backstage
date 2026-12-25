# Backstage 개발 계획

Backstage는 독립적으로 실행되는 Back 제품군을 한곳에서 관리하는 한국어 macOS 포털이다. SwiftUI와 AppKit으로 구현하고 시스템 외관과 기본 탐색 구조를 따른다. macOS 26부터 시스템 Liquid Glass를 활용한다. 각 앱은 Backstage를 종료해도 계속 동작한다.

1. **포털** — 홈의 상태 요약, 모든 앱 검색과 필터, 앱별 상세 정보, 자동 탐색, 실행 상태 동기화, 개별 실행과 정상 종료. Clipback은 형제 프로젝트 dist 버전을 우선하고 구버전 중복 실행을 막는다. Notchback은 분석 단계로 구별한다.
2. **시스템 통합** — 통합 메뉴 막대, 로그인 자동 실행, 앱별 권한 안내와 관리.
3. **공통 기반** — BackKit Swift 패키지에서 BackCore, BackUI, BackIPC, BackUpdater를 단계적으로 추출한다. XPC, 통합 설정, 단축키 충돌 감지, 백업과 복원을 도입한다.
4. **배포** — Sparkle 업데이트, 버전과 변경 내역, 설치 및 제거를 지원한다.
5. **연동과 자동화** — Snapback 캡처를 Clipback으로 전달하고 클립보드 내용을 Folderback으로 저장한다. Notchback 임시 보관과 Tuckback 아이콘 관리를 연결한다.

장기적으로 전체 실행과 종료, 리소스 관리까지 확장한다. 1단계에서는 형제 프로젝트를 변경하지 않으며 실제 사용자 앱의 종료 테스트는 금지한다.
