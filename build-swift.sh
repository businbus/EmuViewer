#!/bin/zsh
# Builds the Swift app, packs it into "EmuViewer Swift.app" and installs it in /Applications.
# The Java app keeps the name EmuViewer.app until the Swift one replaces it (see PLAN.md).
set -e
cd "${0:A:h}"
NAME="EmuViewer Swift"
APP=".build/$NAME.app"

swift build -c release --product EmuViewer
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/release/EmuViewer "$APP/Contents/MacOS/EmuViewer"

# The pretend USB devices run inside the emulator, so they are built for Android with the NDK.
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
CLANG=("$SDK"/ndk/*/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android29-clang(NnOn[1]))
if (( ! ${#CLANG} )); then
    echo "No Android NDK in $SDK/ndk. Install one with the SDK Manager." >&2
    exit 1
fi
mkdir -p "$APP/Contents/Resources/usb"
for kind in arduino printer; do
    "$CLANG[1]" -Wall -Wextra -O2 -pthread -o "$APP/Contents/Resources/usb/fake_$kind" "tools/fake-$kind/fake_$kind.c"
done
cp tools/usb-setup.sh "$APP/Contents/Resources/usb/"

# The demo apps that are installed in the emulator when a pretend device is plugged in.
./tools/fake-arduino/test-app/run.sh --build-only
./tools/fake-printer/test-app/run.sh --build-only
cp tools/fake-arduino/build/test-app/serial-test.apk tools/fake-printer/build/test-app/print-test.apk \
    "$APP/Contents/Resources/usb/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>local.emuviewer.swift</string>
  <key>CFBundleExecutable</key><string>EmuViewer</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <!-- The emulator this app starts uses the Mac camera in the app's name. -->
  <key>NSCameraUsageDescription</key><string>ให้ emulator ใช้กล้องของ Mac เป็นกล้องของอุปกรณ์</string>
</dict></plist>
PLIST

codesign --force --sign - "$APP"
rm -rf "/Applications/$NAME.app"
mv "$APP" /Applications/
echo "Installed /Applications/$NAME.app"
