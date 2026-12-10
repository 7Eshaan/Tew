cask "tew" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHASUM_256_OF_RELEASE_DMG"

  url "https://github.com/7Eshaan/Tew/releases/download/v#{version}/Tew-#{version}.dmg"
  name "Tew"
  desc "Native macOS menu bar pet that reacts to your typing and AI coding agents"
  homepage "https://github.com/7Eshaan/Tew"

  livecheck do
    url "https://raw.githubusercontent.com/7Eshaan/Tew/main/appcast.xml"
    strategy :sparkle
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Tew.app"

  zap trash: [
    "~/Library/Application Support/Tew",
    "~/Library/Preferences/com.tew.app.plist",
  ]
end
