cask "downloader-for-mac" do
  version "3.2.0"
  sha256 "b273fc25c9aa250b68e1efa899e05f9bcd55660783d297f1358fe54b0dfada5b"

  url "https://github.com/vineetchoudhary/Downloader-for-Mac/releases/download/#{version}/Downloader-for-Mac-#{version}.zip"
  name "Downloader for Mac"
  desc "Download manager powered by aria2"
  homepage "https://downloader-for-mac.dioss.org/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Downloader for Mac.app"

  uninstall quit: "io.github.vineetchoudhary.Downloader"

  zap trash: [
    "~/Library/Application Support/io.github.vineetchoudhary.Downloader",
    "~/Library/Caches/io.github.vineetchoudhary.Downloader",
    "~/Library/HTTPStorages/io.github.vineetchoudhary.Downloader",
    "~/Library/HTTPStorages/io.github.vineetchoudhary.Downloader.binarycookies",
    "~/Library/Preferences/io.github.vineetchoudhary.Downloader.plist",
    "~/Library/WebKit/io.github.vineetchoudhary.Downloader",
  ]
end
