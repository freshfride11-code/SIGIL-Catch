# Theme art

`make_theme_art.py` draws every theme's tile textures and background into
`SIGIL Catch/Assets.xcassets/Themes/` (tiles: `tile_<theme>_<element>`, backgrounds: `bg_<theme>`).

```bash
pip install numpy scipy pillow
python3 tools/theme_art/make_theme_art.py "SIGIL Catch/Assets.xcassets"            # all themes
python3 tools/theme_art/make_theme_art.py "SIGIL Catch/Assets.xcassets" biscuit    # one theme
```

Each tile is lit like a small 3D object (bevel, grain, holes, studs, stitches, facets) so it reads as
a real material. To add a theme: add a tile function and a background function, list it in `THEMES`
and `BACKGROUNDS`, then add a matching entry (same key, unlock score, colours) to
`GameThemes.all` in `SIGIL Catch/GameThemes.swift`.
