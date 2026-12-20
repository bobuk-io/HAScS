cask "hascs" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/bobuk-io/HAScS/releases/download/v#{version}/HAScS-#{version}-universal.zip"
  name "HAScS"
  desc "Menu bar remote for Home Assistant scenes"
  homepage "https://bobuk.io/apps/hascs/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "HAScS.app"

  zap trash: [
    "~/.config/HAScS",
    "~/Library/Preferences/com.bobuk.HAScS.plist",
    "~/Library/Preferences/io.bobuk.HAScS.plist",
  ]
end
