# 로컬 패키지 및 배포 전 확인

## 개발 빌드

작업 폴더에서 Xcode와 Python 3를 사용한다. 기존 앱의 로그인 항목, 백업 파일 또는 클립보드 데이터는 배포하지 않는다.

~~~sh
./script/sparkle.sh
swift test
python3 -B script/test_release.py
./script/build_and_run.sh --verify
python3 script/release.py dist/Backstage.app --previous 4
python3 script/release.py dist/Backstage.app --previous 4 --archive dist/Backstage-0.6.3-local.zip
~~~

기본 서명은 임시 서명이다. 마지막 명령은 앱을 ZIP으로 만든 후 임시 폴더에 풀어 구조와 서명을 다시 검증한다. ZIP 옆 JSON에 버전, 빌드, 최소 OS, 파일 크기와 SHA-256을 기록한다. 이미 존재하는 결과 파일은 덮어쓰지 않는다. --previous 값은 직전 배포 빌드 번호다. 개발 ZIP은 공증된 배포본으로 사용할 수 없다.

## 배포 설정

BACKSTAGE_FEED_URL과 BACKSTAGE_PUBLIC_KEY는 두 값 모두 제공할 때만 사용한다. 전자는 인증정보와 쿼리가 없는 HTTPS 앱캐스트 URL이며 후자는 Sparkle EdDSA 공개키의 Base64 값이다. BACKSTAGE_SIGN_IDENTITY에 배포 담당자가 선택한 Developer ID Application 서명 식별자를 지정하면 빌드 스크립트가 Sparkle 내장 도구와 프레임워크, 자체 XPC와 앱을 안쪽부터 서명하고 Hardened Runtime을 사용한다. 개인키는 인자나 저장소에 넣지 않는다. --build는 빌드 후 앱을 열지 않는다. 기존 dist 사본과 다른 경로의 앱은 종료하지 않는다.

공증과 티켓 부착을 별도로 마친 후 다음 명령으로 패키지를 검사한다.

~~~sh
python3 script/release.py dist/Backstage.app --mode release --previous 4
~~~

이 검사는 앱캐스트 게시, 업데이트 아카이브의 EdDSA 서명, 실제 다운로드 및 이전 버전에서 설치까지 수행하지 않는다. 배포 전 별도 시험 환경에서 피드와 업데이트 설치 경로를 검증해야 한다. 공식 참고 문서는 [Sparkle 설정](https://sparkle-project.org/documentation/)과 [업데이트 게시](https://sparkle-project.org/documentation/publishing/)다.

## GitHub 배포 절차

빌드 전 버전과 빌드 번호, 이전 빌드 번호를 확인한다. 아래 예시는 0.6.2(4)의 공증 전 시험판이다. 실행 중인 개발 앱과 겹치지 않도록 새 경로를 사용한다. 서명 키는 기존 Backstage 전용 키체인 항목을 사용한다. 공개키가 다르면 업데이트를 중지한다.

~~~sh
set -eu
export BACKSTAGE_STAGE=dist/github-4
export BACKSTAGE_FEED_URL=https://github.com/stormixus/Backstage/releases/latest/download/appcast.xml
identity=$(basename "$PWD" | tr '[:upper:]' '[:lower:]')
tools="$PWD/.build/artifacts/$identity/Sparkle/bin"
./script/sparkle.sh
swift test
python3 -B script/test_release.py
: "${BACKSTAGE_SIGN_IDENTITY:?Developer ID Application identity required}"
export BACKSTAGE_PUBLIC_KEY="$("$tools/generate_keys" --account local.backstage.portal -p)"
./script/build_and_run.sh --verify
python3 -B script/release.py "$BACKSTAGE_STAGE/Backstage.app" --mode signed --previous 3 --archive "$BACKSTAGE_STAGE/Backstage-0.6.2-arm64.zip"
cd "$BACKSTAGE_STAGE"
"$tools/generate_appcast" --account local.backstage.portal --download-url-prefix https://github.com/stormixus/Backstage/releases/download/v0.6.2/ --maximum-deltas 0 .
"$tools/sign_update" --account local.backstage.portal --verify appcast.xml
shasum -a 256 Backstage-0.6.2-arm64.zip > SHA256SUMS
~~~

- signed 모드는 서명 팀과 타임스탬프, Hardened Runtime, Sparkle 피드와 검증 옵션을 확인한다. 공증과 Gatekeeper 통과 여부는 보장하지 않는다.
- 정식 배포는 별도 빌드 번호를 쓴다. 서명 후 ditto로 제출용 ZIP을 만들어 Apple에 공증을 요청한다. 승인 로그를 확인하고 앱에 티켓을 부착한 다음 release 모드로 ZIP을 새로 만든다. 이 파일로 서명과 피드 생성을 진행한다. [Apple 공증 절차](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)와 [Sparkle 검증 설정](https://sparkle-project.org/documentation/customization/)을 참고한다.
- 새 태그의 GitHub 릴리스 초안에 최종 ZIP, SHA256SUMS, appcast.xml을 첨부한다. 피드의 번들 ID, 버전, 최소 OS, ZIP 주소와 크기, 서명을 대조한다. 게시 후 비로그인 상태에서 latest 피드와 ZIP을 다시 받아 서명과 해시를 검사하고 앱에서 업데이트를 조회한다.
- 문제가 생기면 이전 정상 릴리스를 latest로 복원하고 피드 주소를 다시 확인한다. 첫 릴리스에 문제가 있으면 배포를 중단한다. 이미 설치한 사용자를 위해 빌드 번호를 높여 수정본을 제공한다.

## Xcode 계정으로 공증하기

0.6.3(5)은 Xcode의 Apple Accounts에서 개발자 팀에 로그인하고 Developer ID 배포 방식으로 공증했다. 앱 전용 암호나 API 키를 저장하지 않았다. 이 절차에서는 위의 시험판 ZIP 생성을 생략하고, 서명한 빌드를 새 경로에 준비한다. Xcode가 공증 과정에서 코드를 다시 서명할 수 있으므로 반드시 공증 후 내보낸 앱을 배포한다.

~~~sh
set -eu
d="$PWD/dist/notary-xcode-5"
python3 -B script/prepare_xcode.py dist/candidate-5/Backstage.app "$d" --previous 4
xcodebuild -exportArchive -archivePath "$d/Backstage.xcarchive" -exportOptionsPlist "$d/ExportOptions.plist" -exportPath "$d/export" -allowProvisioningUpdates
~~~

업로드 성공 후 Apple 공증이 끝나면 아래 명령을 실행한다. 심사 중에는 제출을 반복하지 않고 Xcode Organizer에서 결과를 확인한다.

~~~sh
xcodebuild -exportNotarizedApp -archivePath "$d/Backstage.xcarchive" -exportPath "$d/notarized"
python3 -B script/release.py "$d/notarized/Backstage.app" --mode release --previous 4 --archive dist/github-5/Backstage-0.6.3-arm64.zip
~~~

최종 ZIP으로 위의 피드 서명 절차를 실행한다. 작업 폴더는 dist/github-5, 다운로드 경로의 태그는 v0.6.3으로 맞춘다. 새 릴리스에는 새로운 버전과 빌드 번호를 사용한다.
