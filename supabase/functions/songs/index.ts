// The songs page: its own link, on the game's server, where a song is sent to
// the game. It is not part of the app or the app's site, and nothing about it
// is in the app.
//
// The page is served here rather than from a Storage bucket, which hands HTML
// back as plain text: a browser then shows the markup instead of the page. The
// project's keys are filled in as it is served, so the page asks for nothing.

const page = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#1e0c3a">
<title>Ballaster — send a song</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  body {
    margin: 0; min-height: 100vh; padding: 26px 18px 56px;
    background: radial-gradient(circle at 20% 0%, #34145c 0%, #1e0c3a 42%, #130828 100%);
    color: #f4ecff; font: 17px/1.55 -apple-system, system-ui, sans-serif;
  }
  main { max-width: 520px; margin: 0 auto; }
  h1 {
    margin: 0 0 8px; font-size: 34px; letter-spacing: 2.5px; color: #ffd633;
    text-shadow: 0 3px 0 #7a4a00, 0 0 22px rgba(255, 214, 51, .35);
  }
  p.lead { margin: 0 0 24px; color: #bda9de; font-size: 16px; }
  h2 {
    margin: 34px 0 12px; font-size: 14px; letter-spacing: 1.8px;
    color: #a5f04a; text-transform: uppercase;
  }
  .pick {
    display: block; padding: 26px 18px; text-align: center; border-radius: 22px;
    border: 2px dashed #8b5fd8; background: linear-gradient(180deg, #33194f, #2a1545);
    color: #e6dafb; font-weight: 600; font-size: 17px;
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .06);
  }
  .pick:active { background: #3c1e5c; }
  .pick input { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0; }
  button {
    display: block; margin-top: 14px; width: 100%; padding: 18px 20px;
    border: 0; border-radius: 999px; font: inherit; font-weight: 800; letter-spacing: 1.2px;
    background: #a5f04a; color: #170a2b;
    box-shadow: 0 5px 0 #4c8a14, 0 10px 24px rgba(165, 240, 74, .18);
  }
  button:active { transform: translateY(3px); box-shadow: 0 2px 0 #4c8a14; }
  button:disabled { opacity: .45; box-shadow: none; }
  button.ghost {
    background: #3a2160; color: #ded2f5; box-shadow: 0 5px 0 #22103c;
    font-weight: 600; letter-spacing: .6px;
  }
  .status { margin-top: 16px; font-size: 15px; min-height: 1.6em; color: #b9a8d8; }
  .status.ok { color: #a5f04a; }
  .status.bad { color: #ff8080; }
  ul { list-style: none; margin: 0; padding: 0; }
  li {
    display: flex; justify-content: space-between; align-items: baseline; gap: 14px;
    padding: 13px 2px; border-bottom: 1px solid #34204f; font-size: 15px;
  }
  li strong { font-weight: 600; word-break: break-all; }
  li span { color: #8f7bab; white-space: nowrap; font-size: 13px; }
  .note { margin-top: 30px; font-size: 13px; line-height: 1.6; color: #9d8aba; }
  code { background: #241338; padding: 1px 5px; border-radius: 4px; font-size: 12px; }
</style>
</head>
<body>
<main>
  <h1>BALLASTERS</h1>
  <p class="lead">Send a song to the game. It is kept on the game's own server and plays on your next run.</p>

  <label class="pick">
    <span id="choose">Tap to choose a song</span>
    <input id="file" type="file" multiple>
  </label>
  <button id="upload" disabled>Send to the game</button>
  <div class="status" id="status">Ready</div>

  <h2>Songs in the game</h2>
  <ul id="tracks"><li><strong>Loading…</strong></li></ul>
  <button class="ghost" id="refresh">Refresh</button>

  <p class="note">
    Any audio file works: mp3, m4a, wav, aiff, aif, caf, mp4 or aac.
    It is filed as <code>music_&lt;name&gt;</code>, so <code>Neon Drive.mp3</code> becomes
    <code>music_neon_drive.mp3</code>, and the game plays it as one whole song.
  </p>
</main>
<script>
// This page is the game's own server, so it needs nothing entered: the project
// and its public key are filled in as the page is served.
const URL = '__PROJECT_URL__';
const KEY = '__PROJECT_KEY__';
const BUCKET = 'game-audio';

const tracks = document.getElementById('tracks');
const status = document.getElementById('status');
const files = document.getElementById('file');
const upload = document.getElementById('upload');

function setStatus(text, ok) {
  status.textContent = text;
  status.className = 'status ' + (ok ? 'ok' : 'bad');
}

function size(bytes) {
  if (!bytes) return '';
  return bytes > 1048576 ? (bytes / 1048576).toFixed(1) + ' MB' : Math.round(bytes / 1024) + ' KB';
}

function headers(extra) {
  const all = { apikey: KEY, Authorization: 'Bearer ' + KEY };
  for (const name in extra) all[name] = extra[name];
  return all;
}

async function refresh() {
  const response = await fetch(URL + '/storage/v1/object/list/' + BUCKET, {
    method: 'POST',
    headers: headers({ 'Content-Type': 'application/json' }),
    body: JSON.stringify({ prefix: '', limit: 100, sortBy: { column: 'name', order: 'asc' } })
  }).catch(() => null);
  if (!response || !response.ok) {
    tracks.innerHTML = '<li><strong>The game could not be reached — check the connection</strong></li>';
    return;
  }
  const items = (await response.json()).filter(item =>
    item.name && item.name.startsWith('music_') && !item.name.endsWith('/')
  );
  tracks.innerHTML = items.length
    ? items.map(item => '<li><strong>' + item.name.replace(/[<>&]/g, '') + '</strong>' +
        '<span>' + size(item.metadata && item.metadata.size) + '</span></li>').join('')
    : '<li><strong>No songs yet — yours would be the first</strong></li>';
}

// Every audio file the game plays. The name it arrives under does not matter:
// it is filed under the name the game looks for.
const AUDIO = ['mp3', 'm4a', 'wav', 'aiff', 'aif', 'caf', 'mp4', 'aac'];

function placed(name) {
  const suffix = AUDIO.find(ext => name.toLowerCase().endsWith('.' + ext));
  if (!suffix) return null;
  const base = name.slice(0, -(suffix.length + 1))
    .toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');
  return base ? 'music_' + base + '.' + suffix : null;
}

function type(name) {
  if (name.endsWith('.mp3')) return 'audio/mpeg';
  if (name.endsWith('.aac')) return 'audio/aac';
  if (name.endsWith('.wav')) return 'audio/wav';
  if (name.endsWith('.aiff') || name.endsWith('.aif')) return 'audio/aiff';
  if (name.endsWith('.caf')) return 'audio/x-caf';
  return 'audio/mp4';
}

files.onchange = () => {
  const names = Array.from(files.files).map(file => file.name);
  upload.disabled = names.length === 0;
  document.getElementById('choose').textContent = names.length
    ? names.join(', ') + ' — tap Send'
    : 'Tap to choose a song';
  setStatus(names.length ? names.length + ' song(s) chosen' : 'No song chosen', names.length > 0);
};

upload.onclick = async () => {
  const chosen = Array.from(files.files);
  let sent = 0;
  for (const file of chosen) {
    const name = placed(file.name);
    if (!name) {
      setStatus(file.name + ' is not an audio file — pick an mp3, m4a, wav, aiff, caf, mp4 or aac', false);
      continue;
    }
    setStatus('Sending ' + file.name + '…', true);
    // The file is read off the phone first, so a file the picker handed over
    // but cannot open says so, rather than the send failing as "no answer".
    let bytes;
    try {
      bytes = await file.arrayBuffer();
    } catch (error) {
      setStatus('Could not read ' + file.name + ' on the phone: ' + error.message, false);
      continue;
    }
    let response = null;
    try {
      response = await fetch(URL + '/storage/v1/object/' + BUCKET + '/' + encodeURI(name), {
        method: 'POST',
        headers: headers({ 'x-upsert': 'true', 'Content-Type': type(file.name) }),
        body: bytes
      });
    } catch (error) {
      setStatus('Could not reach the game server: ' + error.message, false);
      continue;
    }
    if (response.ok) {
      sent += 1;
    } else {
      // What the server answered, so a refusal says why rather than "refused".
      const answer = await response.text().catch(() => '');
      setStatus(
        'Could not send ' + file.name + ' (' + response.status + ')' +
        (answer ? ': ' + answer.slice(0, 200) : ''),
        false
      );
    }
  }
  files.value = '';
  upload.disabled = true;
  document.getElementById('choose').textContent = 'Tap to choose a song';
  setStatus(
    sent ? sent + ' song(s) sent. The game plays them from your next run.' : 'Nothing was sent',
    sent > 0
  );
  refresh();
};

document.getElementById('refresh').onclick = refresh;
refresh();
</script>
</body>
</html>
`;

Deno.serve(() => {
  // The project and its public key are part of the server, so the page is
  // wired to them without asking for anything.
  const html = page
    .replaceAll("__PROJECT_URL__", (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/+$/, ""))
    .replaceAll("__PROJECT_KEY__", Deno.env.get("SUPABASE_ANON_KEY") ?? "");
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
    },
  });
});
