#!/bin/zsh
# Compiles the viewer, packs it into EmuViewer.app and installs it in /Applications.
set -e
cd "${0:A:h}"
JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
APP=EmuViewer.app/Contents

rm -rf EmuViewer.app
mkdir -p $APP/MacOS $APP/Resources/classes
"$JAVA_HOME/bin/javac" -Xlint:all,-classfile,-serial,-this-escape -cp "lib/*" -d $APP/Resources/classes src/emuviewer/*.java
cp -R lib $APP/Resources/

cat > $APP/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>EmuViewer</string>
  <key>CFBundleIdentifier</key><string>local.emuviewer</string>
  <key>CFBundleExecutable</key><string>EmuViewer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

cat > $APP/MacOS/EmuViewer <<'LAUNCHER'
#!/bin/zsh
# Android Studio only has to be installed (for its Java), not open.
RESOURCES="${0:A:h:h}/Resources"
exec "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java" \
  -Xdock:name=EmuViewer -Dsun.java2d.metal=true \
  --enable-native-access=ALL-UNNAMED --sun-misc-unsafe-memory-access=allow \
  -cp "$RESOURCES/classes:$RESOURCES/lib/*" emuviewer.Main >> "$HOME/Library/Logs/EmuViewer.log" 2>&1
LAUNCHER
chmod +x $APP/MacOS/EmuViewer

rm -rf /Applications/EmuViewer.app
mv EmuViewer.app /Applications/
echo "Installed /Applications/EmuViewer.app"
