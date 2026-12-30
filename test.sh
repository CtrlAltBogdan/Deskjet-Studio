set -eu
swiftc -parse-as-library Device.swift Raster.swift Paper.swift Formats.swift Photo.swift StudioAlias.swift Layout.swift Chart.swift Tests/Main.swift -o Tests/run
Tests/run
