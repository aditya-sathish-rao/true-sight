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
    True Sight is currently ad-hoc signed and not notarized. Homebrew quarantines casks,
    so macOS may block it on first launch. Either open System Settings > Privacy & Security
    and choose Open Anyway, or remove the quarantine flag:

      xattr -dr com.apple.quarantine "/Applications/True Sight.app"
  EOS

  zap trash: [
    "~/Library/Application Support/True Sight",
    "~/Library/Group Containers/group.com.adityarao.truesight",
    "~/Library/Preferences/com.adityarao.truesight.plist",
  ]
end
