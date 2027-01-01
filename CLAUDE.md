# Çentik: ajan kuralları

- **Her iş bir PR'la açılır.** main'e doğrudan commit ya da push yapma. Her iş için main'den yeni bir dal aç, tek konuya odaklan, PR aç.
- PR açıklamasına ne değiştiğini, neden değiştiğini ve nasıl denendiğini yaz. Arayüz değiştiyse görüntü ekle (`--snapshot`).
- Kontroller: **Mac uygulaması**, **Site**, **IronBee QA**, **CodeRabbit**. Kırmızıysa nedenini düzelt; kontrolü atlama, gevşetme ya da silme.
- CodeRabbit kendiliğinden başlamadıysa PR'a `@coderabbitai review` yaz. Yorumlarını düzelt ya da neden düzeltmediğini yaz, sonra konuyu çöz.
- Hepsi geçince PR'ı `birlestir.yml` kendisi birleştirir ve site Spacefast'e çıkar. Aşağıdaki istisna dışında PR'ı elle birleştirme. Birleşmesin istiyorsan `bekle` etiketi ekle ya da taslak aç.
- **İstisna:** `.github/` ya da `.coderabbit.yaml` değiştiren ya da depo sahibinin açmadığı PR otomatik birleşmez; ajan da birleştirmez, depo sahibine hazır olduğunu söyler.
- PR main'in gerisinde kaldıysa dalı güncelle (`gh pr update-branch`); kontroller yeniden çalışsın.
- **Sürüm yayınlamak ayrı bir iştir** ve sahibinin açık onayını ister: sürüm PR'ı birleştikten sonra main'de `./release.sh`, ardından `gh release create`.
- Sır, anahtar, `.p8` ya da parola asla commit'lenmez.
- Kod kuralları için `CONTRIBUTING.md`.
