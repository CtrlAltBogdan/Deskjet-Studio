#!/bin/bash
set -eu
cd "$(dirname "$0")"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
stage=$(mktemp -d)
trap 'rm -rf "$stage" "$stage-work"' EXIT
sourceDir="$stage-work"
mkdir -p "$sourceDir/Tests" "$sourceDir/Upstream" "$sourceDir/Native" "$sourceDir/Docs"
cp *.swift Bridge.[hm] *.sh Info.plist Studio.icns resources.py labels letters.py letters.txt letters.json help.txt capabilities.json COPYING Clean.pdf NOTICE.txt "$sourceDir/"
cp -R Native/hpcups Native/render.m Native/build.sh Native/hp-deskjet_980c.ppd "$sourceDir/Native/"
cp Docs/*.md "$sourceDir/Docs/"
cp Tests/*.swift Tests/*.py Tests/*.sh Tests/results Tests/results-010.txt Tests/results-011.txt Tests/results-012.txt Tests/results-013.txt Tests/inventory.tsv "$sourceDir/Tests/"
cp Upstream/usb.tar.bz2 "$sourceDir/Upstream/"
cp README.md "$sourceDir/"
(cd "$sourceDir" && /usr/bin/zip -qr "$stage/Source.zip" .)
(cd "$sourceDir" && bash build.sh)
mv "$sourceDir/Deskjet Studio.app" "$stage/"
mkdir -p Release-$version
cp README.md "$stage/Read me.txt"
cp NOTICE.txt "$stage/"
ln -s /Applications "$stage/Applications"
ditto "$stage/Deskjet Studio.app" "Release-$version/Deskjet Studio.app"
cp "$stage/Source.zip" Release-$version/
hdiutil create -quiet -ov -format UDZO -volname 'Deskjet Studio' -srcfolder "$stage" "Release-$version/Deskjet Studio.dmg"
hdiutil verify "Release-$version/Deskjet Studio.dmg"
codesign --verify --deep --strict "Release-$version/Deskjet Studio.app"
cd "Release-$version"
dmg="Deskjet-Studio-$version-arm64.dmg"
src="Deskjet-Studio-$version-source.zip"
mv "Deskjet Studio.dmg" "$dmg"
mv Source.zip "$src"
shasum -a 256 "$dmg" "$src" > SHA256SUMS.txt
cat SHA256SUMS.txt
