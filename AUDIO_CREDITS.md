# Audio credits and licence

All audio in `SIGIL Catch/Resources/Audio/` except the theme song is original, generated for SIGIL Catch on 1 Dec 2026.
None of it copies or samples an existing song.

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `music_melody.m4a`, `music_drums.m4a`, `music_bass.m4a` | Adaptive music: one 30 s loop (128 BPM, C major / A minor pentatonic), split into three layers that play in sync | Generated with ElevenLabs (text-to-sound, prompt: mystical electronic game music, 128 BPM, sparkling arpeggios, deep bass) on a paid plan; split into layers with Demucs (MIT licence) | ElevenLabs paid-plan output: royalty-free commercial use, including games and apps (elevenlabs.io/terms-of-use, elevenlabs.io/sound-effects) |
| `sfx_fire.m4a`, `sfx_water.m4a`, `sfx_leaf.m4a`, `sfx_lightning.m4a` | Catch sound for each element | Generated with ElevenLabs (text-to-sound) | Same as above |
| `sfx_perfect.m4a`, `sfx_combo_up.m4a`, `sfx_game_over.m4a` | Perfect chime, combo level-up, game over | Generated with ElevenLabs (text-to-sound) | Same as above |
| Catch tone | Bell-like pluck climbing C major pentatonic | Synthesised in code (`GameAudio.makePluck`) | Original code |
| `music_song_instrumental.m4a`, `music_song_vocals.m4a` | "Light It Up", the SIGIL Catch theme song (132.5 BPM, A-flat major): the first 108.5 s (intro to the end of the second chorus), split into an instrumental and a vocal stem that loop together. The vocals play clear from the first tile; the instrumental starts muffled and opens up as the run builds | Supplied by Allen (the game's owner) on 1 Dec 2026; split with Demucs htdemucs (MIT licence); 128 kbps AAC | Owner-supplied. If it was made with an AI music service (e.g. Suno), commercial use in the App Store needs that service's paid plan |

The files may be used in the app; they must not be resold or redistributed on their own as sound packs.

## Dropping in a song

The bundled song stems take priority, so the game plays the song. The game picks its music from whichever files are in `SIGIL Catch/Resources/Audio/` (`MusicArrangement` in `GameRules.swift`), in this order:

1. `music_song_instrumental` + `music_song_vocals`: a song split into two stems (e.g. Suno's stem export). The instrumental plays from the first tile, muffled at first and opening up as the run builds; the vocals are clear from the first tile (`GameRules.vocalsEntryCatches`).
2. `music_song`: one full-mix song file. It plays from the first tile, muffled at first and opening up as the run builds.
3. `music_melody` + `music_drums` + `music_bass`: the current 30 s layered loop.

Files can be .m4a, .mp3 or .wav, up to 120 s (longer files are cut); the song loops as a whole, so cut it to a section that loops cleanly. Add a row above with its source and licence (for Suno: made on a paid Pro/Premier plan, which grants commercial use).
