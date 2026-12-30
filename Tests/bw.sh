#!/bin/bash
set -eu
opts=(-o PageSize=A4 -o MediaType=Plain -o StpQuality=High -o Resolution=301x300dpi -o ColorModel=Gray -o StpImageType=TextGraphics -o StpDitherAlgorithm=EvenTone -o StpColorPrecision=Best -o StpiShrinkOutput=Crop -o Duplex=None -o print-scaling=none -o number-up=1)
/usr/sbin/cupsfilter -p /etc/cups/ppd/HP_DESKJET_980C.ppd -m printer/HP_DESKJET_980C -e "${opts[@]}" Release/HP45-K.pdf > Tests/K.pcl 2>Tests/K.log
grep -E 'HWResolution|Set special string PrintingMode|exited with' Tests/K.log
python3 Tests/planes.py Tests/K.pcl
