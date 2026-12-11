# Shipping Tew for Free ($0 — No Apple Developer Account Required)

You do **not** need the $99/year Apple Developer Program to launch Tew as a free open-source download on X, GitHub Releases, and Homebrew.

---

## Option A: $0 Free Release (Homebrew Tap + GitHub Releases) — Recommended

### Why Homebrew Tap?
On macOS 15+ (Sequoia and newer), browser-downloaded apps without paid Apple notarization are blocked by Gatekeeper quarantine (`com.apple.quarantine`). Installing via your own **Homebrew Tap** avoids browser quarantine so strangers can install and launch Tew in one command with zero Gatekeeper prompts.

### 1. Build the Universal Release Artifacts (Free)
```bash
chmod +x scripts/package-free-release.sh
VERSION="0.1.0" ./scripts/package-free-release.sh
```
This builds universal (`arm64` + `x86_64`) ad-hoc signed `build/Tew.app`, creates `build/Tew-0.1.0.dmg` and `build/Tew-0.1.0.zip`, and prints their SHA-256 hashes.

### 2. Publish on GitHub Releases (Free)
1. Tag and create a release (`v0.1.0`) on `https://github.com/7Eshaan/Tew/releases`.
2. Upload `build/Tew-0.1.0.zip` and `build/Tew-0.1.0.dmg`.

### 3. Add the Cask to Your Homebrew Tap (`homebrew-tap`)
1. Clone `https://github.com/7Eshaan/homebrew-tap`.
2. Copy [packaging/homebrew/tew.rb](../packaging/homebrew/tew.rb) to `Casks/tew.rb` inside `homebrew-tap` (already set to the `Tew-0.1.0.zip` SHA-256), then commit and push.
3. Users install with one command:
   ```bash
   brew install --cask 7Eshaan/tap/tew
   ```
   *(And users without Homebrew can download the DMG from GitHub Releases and either click **System Settings → Privacy & Security → Open Anyway** or run `xattr -dr com.apple.quarantine /Applications/Tew.app`.)*

### 4. Free Sparkle / Appcast Updates
- Sparkle's EdDSA update signing (`generate_keys` + `sign_update`) is **100% free** and uses no Apple account.
- Update [appcast.xml](../appcast.xml) with the new version and push to `main`.
- **Status:** this is *not yet done* — no EdDSA keypair has been generated, so `appcast.xml` entries are unsigned and the built app intentionally carries no `SUPublicEDKey`. Until the maintainer runs `generate_keys`/`sign_update`, updates are manual: `UpdateChecker` reads the same appcast and offers the DMG download URL. Do not ship a placeholder signature/key.

### Trade-offs to Know About $0 Ad-Hoc Signing
1. **Input Monitoring across updates:** With ad-hoc signing (`codesign --sign -`), macOS identifies the app by its binary hash. Tew's **permission-free mode** works seamlessly across updates with zero prompts; if a user enabled optional **Input Monitoring** for precise keystroke counting/paws, macOS will ask them to re-toggle it after an update.
2. **Launch at Login:** Because `SMAppService.mainApp` rejects ad-hoc signatures, Tew automatically falls back to a standard `~/Library/LaunchAgents/com.tew.app.plist` so Launch at Login still works for free.

---

## Option B: Optional Paid Upgrade ($99/yr Apple Developer ID + Notarization)

If Tew takes off and you later enroll in the Apple Developer Program ($99/year), zero code changes are needed:
1. Install your **Developer ID Application** certificate and store notary credentials (`xcrun notarytool store-credentials "TewNotary" ...`).
2. Run [scripts/release-dmg.sh](../scripts/release-dmg.sh) with `DEVELOPER_ID_IDENTITY` and `NOTARY_PROFILE` set to produce a notarized, stapled DMG that passes Gatekeeper out of the box from Safari/Chrome.
