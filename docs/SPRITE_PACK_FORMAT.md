# Tew Sprite Pack Format (`schemaVersion: 1`)

Tew supports custom pet sprite packs via a simple, declarative folder format. Drag and drop any sprite pack folder into **Settings → Pet & Sprites** (or click **Choose Folder…**) to validate and import it.

> **Security Model:** Sprite packs contain **no executable code, scripts, HTML, or SVG**. All image frames are safely decoded via ImageIO (`CGImageSource`) with file size and pixel dimension limits (`<= 2 MB` per frame, `<= 1024×1024 px`). Relative paths are canonicalized and rejected if they escape the pack directory.

---

## Folder Layout

### Option A: Frame-Based Pack (`"kind": "frames"`)

```text
my-pet-pack/
├── manifest.json
├── idle.png          (required)
├── tap_left.png      (optional — falls back to idle.png)
├── tap_right.png     (optional)
├── sleep.png         (optional)
├── frenzy.png        (optional)
└── happy.png         (optional)
```

Allowed image extensions: `.png`, `.jpg`, `.jpeg`, `.tiff`. Recommended canvas aspect ratio is `34:22` (e.g., `136×88` or `272×176` transparent PNG). Tew automatically applies squash & stretch, bounce, and sleep `Z` animations to your frames.

Example `manifest.json`:

```json
{
  "schemaVersion": 1,
  "id": "matcha-puff",
  "name": "Matcha Puff",
  "author": "Your Name",
  "kind": "frames",
  "frames": {
    "idle": "idle.png",
    "tapLeft": "tap_left.png",
    "tapRight": "tap_right.png",
    "sleep": "sleep.png",
    "frenzy": "frenzy.png",
    "happy": "happy.png"
  }
}
```

### Option B: Vector Palette Pack (`"kind": "vector"`)

Use Tew's built-in Core Animation vector animals (`"cat"`, `"dog"`, or `"bunny"`; legacy `"drop"`/`"pebble"`/`"dew"` still map to cat/dog/bunny) with custom `#RRGGBB` colors:

```json
{
  "schemaVersion": 1,
  "id": "blueberry-mochi",
  "name": "Blueberry Mochi",
  "author": "Your Name",
  "kind": "vector",
  "vector": {
    "bodyShape": "dog",
    "bodyHex": "#DDE8FF",
    "outlineHex": "#1F2A44",
    "tuftHex": "#5B8DEF",
    "blushHex": "#FF8FA3"
  }
}
```

---

## Validation Rules
- `schemaVersion` must be `1`.
- `id` must be 1–40 characters matching `[a-zA-Z0-9_-]`.
- `name` must be 1–32 non-empty characters.
- `manifest.json` must be `<= 64 KB`.
- Frame paths must be relative inside the pack directory (no `/`, `~`, `\`, `..`, or symlinks pointing outside the pack).
- Any script or executable file (`.sh`, `.js`, `.py`, `.svg`, `.html`, `.dylib`, `.app`, etc.) in the pack directory causes import rejection.
