# Tap lives in the same repo (Casks/ at root), so no separate homebrew-tap repo is needed.
# Then: brew tap alvianfazlur/yankey https://github.com/alvianfazlur/yankey && brew install --cask yankey
cask "yankey" do
  version "0.3.1"
  sha256 "69b7a0e6dda0a47657714848f49b39ec968ac0f1a5b89a5bf72f35672fcb7ba2"

  url "https://github.com/alvianfazlur/yankey/releases/download/v#{version}/YanKey-#{version}.zip"
  name "YanKey"
  desc "Light, encrypted password manager for the menu bar"
  homepage "https://github.com/alvianfazlur/yankey"

  depends_on macos: ">= :ventura"

  app "YanKey.app"

  # No zap stanza on purpose: the vault in ~/Library/Application Support/YanKey must survive uninstall.
end
