cask "true-sight" do
  version "0.1.0"
  # Updated by scripts/release.sh from the built DMG.
  sha256 "0df45933c5976ebe92897bd1f3bef54163b81ab7dcbaa8a02c8289c1d34aefc9"

  url "https://github.com/aditya-sathish-rao/true-sight/releases/download/v#{version}/TrueSight-#{version}.dmg"
  name "True Sight"
  desc "Menu bar app and desktop widget for monitoring coding agents"
  homepage "https://github.com/aditya-sathish-rao/true-sight"

  depends_on macos: ">= :sonoma"

  app "True Sight.app"

  caveats <<~EOS
    True Sight is currently ad-hoc signed and not notarized. If you install from the DMG
    directly, macOS may require approval in System Settings > Privacy & Security.
  EOS

  zap trash: [
    "~/Library/Application Support/True Sight",
    "~/Library/Group Containers/group.com.adityarao.truesight",
    "~/Library/Preferences/com.adityarao.truesight.plist",
  ]
end
