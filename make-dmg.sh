#!/bin/zsh
# Dağıtım için Çentik-<sürüm>.dmg oluşturur (Uygulamalar kısayolu + kurulum notu).
set -e
cd "$(dirname "$0")"
[[ -n "$SKIP_BUILD" ]] || ./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
# Masaüstü iCloud ile eşitlenirse pakete Finder bilgisi eklenir ve imza doğrulaması bozulur;
# bu yüzden hazırlık geçici klasörde, genişletilmiş öznitelikler olmadan yapılır
STAGE="$(mktemp -d -t centik-dmg)"
DMG="${DMG_OUT:-build/Centik-$VERSION.dmg}"   # release.sh başka yere yazdırır
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/icerik"
ditto --norsrc --noextattr "${APP_PATH:-build/Çentik.app}" "$STAGE/icerik/Çentik.app"
codesign --verify --deep --strict "$STAGE/icerik/Çentik.app"
ln -s /Applications "$STAGE/icerik/Uygulamalar"
if [[ -n "$NOTARIZED" ]]; then
cat > "$STAGE/icerik/Kurulum - Önce Oku.txt" <<'TXT'
ÇENTİK — KURULUM

1) Çentik.app'i yandaki "Uygulamalar" klasörüne sürükle.

2) Uygulamalar'dan Çentik'i aç.
   macOS "internetten indirildi" diye sorarsa "Aç"a bas.

3) Fareyi ekranın üstündeki çentiğe götür. 🎉

Gereksinim: macOS 14 veya üstü. En iyi deneyim çentikli MacBook'larda;
çentiksiz ekranlarda menü çubuğunun ortasında sanal bir çentik çıkar.

Kaldırmak için: Menü çubuğundaki Çentik simgesi → Çentik'ten Çık, sonra
Uygulamalar'dan Çentik'i Çöp Sepeti'ne at.
TXT
else
cat > "$STAGE/icerik/Kurulum - Önce Oku.txt" <<'TXT'
ÇENTİK — KURULUM

1) Çentik.app'i yandaki "Uygulamalar" klasörüne sürükle.

2) Uygulamalar'dan Çentik'i aç.
   Çentik henüz Apple tarafından onaylanmış (notarize) bir geliştirici
   sertifikasıyla imzalanmadığı için macOS ilk açılışta uyarı verir:
     • Uyarıda "Bitti"ye bas.
     • Sistem Ayarları → Gizlilik ve Güvenlik'i aç.
     • Aşağıda "Çentik engellendi" satırının yanındaki
       "Yine de Aç" düğmesine bas ve onayla.
   Bunu yalnızca bir kez yapman yeterli.

3) Fareyi ekranın üstündeki çentiğe götür. 🎉

Gereksinim: macOS 14 veya üstü. En iyi deneyim çentikli MacBook'larda;
çentiksiz ekranlarda menü çubuğunun ortasında sanal bir çentik çıkar.

Kaldırmak için: Menü çubuğundaki Çentik simgesi → Çentik'ten Çık, sonra
Uygulamalar'dan Çentik'i Çöp Sepeti'ne at.
TXT
fi
# Önce geçici klasörde oluştur: hata olursa eldeki sağlam .dmg silinmez, yarım dosya kalmaz
hdiutil create -volname "Çentik $VERSION" -srcfolder "$STAGE/icerik" -fs HFS+ -format UDZO "$STAGE/yeni.dmg" >/dev/null
mv -f "$STAGE/yeni.dmg" "$DMG"
# Sürümden bağımsız sabit indirme bağlantısı için
[[ -n "$DMG_OUT" ]] || cp "$DMG" build/Centik.dmg
echo "Hazır: ${DMG:a} ($(du -h "$DMG" | cut -f1))"
