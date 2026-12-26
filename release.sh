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
#   ./release.sh             # anahtar zincirindeki Developer ID sertifikasını kendisi bulur
#   PROVA=1 ./release.sh     # sertifikasız deneme: ad-hoc imza, Apple'a hiçbir şey gönderilmez
set -e
cd "$(dirname "$0")"
if [[ -n "$PROVA" ]]; then
  DEVELOPER_ID="-"; STAMP=()
else
  # Sertifikayı parmak iziyle seç: codesign, adında "Ç" gibi harf olan sertifikayı adıyla bulamıyor
  : "${DEVELOPER_ID:=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2; exit}')}"
  [[ -n "$DEVELOPER_ID" ]] || { echo "Developer ID Application sertifikası bulunamadı"; exit 1; }
  STAMP=(--timestamp)
fi
PROFILE="${NOTARY_PROFILE:-centik-notary}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)

# notarytool reddedilen gönderimde de 0 ile çıkabilir; sonucu "Accepted" mı diye ayrıca denetle
notarize() {
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1)" || { echo "$out"; exit 1; }
  echo "$out"
  if ! grep -q "status: Accepted" <<< "$out"; then
    id="$(awk '/ id: /{print $2; exit}' <<< "$out")"
    xcrun notarytool log "$id" --keychain-profile "$PROFILE" || true
    echo "Notarize reddedildi: $1"; exit 1
  fi
}

# Uzun derlemeden önce notarize girişini denetle
if [[ -z "$PROVA" ]] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "Notarize profili '$PROFILE' yok ya da geçersiz. Yukarıdaki 3. adımı uygula."; exit 1
fi

./build.sh

# Masaüstü iCloud ile eşitlenince pakete Finder bilgisi eklenip imza bozuluyor → geçici klasörde imzala
WORK="$(mktemp -d -t centik-release)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Çentik.app"
ditto --norsrc --noextattr "build/Çentik.app" "$APP"

echo "→ İmzalanıyor (hardened runtime)"
codesign --force $STAMP --options runtime --sign "$DEVELOPER_ID" "$APP/Contents/Resources/MediaBridge.dylib"
codesign --force $STAMP --options runtime --entitlements Support/Centik.entitlements --sign "$DEVELOPER_ID" "$APP"
codesign --verify --deep --strict "$APP"

if [[ -z "$PROVA" ]]; then
  echo "→ Notarize için gönderiliyor (birkaç dakika sürebilir)"
  ditto -c -k --keepParent "$APP" "$WORK/Centik.zip"
  notarize "$WORK/Centik.zip"
  xcrun stapler staple "$APP"
fi

echo "→ .dmg oluşturuluyor"
APP_PATH="$APP" NOTARIZED=1 SKIP_BUILD=1 ./make-dmg.sh
DMG="build/Centik-$VERSION.dmg"
if [[ -n "$PROVA" ]]; then
  mv "$DMG" "build/Centik-prova.dmg"; rm -f build/Centik.dmg
  echo "Prova tamam (dağıtma): build/Centik-prova.dmg"; exit 0
fi
codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
cp "$DMG" build/Centik.dmg
spctl -a -vv -t install "$DMG"
echo "Hazır, uyarısız kurulum: $DMG"
