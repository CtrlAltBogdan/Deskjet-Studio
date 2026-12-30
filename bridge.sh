clang -arch arm64 -mmacosx-version-min=14 -fobjc-arc -Wno-deprecated-declarations -IUpstream/libusb-1.0.30/libusb Bridge.m "$@"
