#!/bin/zsh
# Çentik'i derler ve Çentik.app paketini oluşturur.
set -e
cd "$(dirname "$0")"
ARCHS=(--arch arm64 --arch x86_64)   # Intel + Apple Silicon
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/Centik"
APP="build/Çentik.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Centik"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Support/en.lproj Support/tr.lproj "$APP/Contents/Resources/"   # izin pencerelerinin metinleri
# Medya köprüsü (Chrome/Safari/her uygulama için "Şimdi Çalıyor")
clang -dynamiclib -fobjc-arc -O2 -arch arm64 -arch x86_64 -framework Foundation \
  -o "$APP/Contents/Resources/MediaBridge.dylib" Sources/MediaBridge/MediaBridge.m
cp Sources/MediaBridge/run.pl "$APP/Contents/Resources/run.pl"
# iCloud ile eşitlenen klasörlerde Finder bilgisi eklenir; imza bunlara izin vermez
xattr -cr "$APP"
codesign --force --sign - "$APP/Contents/Resources/MediaBridge.dylib"
codesign --force --sign - "$APP"
echo "Hazır: $PWD/$APP"
