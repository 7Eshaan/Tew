cask "tew" do
  version "0.1.0"
  sha256 "3e7f474f968db0e86569e2a9e3f94d578c0d8b75dc798ea851f6ecc85caa01fb"

  url "https://github.com/7Eshaan/Tew/releases/download/v#{version}/Tew-#{version}.zip"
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

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Tew.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Application Support/Tew",
    "~/Library/Preferences/com.tew.app.plist",
    "~/Library/LaunchAgents/com.tew.app.plist",
  ]
end
