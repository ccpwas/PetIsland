# PetIsland

A native macOS Dynamic Island pixel-art pet companion that lives in your MacBook's notch (or centered at the top of any external display).

Built with pure **SwiftUI + AppKit + ScreenCaptureKit + CoreAudio**—zero third-party dependencies, ultra-lightweight (~500 KB installer), and crisp nearest-neighbor pixel art.

## System Requirements

- **Minimum OS**: **macOS 14.0 (Sonoma)** or later *(macOS 14.2+ recommended for Audio-Only Music Reaction mode)*.
- **Architecture**: **Apple Silicon (M1 / M2 / M3 / M4+)** for the prebuilt `.dmg` installer *(Intel Macs can build locally from source)*.
- **Display**: Designed for notched MacBooks, with automatic centered-pill fallback for external / non-notched displays.

## Features

- **Dynamic Island Notch UI**: Smoothly morphs between a collapsed notch bar (peeking pixel pet on the left wing, live mood/music indicator on the right) and an expanded pixel-art habitat on hover or click.
- **4 Hand-Crafted 2D Side-View Pixel-Art Breeds** (with walking strides, static idle, front-facing sitting poses, happy hops, and loaf sleep):
  - **Orange Cat**
  - **20% Creamy-White Pomeranian**
  - **Shiba Inu**
  - **Felis catus**
- **Real-Life Day-by-Day Growth & Aging**:
  - Set your pet's real-life **Birth Date** on first launch—or adopt a brand-new baby **Born Today**.
  - Visually grows day by day from **Baby** (0–3 months) → **Young** (3–12 months) → **Adult** (1–6 years) → **Senior** (7+ years, gradually silvering with age).
- **Real-Time Local Timezone Sky**:
  - Habitat sky rotates through **Sunrise**, **Daytime**, **Sunset**, and **Starry Night** according to your Mac's local clock.
  - Pixel **Sun** and **Crescent Moon** smoothly arc across the sky in real time.
- **Interactive Care & Play**:
  - **Cursor-Touch Petting**: Brush your cursor over your pet (or click it) for a pixel-art heart speech bubble and floating hearts.
  - **Mid-Air Dragging & 7-Second Desktop Escape Easter Egg**: Drag your pet into the habitat sky—or keep dragging for **more than 7 seconds** to let it escape and roam freely across your entire desktop (unaffected by island auto-hide!), drop pixel messes on screen (cleaned one by one), and drag it back into the Dynamic Island anytime to bring it (and any messes) home.
  - **5-Box Care Bars (20% per box)**:
    - **Hunger / Feed**: Unlocks at 1 box (≤ 20%) and refills to 100%.
    - **Happiness / Pet**: Boosted by hovering, clicking, and caring.
    - **Cleanliness / Bath**: Unlocks at 2 boxes (≤ 40%) and refills to 100%.
    - **Rest / Nap**: Put your pet down for a cozy nap anytime.
  - **Inline Click-to-Rename**: Click your pet's name in the header and dismiss to save.
- **Native Music Player Reactivity (Live BPM & Mood — Opt-In)**:
  - Toggle **Music Reaction (Live BPM)** in the menu bar paw menu (off by default; setting and full pet profile persist across restarts/kills).
  - Strictly detects **native desktop music players** (Apple Music, Spotify, TIDAL, NetEase, QQ Music, VOX, Swinsian, Deezer, Amazon Music, Roon, Qobuz, VLC)—completely excluding web browsers.
  - Analyzes real-time audio beats/BPM and song mood (**Upbeat**, **Chill**, **Emotional**) so your pet dances, bobs, or sways on the beat at times.

## Installation

1. Download **`PetIsland-Installer.dmg`** from [Releases](https://github.com/ccpwas/PetIsland/releases) (or build it locally with `./build_dmg.sh`).
2. Open the `.dmg` and drag **PetIsland** into your **Applications** folder.
3. Launch **PetIsland** from Applications.

### First-Launch Security Approval (Required for Downloaded Builds)

Because PetIsland is free, open-source, and ad-hoc signed (not notarized with a paid Apple Developer ID), macOS Gatekeeper will block it on the first open:

1. Try opening **PetIsland** once from **Applications** — when macOS says Apple cannot verify the developer, click **Done**.
2. Open **System Settings → Privacy & Security**, scroll down to the **Security** section, and click **Open Anyway** next to *"PetIsland was blocked to protect your Mac"*.
3. Confirm with Touch ID or your Mac password. After this one-time approval, PetIsland will open normally every time.

> **Terminal shortcut (optional):** You can also remove the browser download quarantine flag directly by running:
> ```bash
> xattr -cr /Applications/PetIsland.app
> ```

## Building from Source

Requires macOS 14+ (Apple Silicon) and Xcode Command Line Tools (`swiftc`).

```bash
# Build PetIsland.app (with programmatically rendered Pomeranian AppIcon.icns)
./build_app.sh

# Build the drag-to-Applications macOS installer (.dmg)
./build_dmg.sh
```

## License

MIT
