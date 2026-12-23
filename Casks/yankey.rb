# Tap lives in the same repo (Casks/ at root), so no separate homebrew-tap repo is needed.
# Then: brew tap alvianfazlur/yankey https://github.com/alvianfazlur/yankey && brew install --cask yankey
cask "yankey" do
  version "0.3.0"
  sha256 "cbcb3110d60fa7b85f3b3b4ea548c45b4fd5c6db597d0c8e60f9839b8685dd0f"

  url "https://github.com/alvianfazlur/yankey/releases/download/v#{version}/YanKey-#{version}.zip"
  name "YanKey"
  desc "Light, encrypted password manager for the menu bar"
  homepage "https://github.com/alvianfazlur/yankey"

  depends_on macos: ">= :ventura"

  app "YanKey.app"

  # No zap stanza on purpose: the vault in ~/Library/Application Support/YanKey must survive uninstall.
end
