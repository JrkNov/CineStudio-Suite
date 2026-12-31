# CineStudio-Suite

Native Linux video manager and simple non-linear video editor built with Vala, GTK4, libadwaita, GStreamer Editing Services (GES), and FFmpeg.

## Features (Planned for v1.0.0)
- **Video Library:** Fast folder browsing, favorite folders, video thumbnails, basic tags/ratings, and sending clips to timeline.
- **Simple Timeline Editor:** Multi-track video/audio timeline, clip trimming/splitting, crossfades, simple titles, crop/rotate, basic color adjustments (brightness, contrast, saturation, temperature), and MP4/MKV export.

## Build
```bash
./build-suite.sh 0.1.0 2>&1 | tee ~/Stažené/kompilace.txt

Nyní vytvoříme `PROJECT_CONTEXT.md`:

```bash
cat << 'EOF' > PROJECT_CONTEXT.md
# CineStudio-Suite Project Context

## Tech Stack
- **Language:** Vala
- **UI:** GTK4 + libadwaita
- **Media Engine:** GStreamer / GStreamer Editing Services (GES) + FFmpeg / ffmpegthumbnailer
- **Build System:** Meson + Ninja + Debian packaging (`dpkg-buildpackage`)

## Conventions
- All code, UI labels, comments, documentation, commits, and releases are strictly in English.
- Versioning: `0.x.x` during development until feature-complete `1.0.0`.
- Backup target: `/backup4tb/CineStudio-Suite/v<version>/`
