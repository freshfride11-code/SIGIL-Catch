# Audio credits and licence

Every track in the game was made with Suno on a paid plan whose terms grant commercial use, and the game's owner (Allen Tackie) holds that licence for Ballaster. The game effects and the layered loop were generated for Ballaster with ElevenLabs on a paid plan, which grants the same commercial use; they were generated on 1 Dec 2026. The theme song and Afrobeat medley are edited from tracks the owner made with Suno and supplied.

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `music_melody.m4a`, `music_drums.m4a`, `music_bass.m4a` | Adaptive music: one 30 s loop (128 BPM, C major / A minor pentatonic), split into three layers that play in sync | Generated with ElevenLabs (text-to-sound, prompt: mystical electronic game music, 128 BPM, sparkling arpeggios, deep bass) on a paid plan; split into layers with Demucs (MIT licence) | ElevenLabs paid-plan output: royalty-free commercial use, including games and apps (elevenlabs.io/terms-of-use, elevenlabs.io/sound-effects) |
| `sfx_fire.m4a`, `sfx_water.m4a`, `sfx_leaf.m4a`, `sfx_lightning.m4a` | Catch sound for each element | Generated with ElevenLabs (text-to-sound) | Same as above |
| `sfx_perfect.m4a`, `sfx_combo_up.m4a`, `sfx_game_over.m4a` | Perfect chime, combo level-up, game over | Generated with ElevenLabs (text-to-sound) | Same as above |
| Catch tone | Bell-like pluck climbing C major pentatonic | Synthesised in code (`GameAudio.makePluck`) | Original code |
| `music_song_instrumental.m4a`, `music_song_vocals.m4a` | "Light It Up", the theme song (132.5 BPM, A-flat major): the first 108.5 s (intro to the end of the second chorus), split into an instrumental and a vocal stem that loop together. The vocals play clear from the first tile; the instrumental starts muffled and opens up as the run builds | Made with Suno on the owner's paid plan, which grants commercial use; split with Demucs htdemucs (MIT licence); 128 kbps AAC | Suno paid-plan output; the game's owner holds the licence for use in this app |
| `music_afrobeat.m4a` | One uninterrupted excerpt of the supplied Afrobeat song, from 00:34 through the recording's end (about 147 seconds); no sections are rearranged or crossfaded, and the excerpt loops as a whole during play | Made with Suno on the owner's paid plan, which grants commercial use; cut and encoded with FFmpeg | Suno paid-plan output; the game's owner holds the licence for use in this app |
| `music_uploaded_track.mp3` | Full-mix song from the owner-provided recording (88.7 s; estimated 92 BPM, F minor); added as a shuffled complete song and looped as a whole | Made with Suno on the owner's paid plan, which grants commercial use | Suno paid-plan output; the game's owner holds the licence for use in this app |
| `music_uploaded_track_2.mp3` | Full-mix song from the owner-provided recording (185.1 s; estimated 144 BPM, F major); added as a shuffled complete song and looped as a whole | Made with Suno on the owner's paid plan, which grants commercial use | Suno paid-plan output; the game's owner holds the licence for use in this app |

All game audio was made with Suno on a paid plan that grants commercial use, and the game's owner holds the licence for this app. Do not resell the audio on its own as a sound pack.

## Dropping in a song

At each new run, the game shuffles all complete bundled songs without repeating the previous one when possible. It uses the layered loop only when no complete song is available (`MusicArrangement` in `GameRules.swift`):

1. `music_song_instrumental` + `music_song_vocals`: a song split into two stems (e.g. Suno's stem export). The instrumental plays from the first tile, muffled at first and opening up as the run builds; the vocals are clear from the first tile (`GameRules.vocalsEntryCatches`).
2. `music_song`: one full-mix song file. It plays from the first tile, muffled at first and opening up as the run builds.
3. `music_afrobeat`: one full-mix continuous excerpt from 0:34 to the recording's end.
4. `music_uploaded_track`: the newly supplied 88.7 s full-mix song, with the catch chime shifted to fit its F-minor tonality.
5. `music_uploaded_track_2`: the newly supplied 185.1 s full-mix song, with the catch chime shifted to F major.
6. `music_melody` + `music_drums` + `music_bass`: the 30 s layered fallback loop.

Files can be .m4a, .mp3, .wav, .aiff, .aif, .caf, .mp4 or .aac. Most complete songs are capped at 120 s when loaded; the Afrobeat excerpt is allowed up to 180 s and the second uploaded song up to 190 s so it is not cut off. Songs loop as a whole, so choose a section that loops cleanly. Every row above was made with Suno on a paid plan that grants commercial use.

A song sent off the songs page does not need an entry here: any audio file, under any name, is filed as `music_<name>` and the game plays it as one complete song (`Soundtrack.uploaded`). The newest three on the device are decoded at launch, the rest wait on the server, and a song that is new to the game plays at the next run ahead of the shuffle. Its tempo and key were never measured, so the run keeps the bundled song's pace and the catch chime stays in its key.

## Rounds

A complete song is cut into up to three parts (`LoopPlanner.sectionSeams`), each a seamless loop of whole bars. A run plays one part per round, the loudest part first, so a round is a part of the song the run has not heard yet rather than the same part again. Each round plays a little faster than the one before, up to 1.3x: the field shakes, the run says get ready, and the tiles speed up with the music. The layered loop has no rounds of its own: it is the short 30 s fallback and repeats as it is.
