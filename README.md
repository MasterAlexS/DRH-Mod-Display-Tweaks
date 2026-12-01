# Display Tweaks

A mod for [Dungeon Rampage Haxe](https://github.com/Tutez64/Dungeon-Rampage-Haxe) that adds display modes, aspect ratio framing, custom resolutions, adaptive FOV, and world-only Render Scale.

<!-- drh:show -->
Adds full display, aspect ratio, resolution, viewport scaling, and internal Stage3D resolution scaling options for **Dungeon Rampage Haxe** inside **Settings -> MODS** (`Display Tweaks`).

## Features

- **Display Mode**: Starts on **Default** (preserves the game's startup mode only until you choose a mode), then switches cleanly between **Fullscreen**, **Borderless**, and **Windowed** modes (or toggle Fullscreen anytime with **F11** / **Alt+Enter**).
- **Aspect Ratio**: Ordered by PC display usage (**16:9**, **16:10**, **21:9**, **4:3**, **32:9**, **5:4**, **3:2**, and **1:1**). Dynamically filters available **Resolution** choices and frames the viewport accurately in Fullscreen.
- **Resolution**: 90 standard resolutions dynamically filtered to match the active Aspect Ratio. Resizes the window cleanly in **Windowed** mode and controls the active framing & internal rendering resolution in **Fullscreen**.
- **View Option**: Preserved automatically across all display mode and resolution changes:
  - **Standard** — Crisp `16:9` framing centered inside the active box.
  - **Adaptive** — Undistorted dungeon camera expansion for `16:10`, `21:9`, `4:3`, `32:9`, `5:4`, `3:2`, and `1:1` while keeping UI sharp and centered.
  - **Stretch** — Stretches the chosen aspect framing to fill the entire screen/window edge-to-edge without black bars.
- **Render Scale (`10%` – `200%`)**: Scales the world rendering resolution independently (`10%`–`200%`) while keeping the HUD and Flash UI crisp at native resolution.
<!-- /drh:show -->
