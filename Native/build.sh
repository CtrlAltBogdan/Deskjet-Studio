#!/bin/bash
# Builds the offline PCL3GUI tools. Nothing here talks to a printer.
set -eu
cd "$(dirname "$0")"
out=${1:-build}
mkdir -p "$out"
flags="-arch arm64 -mmacosx-version-min=14 -O2 -w -DAPDK_LITTLE_ENDIAN -DLITTLE_ENDIAN_HW -DDISABLE_IMAGEPROCESSOR -Ihpcups"
clang++ -std=c++14 $flags hpcups/*.cpp -lcups -lcupsimage -o "$out/hpcups"
clang $flags -fobjc-arc render.m -framework Foundation -framework CoreGraphics -lcups -lcupsimage -o "$out/djrender"
codesign -fs - "$out/hpcups" "$out/djrender"
