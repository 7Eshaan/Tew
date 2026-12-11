cask "tew" do
  version "0.2.0"
  sha256 "08c00e4b3e1897a16d8e40013bd388be3eac12c85154d2e5b661e58b68860406"

  url "https://github.com/7Eshaan/Tew/releases/download/v#{version}/Tew-#{version}.zip"
  name "Tew"
  desc "Native macOS menu bar pet that reacts to your typing and AI coding agents"
  homepage "https://github.com/7Eshaan/Tew"

  livecheck do
    url "https://raw.githubusercontent.com/7Eshaan/Tew/main/appcast.xml"
    strategy :sparkle
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Tew.app"

  preflight_steps do
    on_macos do
      run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{staged_path}}/Tew.app"]
    end
  end

  zap trash: [
    "~/Library/Application Support/Tew",
    "~/Library/Preferences/com.tew.app.plist",
    "~/Library/LaunchAgents/com.tew.app.plist",
  ]
end
