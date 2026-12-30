#!/bin/bash
set -eu
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf "$stage" "$stage-work"' EXIT
sourceDir="$stage-work"
mkdir -p "$sourceDir/Tests" "$sourceDir/Upstream"
cp *.swift Bridge.[hm] *.sh Info.plist Studio.icns resources.py labels COPYING Clean.pdf NOTICE.txt "$sourceDir/"
cp Tests/*.swift Tests/*.py Tests/*.sh Tests/results Tests/results-010.txt Tests/inventory.tsv "$sourceDir/Tests/"
cp Upstream/usb.tar.bz2 "$sourceDir/Upstream/"
cp README.md "$sourceDir/"
(cd "$sourceDir" && /usr/bin/zip -qr "$stage/Source.zip" .)
(cd "$sourceDir" && bash build.sh)
mv "$sourceDir/Deskjet Studio.app" "$stage/"
mkdir -p Release-0.10.0
trap 'rm -rf "$stage" "$stage-work"' EXIT
cp README.md "$stage/Read me.txt"
cp NOTICE.txt "$stage/"
ln -s /Applications "$stage/Applications"
ditto "$stage/Deskjet Studio.app" "Release-0.10.0/Deskjet Studio.app"
cp "$stage/Source.zip" Release-0.10.0/
hdiutil create -quiet -ov -format UDZO -volname 'Deskjet Studio' -srcfolder "$stage" 'Release-0.10.0/Deskjet Studio.dmg'
hdiutil verify 'Release-0.10.0/Deskjet Studio.dmg'
codesign --verify --deep --strict "Release-0.10.0/Deskjet Studio.app"
