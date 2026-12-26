# Без полного Xcode стандартный SDK может не найти плагин SwiftUIMacros.
SDK="${SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}"
[ -d "$SDK" ] || SDK="$(xcrun --show-sdk-path)"
FLAGS=(-swift-version 5 -target "$(uname -m)-apple-macosx13.0" -sdk "$SDK")
