#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app='build/拾光.app'
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Icon.icns "$app/Contents/Resources/"
swiftc -O -target "$(uname -m)-apple-macosx14.0" Viewer.swift Moments.swift Layout.swift Posts.swift -o "$app/Contents/MacOS/Shiguang"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
