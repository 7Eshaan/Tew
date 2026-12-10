# Shipping & Release Guide (Apple Developer ID, Notarization, Sparkle & Homebrew)

Steps that require your Apple Developer account and signing keys:

---

## 1. Developer ID Application Certificate
1. Sign in to [Apple Developer → Certificates](https://developer.apple.com/account/resources/certificates/list) with your paid Apple Developer account.
2. Create a **Developer ID Application** certificate (using a Certificate Signing Request from **Keychain Access → Certificate Assistant → Request a Certificate from a Certificate Authority**).
3. Download and double-click the `.cer` file to install it into your login keychain.
4. Verify your signing identity name:
   ```bash
   security find-identity -v -p codesigning
   ```
   Copy the exact string, e.g. `Developer ID Application: Eshaan (TEAMID1234)`.

---

## 2. Store Apple Notary Credentials in Keychain
1. Create an **App-Specific Password** at [appleid.apple.com](https://appleid.apple.com) → Sign-In and Security → App-Specific Passwords.
2. Save it in your macOS keychain for `notarytool`:
   ```bash
   xcrun notarytool store-credentials "TewNotary" \
     --apple-id "you@example.com" \
     --team-id "TEAMID1234" \
     --password "xxxx-xxxx-xxxx-xxxx"
   ```

---

## 3. Generate Sparkle EdDSA Update Keys
1. Download the latest [Sparkle 2 release](https://github.com/sparkle-project/Sparkle/releases) (or link Sparkle 2 via SwiftPM in Xcode).
2. Generate your EdDSA signing key pair (private key stays in your macOS keychain; never commit it):
   ```bash
   ./bin/generate_keys
   ```
3. Copy the printed public key string into `SPARKLE_PUBLIC_ED_KEY` when building releases (and into `Info.plist`'s `SUPublicEDKey`).

---

## 4. Build, Sign (Hardened Runtime), Notarize, and Staple DMG
Run the release script:
```bash
chmod +x scripts/release-dmg.sh
DEVELOPER_ID_IDENTITY="Developer ID Application: Your Name (TEAMID1234)" \
NOTARY_PROFILE="TewNotary" \
SPARKLE_PUBLIC_ED_KEY="YOUR_PUBLIC_EDDSA_KEY" \
VERSION="0.1.0" \
./scripts/release-dmg.sh
```
This script:
- Builds universal (`arm64` + `x86_64`) `Tew` and `TewHook`
- Codesigns `TewHook` and `Tew.app` inside-out with `--options runtime --timestamp` and [packaging/Tew.entitlements](../packaging/Tew.entitlements)
- Packages `build/Tew-0.1.0.dmg` and signs the DMG
- Submits to Apple Notary Service (`xcrun notarytool submit --wait`), staples the ticket (`xcrun stapler staple`), and verifies Gatekeeper (`spctl --assess`)
- Prints the SHA-256 hash for Homebrew.

---

## 5. Sign Update Archive & Publish Release
1. Sign the notarized DMG with Sparkle's EdDSA tool:
   ```bash
   ./bin/sign_update build/Tew-0.1.0.dmg
   ```
2. Update [appcast.xml](../appcast.xml) with the `sparkle:edSignature`, byte `length`, `CFBundleVersion`, and release URL, then commit and push `appcast.xml`.
3. Upload `build/Tew-0.1.0.dmg` to a GitHub Release tagged `v0.1.0`.
4. Update `sha256` and `version` in [packaging/homebrew/tew.rb](../packaging/homebrew/tew.rb) (either in your `homebrew-tew` tap repo or submitted to `homebrew-cask`).
