#!/bin/bash
# Offline tests. Nothing here opens a printer.
set -eu
cd "$(dirname "$0")"
log=$(mktemp -d)
trap 'rm -rf "$log"' EXIT
bash Native/build.sh >/dev/null 2>&1 &
native=$!
swiftc -O -parse-as-library Device.swift Protocol.swift Hplip.swift Tests/Decode.swift -o Tests/protocol &
protocol=$!
swiftc -O -parse-as-library Device.swift Raster.swift Paper.swift Formats.swift Photo.swift StudioAlias.swift Layout.swift Chart.swift Address.swift Art.swift Help.swift Letters.swift Envelope.swift Straighten.swift Protocol.swift Hplip.swift Tone.swift Snapshot.swift Tests/Main.swift Tests/Writing.swift Tests/Colours.swift -o Tests/run &
app=$!
wait $native; wait $protocol; wait $app
Tests/protocol geometry >"$log/geometry" 2>&1 & a=$!
Tests/protocol content >"$log/content" 2>&1 & b=$!
Tests/run >"$log/app" 2>&1 & c=$!
Tests/run letters >"$log/letters" 2>&1 & e=$!
Tests/run colour setting >"$log/colour" 2>&1 & f=$!
Tests/run colour photos >"$log/photos" 2>&1 & g=$!
{ python3 Tests/catalog.py && python3 Tests/commands.py --check && python3 letters.py --check; } >"$log/catalog" 2>&1 & d=$!
code=0
for item in "geometry $a" "content $b" "app $c" "letters $e" "colour $f" "photos $g" "catalog $d"; do
  set -- $item
  if wait $2; then echo "== $1: PASS"; else echo "== $1: FAIL"; code=1; fi
  cat "$log/$1"
done
exit $code
