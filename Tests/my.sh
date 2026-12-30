#!/bin/bash
set -eu
/usr/sbin/cupsfilter -p /etc/cups/ppd/HP_DESKJET_980C.ppd -m printer/HP_DESKJET_980C -e -o PageSize=A4 -o StpQuality=Standard -o StpiShrinkOutput=Crop -o StpCyanDensity=0 -o StpBlackDensity=0 -o ColorModel=RGB -o StpDitherAlgorithm=EvenTone -o StpColorPrecision=Best -o StpImageType=TextGraphics -o MediaType=Plain -o Resolution=301x300dpi Release/HP78-MY.pdf > Tests/MY.pcl 2>Tests/MY.log
python3 Tests/planes.py Tests/MY.pcl
