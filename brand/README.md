# Brand logos

ExoShelf logo variants:

- `exoshelf.png` — the logo master: 1254×1254 RGBA with a transparent
  background, so the art sits naturally on dark and light surfaces alike.
- `exoshelf.ico` — multi-size `.ico` bundle of the same art, kept for
  Windows-style consumers (shortcut icons, external tools). Nothing in the
  Linux-only build reads it; `build/icons/` carries the PNGs electron-builder
  and the window icon actually consume.

All are original artwork created for this project and are licensed under the
same license as the rest of ExoShelf: **GNU GPL v3** (see `LICENSE.md` at the
repository root).

Copyright © 2026 Tuomo Tuunanen.

The website uses a size-optimized copy of the master at `site/img/logo.png`;
regenerate it after editing the source art:

```sh
python3 -c "from PIL import Image; im = Image.open('brand/exoshelf.png'); im.thumbnail((480, 480), Image.LANCZOS); im.save('site/img/logo.png', optimize=True)"
```

The app UI (About page and sidebar brand) imports a 192px copy bundled by
Vite from `frontend/src/assets/exoshelf-logo.png`; regenerate it the same
way after editing the source art.

The desktop app icons are rendered from the transparent square master
`scripts/icon-source.png` (same art as `brand/exoshelf.png`; kept as a
separate copy because the packaging pipeline pins that path). The packaging
icons live in `build/icons/` (consumed by electron-builder, see
`electron-builder.yml`); regenerate them after editing the source art:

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
