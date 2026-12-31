#!/bin/zsh
# Builds Blutzucker.app (Apple Silicon + Intel, macOS 13+) and zips it as Blutzucker.zip.
set -e
cd "${0:A:h}"
rm -rf build Blutzucker.app Blutzucker.zip
mkdir -p build
for arch in arm64 x86_64; do
  swiftc -O -target ${arch}-apple-macos13.0 -o build/Blutzucker-$arch Blutzucker.swift
done
mkdir -p Blutzucker.app/Contents/MacOS
lipo -create -output Blutzucker.app/Contents/MacOS/Blutzucker build/Blutzucker-arm64 build/Blutzucker-x86_64
cat > Blutzucker.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Blutzucker</string>
  <key>CFBundleDisplayName</key><string>Blutzucker</string>
  <key>CFBundleIdentifier</key><string>de.marleen.blutzucker</string>
  <key>CFBundleExecutable</key><string>Blutzucker</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Blutzucker.app
ditto -c -k --keepParent Blutzucker.app Blutzucker.zip
rm -rf build
echo done
