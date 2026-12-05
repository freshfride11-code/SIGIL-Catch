-- The songs page sends a song or a look straight from the phone, so the
-- public bucket takes those writes from the anon key the page holds. A name is
-- limited to what the game reads, so the page cannot be used to fill the
-- bucket with anything else; a file that does not match is refused.
--
-- Run once in Supabase: SQL Editor > New query > paste this > Run.

-- The page lists what is already in the bucket, so the public key may read
-- the names only.
drop policy if exists "Songs page list" on storage.objects;
create policy "Songs page list"
  on storage.objects for select to anon
  using (bucket_id = 'game-audio' and (name like 'music\_%' or name like 'themes/%'));

-- A song, a look's art, or the list that names the looks.
drop policy if exists "Songs page upload" on storage.objects;
create policy "Songs page upload"
  on storage.objects for insert to anon
  with check (bucket_id = 'game-audio' and (
    name like 'music\_%'
    or name like 'themes/%'
  ));

-- A song or a look that is sent again replaces the one already there.
drop policy if exists "Songs page replace" on storage.objects;
create policy "Songs page replace"
  on storage.objects for update to anon
  using (bucket_id = 'game-audio' and (
    name like 'music\_%'
    or name like 'themes/%'
  ))
  with check (bucket_id = 'game-audio' and (
    name like 'music\_%'
    or name like 'themes/%'
  ));
