#!/bin/zsh
# Plugs a pretend POS-80 receipt printer into a running emulator and collects what apps print.
# Usage: start.sh [emulator-5554] [--printer QUEUE]. Ctrl+C unplugs it.
# Open the emulator first (a non-Play-Store image).
set -e
cd "${0:A:h}"
SERIAL="emulator-5554"
if [[ "$1" == emulator-* ]]; then SERIAL="$1"; shift; fi
SDK="$HOME/Library/Android/sdk"
ADB=("$SDK/platform-tools/adb" -s "$SERIAL")
CLANG=("$SDK"/ndk/*/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android29-clang(nOn[1]))
mkdir -p build
if [[ ! build/fake_printer -nt fake_printer.c ]]; then
    "$CLANG" -Wall -Wextra -O2 -pthread -o build/fake_printer fake_printer.c
fi

"${ADB[@]}" root >/dev/null
"${ADB[@]}" wait-for-device
[[ "$("${ADB[@]}" shell id -u | tr -d '\r')" == 0 ]] || { echo "This emulator cannot be rooted. Use a non-Play-Store image." >&2; exit 1; }
"${ADB[@]}" push build/fake_printer ../usb-setup.sh /data/local/tmp/ >/dev/null
"${ADB[@]}" shell sh /data/local/tmp/usb-setup.sh printer
for attempt in {1..90}; do
    [[ "$("${ADB[@]}" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] && break
    sleep 1
done
exec python3 -I relay.py "$SDK/platform-tools/adb" "$SERIAL" "$@"
