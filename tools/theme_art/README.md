# Theme art

`make_theme_art.py` draws every textured theme's tiles and background into
`SIGIL Catch/Assets.xcassets/Themes/` (tiles: `tile_<theme>_<element>`, backgrounds: `bg_<theme>`).

```bash
pip install numpy scipy pillow
python3 tools/theme_art/make_theme_art.py "SIGIL Catch/Assets.xcassets"            # all themes
python3 tools/theme_art/make_theme_art.py "SIGIL Catch/Assets.xcassets" biscuit    # one theme
```

Each tile is lit like a small 3D object (bevel, grain, holes, studs, stitches, facets) so it reads as
a real material. To add a textured theme: add a tile function and a background function, list it in
`THEMES` and `BACKGROUNDS`, then add a matching entry (same key, unlock score, colours) to
`GameThemes.all` in `SIGIL Catch/GameThemes.swift`.

## Themes drawn in code

Half the looks need no texture at all: `SIGIL Catch/ThemeArtwork.swift` draws them with Core
Graphics when they are first needed (`DrawnTheme`: deep sea, volcano, circuit, grove, desert,
paper). They are rendered into the same frame as the generated art — 270 x 360 of tile inside 36 px
of shadow padding, and a 780 x 1688 backdrop — so the field draws both kinds identically and this
script does not have to be re-run for them. To add one, add a case to `DrawnTheme`, give it a
corner radius, a tile motif and a backdrop, then list it in `GameThemes.all` with
`art: .drawn(.yourCase)`.
