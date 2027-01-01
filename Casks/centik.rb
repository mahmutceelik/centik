cask "centik" do
  version "1.0.2"
  sha256 "f58e134edce418e2f25e34a0127fc23405b81f65d4cef31c43f0324ace0e2c5f"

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
