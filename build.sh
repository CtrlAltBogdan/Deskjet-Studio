#!/bin/bash
set -eu
cd "$(dirname "$0")"
APP="Deskjet Studio.app/Contents"
R="$APP/Resources"
mkdir -p "$APP/MacOS" "$APP/Frameworks" "$R"
USB=Upstream/libusb-1.0.30
if [ ! -f "$USB/libusb/.libs/libusb-1.0.0.dylib" ] || grep -q "^#define HAVE_PIPE2 1" "$USB/config.h"; then
 tar xjf Upstream/usb.tar.bz2 -C Upstream
 (cd "$USB" && ac_cv_func_pipe2=no MACOSX_DEPLOYMENT_TARGET=14.0 ./configure --disable-static && MACOSX_DEPLOYMENT_TARGET=14.0 make -j4)
fi
lib="$APP/Frameworks/libusb-1.0.0.dylib"
cp "$USB/libusb/.libs/libusb-1.0.0.dylib" "$lib"
# Drop debug records: they hold build folder paths.
strip -S "$lib"
install_name_tool -id @executable_path/../Frameworks/libusb-1.0.0.dylib "$lib"
codesign -fs - "$lib"
cp "$USB/COPYING" "$R/LGPL.txt"
cp COPYING "$R/GPL.txt"
cp Clean.pdf NOTICE.txt capabilities.json letters.json help.txt Native/hp-deskjet_980c.ppd "$R/"
cp Native/hpcups/COPYING.hplip "$R/HPLIP-COPYING.txt"
# Offline HPLIP helpers. Signed first: the bundle signature covers them.
mkdir -p "$APP/Helpers"
bash Native/build.sh "$PWD/$APP/Helpers" >/dev/null 2>&1 &
helpers=$!
cp Info.plist "$APP/"
if [ -f labels ];then python3 resources.py;fi
if [ -f Studio.icns ];then cp Studio.icns "$R/";fi
sh bridge.sh -c -o Bridge.o
swiftc -O -target arm64-apple-macos14.0 -parse-as-library *.swift Bridge.o -import-objc-header Bridge.h -lcups "$lib" -o "$APP/MacOS/DeskjetStudio"
wait $helpers
for f in "$APP/Helpers/hpcups" "$APP/Helpers/djrender" "$APP/MacOS/DeskjetStudio" "$lib"; do
 [ "$(lipo -archs "$f")" = arm64 ] || { echo "not arm64: $f"; exit 1; }
 # Only system libraries and the bundled libusb are allowed.
 if otool -L "$f" | tail -n +2 | grep -vE "^\s+(/usr/lib/|/System/|@executable_path/)"; then echo "external library: $f"; exit 1; fi
done
codesign -fs - "Deskjet Studio.app"
codesign --verify --deep --strict "Deskjet Studio.app"
