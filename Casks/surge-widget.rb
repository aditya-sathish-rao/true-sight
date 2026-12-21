cask "surge-widget" do
  version "0.1.0"
  # Replace :no_check with the real SHA-256 from scripts/release.sh on a tagged release.
  sha256 :no_check

  url "https://github.com/aditya-sathish-rao/surge/releases/download/v#{version}/Surge-#{version}.dmg"
  name "Surge"
  desc "Menu bar app and desktop widget for monitoring coding agents"
  homepage "https://github.com/aditya-sathish-rao/surge"

  depends_on macos: ">= :sonoma"

  app "Surge.app", target: "Surge Widget.app"

  zap trash: [
    "~/Library/Application Support/Surge",
    "~/Library/Group Containers/group.com.adityarao.surge",
    "~/Library/Preferences/com.adityarao.surge.plist",
  ]
end
