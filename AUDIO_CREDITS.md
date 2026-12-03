# Audio credits and licence

Game effects and the original layered loop were generated for SIGIL Catch on 1 Dec 2026. The theme song and Afrobeat medley are edited from audio supplied by the game's owner.

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `music_melody.m4a`, `music_drums.m4a`, `music_bass.m4a` | Adaptive music: one 30 s loop (128 BPM, C major / A minor pentatonic), split into three layers that play in sync | Generated with ElevenLabs (text-to-sound, prompt: mystical electronic game music, 128 BPM, sparkling arpeggios, deep bass) on a paid plan; split into layers with Demucs (MIT licence) | ElevenLabs paid-plan output: royalty-free commercial use, including games and apps (elevenlabs.io/terms-of-use, elevenlabs.io/sound-effects) |
| `sfx_fire.m4a`, `sfx_water.m4a`, `sfx_leaf.m4a`, `sfx_lightning.m4a` | Catch sound for each element | Generated with ElevenLabs (text-to-sound) | Same as above |
| `sfx_perfect.m4a`, `sfx_combo_up.m4a`, `sfx_game_over.m4a` | Perfect chime, combo level-up, game over | Generated with ElevenLabs (text-to-sound) | Same as above |
| Catch tone | Bell-like pluck climbing C major pentatonic | Synthesised in code (`GameAudio.makePluck`) | Original code |
| `music_song_instrumental.m4a`, `music_song_vocals.m4a` | "Light It Up", the SIGIL Catch theme song (132.5 BPM, A-flat major): the first 108.5 s (intro to the end of the second chorus), split into an instrumental and a vocal stem that loop together. The vocals play clear from the first tile; the instrumental starts muffled and opens up as the run builds | Supplied by Allen (the game's owner) on 1 Dec 2026; split with Demucs htdemucs (MIT licence); 128 kbps AAC | Owner-supplied. If it was made with an AI music service (e.g. Suno), commercial use in the App Store needs that service's paid plan |
| `music_afrobeat.m4a` | One uninterrupted excerpt of the supplied Afrobeat song, from 00:34 through the recording's end (about 147 seconds); no sections are rearranged or crossfaded, and the excerpt loops as a whole during play | Supplied by the game's owner; cut and encoded with FFmpeg | Owner-supplied; the owner should verify rights for distribution in the app |
| `music_uploaded_track.mp3` | Full-mix song from the owner-provided recording (88.7 s; estimated 92 BPM, F minor); added as a shuffled complete song and looped as a whole | Uploaded by the game owner on 3 Dec 2026; MP3 retained as supplied | Owner-supplied; the owner should verify rights for distribution in the app |
| `music_uploaded_track_2.mp3` | Full-mix song from the owner-provided recording (185.1 s; estimated 144 BPM, F major); added as a shuffled complete song and looped as a whole | Uploaded by the game owner on 3 Dec 2026; MP3 retained as supplied | Owner-supplied; the owner should verify rights for distribution in the app |

Generated game audio may be used under the applicable service terms. Owner-supplied songs should only be distributed in the app if the owner holds the necessary rights; do not resell audio on its own as a sound pack.

## Dropping in a song

At each new run, the game shuffles all complete bundled songs without repeating the previous one when possible. It uses the layered loop only when no complete song is available (`MusicArrangement` in `GameRules.swift`):

1. `music_song_instrumental` + `music_song_vocals`: a song split into two stems (e.g. Suno's stem export). The instrumental plays from the first tile, muffled at first and opening up as the run builds; the vocals are clear from the first tile (`GameRules.vocalsEntryCatches`).
2. `music_song`: one full-mix song file. It plays from the first tile, muffled at first and opening up as the run builds.
3. `music_afrobeat`: one full-mix continuous excerpt from 0:34 to the recording's end.
4. `music_uploaded_track`: the newly supplied 88.7 s full-mix song, with the catch chime shifted to fit its F-minor tonality.
5. `music_uploaded_track_2`: the newly supplied 185.1 s full-mix song, with the catch chime shifted to F major.
6. `music_melody` + `music_drums` + `music_bass`: the 30 s layered fallback loop.

Files can be .m4a, .mp3 or .wav. Most complete songs are capped at 120 s when loaded; the Afrobeat excerpt is allowed up to 180 s and the second uploaded song up to 190 s so it is not cut off. Songs loop as a whole, so choose a section that loops cleanly. Add a row above with its source and licence (for Suno: made on a paid Pro/Premier plan, which grants commercial use).
