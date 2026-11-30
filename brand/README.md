# Brand logos

ExoShelf logo variants:

- `exoshelf-dark.png` — for dark backgrounds (site, dark UI surfaces)
- `exoshelf-light.png` — for light backgrounds (print, light UI surfaces)
- `exoshelf-dark.ico` / `exoshelf-light.ico` — multi-size `.ico` bundles of the
  same art, kept for Windows-style consumers (shortcut icons, external tools).
  Nothing in the Linux-only build reads them; `build/icons/` carries the PNGs
  electron-builder and the window icon actually consume.

All are original artwork created for this project and are licensed under the
same license as the rest of ExoShelf: **GNU GPL v3** (see `LICENSE.md` at the
repository root).

Copyright © 2026 Tuomo Tuunanen.

The website uses a size-optimized copy of the dark logo at `site/img/logo-dark.png`;
regenerate it after editing the source art:

```sh
python3 -c "from PIL import Image; im = Image.open('brand/exoshelf-dark.png'); im.thumbnail((320, 320)); im.save('site/img/logo-dark.png', optimize=True)"
```

The desktop app icons are rendered from the transparent square master
`scripts/icon-source.png`, which is the light logo with its white background
removed (border-connected flood fill, so the robot's own white armor stays
opaque). The packaging icons live in `build/icons/` (consumed by
electron-builder, see `electron-builder.yml`); regenerate them after editing
the source art:

```sh
python3 - <<'EOF'
from PIL import Image
src = Image.open("scripts/icon-source.png")
for size in (32, 64, 128, 256, 512):
    im = src.copy()
    im.thumbnail((size, size), Image.LANCZOS)
    im.save(f"build/icons/{size}x{size}.png", optimize=True)
src.resize((512, 512), Image.LANCZOS).save("build/icons/icon.png", optimize=True)
EOF
```
