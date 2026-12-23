#!/bin/zsh
# Plugs a pretend Arduino Uno into a running emulator. Lines typed here are sent to the app, and what the
# app sends is printed. Ctrl+D or Ctrl+C unplugs it. Open the emulator first (a non-Play-Store image).
set -e
cd "${0:A:h}"
SERIAL="${1:-emulator-5554}"
[[ "$SERIAL" == emulator-* ]] || { echo "Emulators only, not $SERIAL" >&2; exit 1; }
SDK="$HOME/Library/Android/sdk"
ADB=("$SDK/platform-tools/adb" -s "$SERIAL")
CLANG=("$SDK"/ndk/*/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android29-clang(nOn[1]))
mkdir -p build
if [[ ! build/fake_arduino -nt fake_arduino.c ]]; then
    "$CLANG" -Wall -Wextra -O2 -pthread -o build/fake_arduino fake_arduino.c
fi

"${ADB[@]}" root >/dev/null
"${ADB[@]}" wait-for-device
[[ "$("${ADB[@]}" shell id -u | tr -d '\r')" == 0 ]] || { echo "This emulator cannot be rooted. Use a non-Play-Store image." >&2; exit 1; }
"${ADB[@]}" push build/fake_arduino ../usb-setup.sh /data/local/tmp/ >/dev/null
"${ADB[@]}" shell sh /data/local/tmp/usb-setup.sh arduino
for attempt in {1..90}; do
    [[ "$("${ADB[@]}" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] && break
    sleep 1
done
exec "${ADB[@]}" shell -T /data/local/tmp/fake_arduino
