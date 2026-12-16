# Display Tweaks

A mod for [Dungeon Rampage Haxe](https://github.com/Tutez64/Dungeon-Rampage-Haxe) that adds display modes, multi-monitor support with per-monitor profiles, aspect ratio framing, global custom resolutions, Extended View / Adaptive FOV, HUD scaling & ultrawide anchoring, and world-only Render Scale with AMD FSR 1.0 and 9-tap FidelityFX CAS.

<!-- drh:show -->
Adds display mode, per-monitor profile, aspect ratio, global resolution, Extended View Dungeon framing, HUD scaling/anchoring, and world-only Stage3D scaling & upscaling options for **Dungeon Rampage Haxe** inside **Settings -> MODS** (`Display Tweaks`).

## Features

- **Display Mode**: Starts on **Default** (preserves startup mode until changed), then switches between **Fullscreen**, true **Borderless** windowed (Windows; desktop fullscreen fallback on Linux), and **Windowed** (toggle Fullscreen anytime via **F11** / **Alt+Enter**).
- **Monitor & Per-Monitor Profiles**: Picks the target display (**Auto** or **Monitor 1..N**) for Fullscreen, Borderless, and Windowed centering, adapts cleanly on display hotplug connect/disconnect, and automatically saves/restores all Display Tweaks settings per monitor profile (`monitor_profiles.json`).
- **Aspect Ratio & Global Resolution**: Automatically detects your monitor's native aspect ratio and resolution on first launch and reset, with **16:9**, **16:10**, **21:9**, **4:3**, **32:9**, **5:4**, **3:2**, and **1:1** dynamically filtering 90+ resolutions—sizing **Windowed** mode and controlling global rendering resolution across Town, menus, Flash UI, and Dungeons in **Fullscreen** and **Borderless**.
- **View Option**:
  - **Standard** — Crisp `16:9` framing centered inside the viewport.
  - **Adaptive** — Undistorted Extended View dungeon camera expansion (`mCullRect`, expanded tile visibility, dynamic void-edge filler tiles, full-screen `mFadeWash`, ultimate/cutscene fades, modal curtains, and flicker-free death grayscale) with automatic Dungeon HUD & overlay anchoring.
  - **Stretch** — Stretches framing edge-to-edge without black bars.
- **Side Artwork**: Toggles whether background side artwork remains visible outside `16:9` in **Standard** mode.
- **HUD Scale (`75%` – `125%`)**: Uniformly scales the in-dungeon HUD across both **Original** and **Condensed** layouts (including live mid-dungeon layout switches) while preserving hitboxes, tooltips, world cutout masking, and aligned coin/XP pickup flight animations.
- **Ultrawide HUD**: Configures horizontal Dungeon HUD placement in ultrawide Extended View (**16:9 Center**, **Safe (50%)**, **Wide (75%)**, or **Full Edges**).
- **Render Scale (`10%` – `200%`)**: Scales world rendering resolution independently while keeping the HUD and Flash UI crisp at native resolution (automatically hidden when an **AMD FSR 1.0** preset controls scale).
- **Upscaler & Sharpness (`0%` – `100%`)**:
  - **Off** — Standard hardware scaling via **Render Scale**.
  - **AMD FSR 1.0** — **FsrEasuF** (12-tap elliptical Lanczos2) + **FsrRcasF** sharpening (**Ultra Quality** `77%` · **Quality** `67%` · **Balanced** `59%` · **Performance** `50%` · **Ultra Performance** `33%` · **Native** `100%` · **Custom**).
  - **FidelityFX CAS** — Full 9-tap `ffx_cas.h` Contrast-Adaptive Sharpening tuned to enhance detail without edge clipping or halos.

### Attributions
- **AMD FidelityFX Super Resolution 1.0** (`FsrEasuF` / `FsrRcasF`) and **FidelityFX CAS** are derived from [AMD GPUOpen FidelityFX](https://github.com/GPUOpen-Effects) under the **MIT License** (`Copyright (c) 2021 Advanced Micro Devices, Inc. All rights reserved.`).
- AMD, AMD FidelityFX, and AMD FSR are trademarks of Advanced Micro Devices, Inc. This mod is an independent community project and is not affiliated with or endorsed by AMD.
<!-- /drh:show -->
