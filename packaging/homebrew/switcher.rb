cask "switcher" do
  version "0.8.0"
  sha256 :no_check

  url "https://github.com/timson/switcher/releases/download/v#{version}/Switcher-#{version}-macos-universal.dmg"
  name "Switcher"
  desc "Native macOS automatic keyboard layout switcher for EN, RU, HE and more"
  homepage "https://github.com/timson/switcher"

  depends_on macos: ">= :sonoma"

  app "Switcher.app"
  binary "#{appdir}/Switcher.app/Contents/MacOS/Switcher", target: "switcher"

  zap trash: [
    "~/Library/Preferences/com.switcher.app.plist",
    "~/.config/switcher",
  ]
end
