# Tew

A tiny, 100% native Swift 6 menu bar pet for macOS 14+ that reacts to your typing rhythm and AI coding agents — built with AppKit, SwiftUI, and Core Animation.

![Tew typing demo](docs/tew-demo.gif)

---

## Features

- **Expressive Menu Bar Pet:** Original bongo-style vector animals — Miso the ginger cat, Biscuit the puppy, and Pudding the bunny (big heads, paws hammering a desk strip to your rhythm) — with continuous typing speed, left/right paw mapping, squash & stretch, anticipation, ear/tuft spring lag, wagging tails, idle blinks/glances/yawns, frenzy blur paws & sparks, winded cool-down, hover-rub petting, and drifting sleep `Z`s.
- **Dynamic Island Preview:** Clicking the menu bar pet opens a monochrome black-and-white capsule — pet, name/state, total keystrokes with live KPM, and agent/share quick actions. The chevron springs it open into the full panel (keystroke totals, today/best-burst/streak, agent sessions, toggles); click away to dismiss. `⌃⌥T` opens Settings anytime, even with a crowded menu bar.
- **Permission-Free Out of the Box:** The pet reacts immediately using `CGEventSource.counterForEventType`, and the UI shows counting as inactive. Granting **Input Monitoring** unlocks left/right paws and precise keystroke counting (all-time total, today's count, live KPM, best burst, and day streaks) via a listen-only event tap — no counts are recorded until permission is granted. Optionally pin the all-time keystroke count beside the pet in the menu bar (toggle in the panel; the counter can be reset from the Keystrokes card).
- **AI Coding Agents (Off by Default):** Official lifecycle hooks for **Claude Code**, **Codex**, and **Cursor** — shows a tiny laptop when working, waves with an amber dot when waiting on you, celebrates completion, and tracks active session & daily agent time.
- **Custom Sprite Packs:** Switch between the 3 built-in pets with live animated previews, or drag-and-drop custom folders validated against [docs/SPRITE_PACK_FORMAT.md](docs/SPRITE_PACK_FORMAT.md).
- **Share My Day:** One-click Share Card PNG + X post draft, plus looping GIF and `.mp4` video export.
- **Ultra-Lightweight:** Core Animation layers on `NSStatusBarButton` (no Electron, no web views, `~0.00%` CPU and zero active display-link timers while asleep, `~14 MB` memory).

---

## Privacy

- **Zero accounts, zero analytics, zero ads.**
- **Tew never reads, logs, stores, or transmits what you type.** Each key event is reduced in memory to a timestamp and coarse category (`leftHand`, `rightHand`, `delete`, `shortcut`), then immediately discarded.
- **AI agent hooks never read prompts or code.** `TewHook` ignores `stdin` completely and emits only `(provider, state, pid, timestamp)` over a local Unix datagram socket (`~/Library/Application Support/Tew/agent.sock`).
- **Config safety:** Before modifying `~/.claude/settings.json`, `~/.codex/hooks.json`, or `~/.cursor/hooks.json`, Tew displays the exact diff, backs up the existing file, merges non-destructively, and cleanly removes only Tew entries when toggled off.
- **Network:** The *only* network request Tew can ever make is checking `appcast.xml` for app updates.

---

## Install (Free)

### Option 1: Homebrew Tap (Recommended — zero Gatekeeper prompts)
```bash
brew install --cask 7Eshaan/tap/tew
```

### Option 2: GitHub Releases (DMG)
Download `Tew-0.1.0.dmg` from [Releases](https://github.com/7Eshaan/Tew/releases), drag `Tew.app` to `Applications`, and if macOS says it cannot verify the developer (since Tew is free & unnotarized), either:
- Open **System Settings → Privacy & Security → Open Anyway**, or
- Run `xattr -dr com.apple.quarantine /Applications/Tew.app`

### Option 3: Build from Source
```bash
chmod +x scripts/build-tew.sh
./scripts/build-tew.sh
open build/Tew.app
```

Run unit tests (`TewCoreTests`):
```bash
swift test
```

See [docs/SHIPPING.md](docs/SHIPPING.md) for the $0 release workflow (Homebrew Tap + GitHub Releases + Appcast) as well as optional Apple Developer ID notarization.
