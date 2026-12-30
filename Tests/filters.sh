#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for profile in Draft Standard High Anti-Banding Black; do
 quality="$profile"
 model=RGB
 image=TextGraphics
 extra=()
 case "$profile" in
 Anti-Banding) quality=High;extra=(-o StpDitherAlgorithm=EvenTone -o StpColorPrecision=Best);;
 Black) quality=High;model=Gray;image=Text;;
 esac
 /usr/sbin/cupsfilter -p /etc/cups/ppd/HP_DESKJET_980C.ppd -m printer/HP_DESKJET_980C -e -o PageSize=A4 -o "StpQuality=$quality" -o Resolution=301x300dpi -o "StpImageType=$image" -o StpiShrinkOutput=Crop -o "ColorModel=$model" ${extra[@]+"${extra[@]}"} Tests/Chart.pdf >"Tests/$profile.pcl" 2>"Tests/$profile.log"
 echo "$profile"
 grep -m1 'DEBUG: HWResolution' "Tests/$profile.log"
 grep -m1 'Set special string PrintingMode' "Tests/$profile.log"
 wc -c "Tests/$profile.pcl"
done
