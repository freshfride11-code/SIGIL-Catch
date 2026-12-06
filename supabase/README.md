# Supabase backend

The music recommendation service: two edge functions and three tables, holding
aggregate counters only.

## 1. Create the database objects

In the Supabase dashboard, open **SQL Editor**, paste `schema.sql` and run it. It
creates `recommendation_events`, `region_installations` and
`recommendation_tallies`, plus `record_recommendation_event` and
`purge_old_recommendation_events`.

## 2. Deploy the functions

```bash
supabase functions deploy music-recommendation
supabase functions deploy music-events
```

Both use the `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` that Supabase
provides to an edge function. Nothing needs configuring by hand.

## 3. Point the app at it

In SIGIL Catch, open **Settings** and enter the two keys the app asks for:

- `SUPABASE_URL` — the project URL, e.g. `https://abcdefgh.supabase.co`
- `SUPABASE_ANON_KEY` — the project's **anon public** key (Project Settings >
  API Keys). Never the service role key: that one stays on the server.

Until both are entered the game plays exactly as before, with the local random
track choice and nothing sent anywhere.

## 4. Host the soundtrack

The music the app does not carry is kept in a public Storage bucket instead, so
the installed game carries less and every track is downloaded once and cached on
the device after that.

1. In the Supabase dashboard, open **Storage** and create a bucket named
   **`game-audio`**, marked **Public**.
2. Upload every track to it with the same file names the app asks for:
   `music_song.m4a`, `music_afrobeat.m4a`, `music_uploaded_track.m4a`, and so
   on — one file for each arrangement's `resourceNames` in
   `SIGIL Catch/GameRules.swift`. Keep the `.m4a` extension.
   A song with any other name also plays: anything sent off the songs page is
   filed as `music_<name>`, the game lists the bucket, and the newest three on
   the device are decoded as complete songs.
3. No policy needs writing for public read. The app sends the project's anon key
   with each request.
4. Once the files are up, tell me and I'll drop the matching files from the app
   bundle so the install itself gets lighter. The tracks keep playing: each is
   downloaded on the first launch that has a connection, and every launch after
   plays the copy already on the device.

A track that is not on the device and cannot be downloaded is left out of the
selection rather than holding the game up, so a run never waits on the network.

## 5. Send a song

The page for sending a song is its own link, on this project and not on the app's
site: it is kept in the public `songs` bucket, and only the project's service key
writes it. `uploader/index.html` is published by the **Publish songs page**
workflow, which prints the link, and the page asks for nothing: it is wired to
this project and picks up any audio file. The app's site carries the game and the
privacy policy only, and nothing about the page is in the app.

## What is stored, and for how long

- `recommendation_events`: one short-lived row per event, with a pseudonymous
  installation token and a coarse region code. Default retention is **30 days**;
  schedule `select public.purge_old_recommendation_events();` daily.
- `region_installations`: one row per distinct install per region, so the fifth
  contribution makes a region count and a single player replaying many rounds
  does not.
- `recommendation_tallies`: positive, negative and exposure counters. Exposure
  never counts as approval. A run reaching a milestone with a track playing
  counts once as a positive for that track; a missed tile, a score and a death
  never count.

## What is never sent

The device model, a score, a run's failure reason, a missed tile, a revive or any
ad interaction or ad revenue. Turning **Personalized music** off in Settings stops
requests and clears what the device learned.
