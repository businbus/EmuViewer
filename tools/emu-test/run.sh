#!/bin/zsh
# Builds Emu Test, the demo for the pretend Arduino and receipt printer, installs it in a running emulator and opens it. No Gradle: it uses the SDK
# tools and the usb-serial-for-android library that an Android project has already downloaded to this Mac.
set -e
cd "${0:A:h}"
SERIAL="${1:-emulator-5554}"
[[ "$SERIAL" == emulator-* || "$SERIAL" == --build-only ]] || { echo "Emulators only, not $SERIAL" >&2; exit 1; }
SDK="$HOME/Library/Android/sdk"
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
TOOLS=("$SDK"/build-tools/*(nOn[1]))
PLATFORM=("$SDK"/platforms/*/android.jar(nOn[1]))
LIBRARY=("$HOME"/.gradle/caches/modules-2/files-2.1/com.github.mik3y/usb-serial-for-android/*/*/*.aar(N.nOn))
(( ${#LIBRARY} )) || { echo "usb-serial-for-android is not downloaded yet. Sync an Android project that uses it." >&2; exit 1; }
BUILD="$PWD/build"

rm -rf "$BUILD"
mkdir -p "$BUILD/classes" "$BUILD/dex"
unzip -q "$LIBRARY[1]" classes.jar -d "$BUILD"
"$JAVA_HOME/bin/javac" -source 11 -target 11 -nowarn -cp "${PLATFORM[1]}:$BUILD/classes.jar" -d "$BUILD/classes" src/**/*.java
"${TOOLS[1]}/d8" --min-api 29 --lib "$PLATFORM[1]" --output "$BUILD/dex" "$BUILD"/classes/**/*.class "$BUILD/classes.jar"
"${TOOLS[1]}/aapt2" link -o "$BUILD/unsigned.apk" --manifest AndroidManifest.xml -I "$PLATFORM[1]"
(cd "$BUILD/dex" && zip -q ../unsigned.apk classes.dex)
"${TOOLS[1]}/zipalign" -f 4 "$BUILD/unsigned.apk" "$BUILD/aligned.apk"
"${TOOLS[1]}/apksigner" sign --ks "$HOME/.android/debug.keystore" --ks-pass pass:android \
    --out "$BUILD/emu-test.apk" "$BUILD/aligned.apk"

[[ "$SERIAL" == --build-only ]] && exit 0

"$SDK/platform-tools/adb" -s "$SERIAL" install -r "$BUILD/emu-test.apk"
"$SDK/platform-tools/adb" -s "$SERIAL" shell am start -n local.emuviewer.emutest/.MainActivity
