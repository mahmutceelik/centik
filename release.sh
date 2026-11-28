#!/bin/zsh
# v1.0 dağıtımı: Developer ID ile imzala → Apple'a notarize ettir → staple → imzalı .dmg
#
# Bir kez hazırlık (Apple Developer Program üyeliği gerekir, yıllık 99 $):
#   1. Xcode > Settings > Accounts ya da developer.apple.com'dan "Developer ID Application" sertifikası oluştur.
#   2. Notarization için uygulamaya özel parola: appleid.apple.com > Giriş ve Güvenlik > Uygulamaya Özel Parolalar
#   3. Parolayı anahtar zincirine kaydet:
#        xcrun notarytool store-credentials centik-notary --apple-id <apple-id> --team-id <TEAMID>
#
# Kullanım:
#   DEVELOPER_ID="Developer ID Application: Ad Soyad (TEAMID)" ./release.sh
set -e
cd "$(dirname "$0")"
: "${DEVELOPER_ID:?DEVELOPER_ID ayarlı değil (ör. \"Developer ID Application: Ad Soyad (TEAMID)\")}"
PROFILE="${NOTARY_PROFILE:-centik-notary}"

./build.sh
APP="build/Çentik.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)

echo "→ İmzalanıyor (hardened runtime)"
codesign --force --timestamp --options runtime --sign "$DEVELOPER_ID" "$APP/Contents/Resources/MediaBridge.dylib"
codesign --force --timestamp --options runtime --entitlements Support/Centik.entitlements --sign "$DEVELOPER_ID" "$APP"
codesign --verify --deep --strict "$APP"

echo "→ Notarize için gönderiliyor (birkaç dakika sürebilir)"
ZIP="build/Centik-notarize.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"

echo "→ .dmg oluşturuluyor"
SKIP_BUILD=1 ./make-dmg.sh
DMG="build/Centik-$VERSION.dmg"
codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
cp "$DMG" build/Centik.dmg
spctl -a -vv -t install "$DMG"
echo "Hazır, uyarısız kurulum: $DMG"
