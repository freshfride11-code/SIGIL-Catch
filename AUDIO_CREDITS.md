# Audio credits and licence

All audio in `SIGIL Catch/Resources/Audio/` is original, generated for SIGIL Catch on 1 Dec 2026.
None of it copies or samples an existing song.

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `music_melody.m4a`, `music_drums.m4a`, `music_bass.m4a` | Adaptive music: one 30 s loop (128 BPM, C major / A minor pentatonic), split into three layers that play in sync | Generated with ElevenLabs (text-to-sound, prompt: mystical electronic game music, 128 BPM, sparkling arpeggios, deep bass) on a paid plan; split into layers with Demucs (MIT licence) | ElevenLabs paid-plan output: royalty-free commercial use, including games and apps (elevenlabs.io/terms-of-use, elevenlabs.io/sound-effects) |
| `sfx_fire.m4a`, `sfx_water.m4a`, `sfx_leaf.m4a`, `sfx_lightning.m4a` | Catch sound for each element | Generated with ElevenLabs (text-to-sound) | Same as above |
| `sfx_perfect.m4a`, `sfx_combo_up.m4a`, `sfx_game_over.m4a` | Perfect chime, combo level-up, game over | Generated with ElevenLabs (text-to-sound) | Same as above |
| Catch tone | Bell-like pluck climbing C major pentatonic | Synthesised in code (`GameAudio.makePluck`) | Original code |

The files may be used in the app; they must not be resold or redistributed on their own as sound packs.

## Dropping in a song

The game picks its music from whichever files are in `SIGIL Catch/Resources/Audio/` (`MusicArrangement` in `GameRules.swift`), in this order:

1. `music_song_instrumental` + `music_song_vocals`: a song split into two stems (e.g. Suno's stem export). The instrumental plays from the first tile, muffled at first and opening up as the run builds; the vocals come in at 35 catches.
2. `music_song`: one full-mix song file. It plays from the first tile, muffled at first and opening up as the run builds.
3. `music_melody` + `music_drums` + `music_bass`: the current 30 s layered loop.

Files can be .m4a, .mp3 or .wav, up to 120 s (longer files are cut); the song loops as a whole, so cut it to a section that loops cleanly. Add a row above with its source and licence (for Suno: made on a paid Pro/Premier plan, which grants commercial use).
