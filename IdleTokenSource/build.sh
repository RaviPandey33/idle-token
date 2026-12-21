#!/bin/bash
set -eu
cd "$(dirname "$0")"
cache="${CACHE:-$(mktemp -d)}"
app="${APP_OUT:-../dist/Idle Token.app}"
mkdir -p "$app/Contents/MacOS"
swiftc -O -module-cache-path "$cache" -target arm64-apple-macosx14.0 Windows.swift Analytics.swift Core.swift Model.swift Panels.swift App.swift -o "$app/Contents/MacOS/Idle Token"
strip -x "$app/Contents/MacOS/Idle Token"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
swiftc -module-cache-path "$cache" Windows.swift Analytics.swift Core.swift Tests.swift -o "$cache/check"
"$cache/check"
