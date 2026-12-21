cask "true-sight" do
  version "0.1.0"
  # Replace :no_check with the real SHA-256 from scripts/release.sh on a tagged release.
  sha256 :no_check

  url "https://github.com/aditya-sathish-rao/true-sight/releases/download/v#{version}/TrueSight-#{version}.dmg"
  name "True Sight"
  desc "Menu bar app and desktop widget for monitoring coding agents"
  homepage "https://github.com/aditya-sathish-rao/true-sight"

  depends_on macos: ">= :sonoma"

  app "True Sight.app"

  zap trash: [
    "~/Library/Application Support/True Sight",
    "~/Library/Group Containers/group.com.adityarao.truesight",
    "~/Library/Preferences/com.adityarao.truesight.plist",
  ]
end
