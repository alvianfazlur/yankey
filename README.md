# YanKey

A small, encrypted password manager that lives in the macOS menu bar. One local vault file, no account, no sync, no network code.

A floating panel opens with a global hotkey, including on top of full-screen apps, so you can copy or type a login without leaving the page you are on.

## Features

- Floating panel on `⌃⌥Space`, pinned to the top-right of the screen under the mouse. Works over full-screen apps and does not steal focus from them.
- Search, add, edit and delete entries (title, username, password, URL, notes). Built-in password generator.
- Two ways to fill a login:
  - **Copy** (default): copy the username or password, then paste with `⌘V`. The clipboard entry is marked concealed and cleared after 30 seconds if unchanged.
  - **Type**: type into the focused field, or username, `Tab`, password in one go. Needs the Accessibility permission.
- Optional Touch ID unlock.
- Auto-lock after 5 minutes idle, on sleep and on screen lock.
- Change master password, CSV import (Bitwarden, Chrome and similar headers) and CSV export.
- Universal binary (Apple silicon and Intel), about 1.4 MB. macOS 13 or later.

## Install

```sh
brew tap alvianfazlur/yankey https://github.com/alvianfazlur/yankey
brew install --cask alvianfazlur/yankey/yankey
```

The app is signed ad hoc, so Gatekeeper blocks the first launch of a downloaded copy. Clear the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/YanKey.app
```

Update with:

```sh
brew update && brew upgrade --cask yankey
```

Quit and reopen YanKey afterwards. A running instance keeps the old version until it restarts.

## Usage

1. Open YanKey. On first launch it asks you to create a vault with a master password.
2. Press `⌃⌥Space` any time to show or hide the panel. `Esc` or the ✕ button also hides it.
3. Click the person or key icon on an entry to copy (or type) the username or password.
4. The gear icon opens settings: change master password, Touch ID, type mode, CSV import and export.

The master password cannot be recovered. If you forget it, the vault cannot be opened.

## How it stores data

The vault is one file: `~/Library/Application Support/YanKey/vault.yankey` (mode `0600`, directory `0700`).

- Key derivation: PBKDF2-HMAC-SHA256, 600,000 iterations, random 16-byte salt.
- Encryption: ChaCha20-Poly1305 (CryptoKit) over the whole entry list, with a fresh random nonce on every save.
- The file header (version, iteration count, salt) is bound to the ciphertext as associated data, so tampering with it makes decryption fail.
- Titles, usernames and URLs are encrypted too. The file only reveals its size, iteration count and salt.
- Writes are atomic.

To back up, copy the file. To move to another Mac, copy it to the same path.

### Touch ID

Touch ID is an app-level gate. The vault key is stored in the login Keychain and released after a successful Touch ID check. Keychain items bound to biometrics need an Apple-provisioned entitlement that ad-hoc builds do not have, so this is weaker than a Secure Enclave or biometric-ACL design. It is opt-in and can be switched off in settings.

### What it does not protect against

- Malware running as your user while the vault is unlocked.
- Secrets lingering in process memory. Swift strings are not zeroized.
- CSV exports. They are plaintext by design; the app warns before writing one.

## Limitations

- No browser integration or automatic form detection. The panel does not know which site is open.
- No sync between devices. One vault per user.
- Type mode can fail on sites that use custom input fields or reject synthetic key events. Copy mode is the reliable fallback.
- Builds are ad-hoc signed and not notarized. Each update may make macOS ask again for Keychain and Accessibility permission.

## Build from source

Requires the Swift 5.9+ toolchain (Command Line Tools are enough).

```sh
swift build            # debug build
swift test             # crypto and CSV tests
Scripts/build-app.sh   # universal dist/YanKey.app and dist/YanKey-<version>.zip
```

With Command Line Tools only (no Xcode), the newest SDK may lack the SwiftUI macro plugin. `Scripts/build-app.sh` falls back to the 26.x SDK automatically. For `swift build` and `swift test`, set it yourself:

```sh
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
```

Set `CODESIGN_IDENTITY` to sign with a Developer ID instead of ad hoc.

## Release

Commit your changes, then:

```sh
Scripts/release.sh 0.3.2
```

This builds, pushes, creates a GitHub release with the zip, then updates `version` and `sha256` in `Casks/yankey.rb` and pushes that. It needs the `gh` CLI, logged in.

## License

[MIT](LICENSE)
