swiftc -target arm64-apple-macos14.0 -typecheck -parse-as-library *.swift -import-objc-header Bridge.h > issues 2>&1
grep -E 'error:|warning:' issues|head -25
