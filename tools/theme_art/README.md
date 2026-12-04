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

Most looks need no texture at all: `SIGIL Catch/ThemeArtwork.swift` draws them when they are first
needed (`DrawnTheme`: deep sea, eruption, neon circuit, enchanted, dune dusk, paper craft, starfall,
alpine dawn, zen garden, thunderhead, night city, crystal cave). They are rendered into the same
frame as the generated art — 270 x 360 of tile inside 36 px of shadow padding, and a 780 x 1688
backdrop — so the field draws both kinds identically and this script does not have to be re-run for
them.

To add one:

1. add a case to `DrawnTheme` and give it a tile material in `material(rgb:noise:element:)`, built
   through `TileShader` (a height field plus the colour at each point: bumps become highlights and
   shade) — `TileShader.swift` has the shader, and the existing materials show the patterns for
   craters, facets, strata, bubbles and neon tubes;
2. give it a backdrop in `backgroundImage()`'s switch, painted with the `ArtDraw` helpers (gradient,
   radial glow, tiled noise, grain, vignette) plus whatever the scene needs;
3. list it in `GameThemes.all` with `art: .drawn(.yourCase)`, its four element colours, an accent
   and a lane-line colour. The unlock thresholds are the milestone slots, not the looks, so a new
   look joins the per-run shuffle without moving any existing threshold.

