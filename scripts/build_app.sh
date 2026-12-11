#!/bin/zsh
# 앱 빌드 → build/GameTranslator.app 묶음 만들기
# - Swift 패키지 도구(swift build)가 고장 난 명령줄 도구 환경에서도 되도록 swiftc로 직접 컴파일한다
# - .app으로 묶어야 '화면 기록' 권한이 이 앱 이름으로 따로 잡힌다
set -euo pipefail
cd "${0:A:h}/.."

APP=build/GameTranslator.app
mkdir -p build
swiftc -swift-version 5 -O -target arm64-apple-macosx26.0 Sources/GameTranslator/*.swift -o build/GameTranslator

mkdir -p "$APP/Contents/MacOS"
cp build/GameTranslator "$APP/Contents/MacOS/GameTranslator"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.game-translator</string>
    <key>CFBundleName</key><string>GameTranslator</string>
    <key>CFBundleDisplayName</key><string>게임 번역기</string>
    <key>CFBundleExecutable</key><string>GameTranslator</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# 개인용 임시 서명 (다시 빌드하면 서명이 바뀌어 화면 기록 권한을 다시 켜야 할 수 있음)
codesign --force --sign - "$APP"
echo "만들어짐: $APP  (실행: open $APP)"
