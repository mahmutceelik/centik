cask "centik" do
  version "1.0.0"
  sha256 "c0958ffd4128e0df8115f7733bd36db57a37e3fc202b4b868c1056f1f7e747e0"

  url "https://github.com/mahmutceelik/centik/releases/download/v#{version}/Centik-#{version}.dmg"
  name "Çentik"
  desc "Turns the notch into a panel for music, calendar, weather and more"
  homepage "https://mahmutceelik.github.io/centik/"

  auto_updates true
  depends_on macos: :sonoma

  app "Çentik.app"

  uninstall quit: "app.centik.mac"

  zap trash: [
    "~/Library/Caches/Centik",
    "~/Library/Caches/app.centik.mac",
    "~/Library/HTTPStorages/app.centik.mac",
    "~/Library/Logs/Centik-update.log",
    "~/Library/Preferences/app.centik.mac.plist",
  ]
end
