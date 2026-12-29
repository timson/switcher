cask "switcher" do
  version "0.8.0"
  sha256 "0930d967c39ba9e26a521c17104a47c8866978f4a0902730787c1fd3ceec5c06"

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
