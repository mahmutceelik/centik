cask "centik" do
  version "1.0.1"
  sha256 "a38d1ac63fa47782a063c75c130db3db39ecef329fd65fd804442568f7b4e55c"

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
