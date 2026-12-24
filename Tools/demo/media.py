"""The pages with sound of the local server: made-up songs, a film, a live stream, a call, and a page that tries every codec.

A click anywhere begins. /media/song has a cover and tracks, /media/plain is a sound without a word about it, /media/film a
film, /media/aside a small film beside a text, /media/live a stream without an end, /media/call a call without anybody in it.
"""
import os
import re

FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "media")
TYPES = {"mp4": "video/mp4", "m4s": "video/iso.segment", "m3u8": "application/vnd.apple.mpegurl", "aac": "audio/aac", "m4a": "audio/mp4"}
START = """<!doctype html><meta charset=utf-8><title>%s</title><style>
:root { color-scheme: light dark } body { font: 16px/1.6 -apple-system; margin: 0; padding: 40px; min-height: 80vh }
video { width: 100%%; max-width: 960px; background: #000; border-radius: 12px }</style><h1>%s</h1><output id=o></output>
"""
COVER = """const cover = (a, b) => { const c = document.createElement('canvas'); c.width = c.height = 256; const g = c.getContext('2d');
  const f = g.createLinearGradient(0, 0, 0, 256); f.addColorStop(0, a); f.addColorStop(1, b); g.fillStyle = f; g.fillRect(0, 0, 256, 256);
  g.fillStyle = '#ffe2b8'; g.beginPath(); g.arc(178, 74, 30, 0, 7); g.fill(); return c.toDataURL() };
const session = navigator.mediaSession, on = (name, run) => session.setActionHandler(name, run);
"""
PAGES = {
    "song": START % ("Night Swim Radio", "Night Swim Radio") + "<audio id=a loop src='/media/song-he.m4a'></audio><script>" + COVER + """
const songs = [['Low Tide, Late Light', '#f08a5d', '#40205c'], ['Harbour Lamps', '#c9fff0', '#0c5c55']]; let now = 0;
const show = () => { const [title, one, two] = songs[now]; o.value = title;
  session.metadata = new MediaMetadata({ title, artist: 'Mira Santoso', artwork: [{ src: cover(one, two), sizes: '256x256', type: 'image/png' }] }) };
on('nexttrack', () => { now = 1 - now; a.currentTime = 0; a.play(); show() }); on('previoustrack', () => { now = 1 - now; a.currentTime = 0; a.play(); show() });
onclick = () => { show(); a.play() }</script>""",
    "plain": START % ("A plain sound", "A plain sound") + "<audio id=a loop src='/media/song.aac'></audio><script>onclick = () => a.play()</script>",
    "film": START % ("Dawn patrol", "Dawn patrol") + "<video id=v loop playsinline src='/media/film.mp4'></video><script>onclick = () => v.play()</script>",
    "silent": START % ("A silent film", "A silent film") + "<video id=v loop muted playsinline src='/media/film.mp4'></video><script>onclick = () => v.play()</script>",
    "aside": START % ("A text", "A text") + "<video id=v loop playsinline style='float:right;width:300px' src='/media/film.mp4'></video><p>The tide comes twice a day.</p>"
             "<script>onclick = () => v.play()</script>",
    "live": START % ("Harbour live", "Harbour live") + "<video id=v playsinline></video><script>" + """
onclick = async () => { const m = new MediaSource(); v.src = URL.createObjectURL(m); await new Promise(done => m.onsourceopen = done);
  const b = m.addSourceBuffer('video/mp4; codecs="avc1.42E01E, mp4a.40.2"'), get = async name => (await fetch('/media/' + name)).arrayBuffer();
  const add = async name => { b.appendBuffer(await get(name)); await new Promise(done => b.onupdateend = done) };
  b.mode = 'sequence'; await add('film-start.mp4'); m.duration = Infinity;
  for (const n of [1, 2, 3]) await add(`film-${n}.m4s`); v.play();
  for (let n = 4; m.readyState == 'open'; n++) { await new Promise(done => setTimeout(done, 3000)); await add(`film-${n % 6 + 1}.m4s`) } }</script>""",
    "call": START % ("Weekly planning", "Weekly planning") + "<video id=v playsinline></video><script>" + COVER + """
let mic = true, cam = true; const say = () => { o.value = `microphone ${mic ? 'on' : 'off'}, camera ${cam ? 'on' : 'off'}`; session.setMicrophoneActive(mic); session.setCameraActive(cam) };
onclick = () => { const c = document.createElement('canvas'); c.width = 640; c.height = 360; const g = c.getContext('2d'); setInterval(() => { g.fillStyle = '#5c86cf'; g.fillRect(0, 0, 640, 360) }, 200);
  const x = new AudioContext(), t = x.createOscillator(), q = x.createGain(), d = x.createMediaStreamDestination(); q.gain.value = .02; t.connect(q).connect(d); t.start();
  v.srcObject = new MediaStream([...c.captureStream(5).getTracks(), ...d.stream.getTracks()]); v.play();
  session.metadata = new MediaMetadata({ title: 'Weekly planning', artist: '4 people' });
  on('togglemicrophone', () => { mic = !mic; say() }); on('togglecamera', () => { cam = !cam; say() });
  on('hangup', () => { v.srcObject.getTracks().forEach(one => one.stop()); v.srcObject = null; x.close(); ['togglemicrophone', 'togglecamera', 'hangup'].forEach(one => on(one, null)); session.metadata = null; o.value = 'left' }); say() }</script>""",
    "codecs": START % ("Codecs", "Codecs") + "<pre id=p></pre><script>" + r"""
const wait = ms => new Promise(done => setTimeout(done, ms)), found = {};
const say = (name, value) => { found[name] = value; p.textContent = Object.entries(found).map(([a, b]) => a + ': ' + b).join('\n') };
const bytes = async name => (await fetch('/media/' + name)).arrayBuffer();
const plays = async (name, set) => { const v = document.createElement('video'); v.muted = true; v.style.width = '200px'; document.body.append(v);
  try { await set(v); await v.play(); await wait(1500); say(name, `${v.currentTime > .5 ? 'plays' : 'stands still'}, picture ${v.webkitVideoDecodedByteCount > 0}, sound ${v.webkitAudioDecodedByteCount > 0}`);
    if (v.duration > 10 && v.duration < 1e6) { v.currentTime = v.duration - 6; await wait(1200); found[name] += v.currentTime > v.duration - 5.8 ? ', also after a jump' : ', NOT after a jump'; say(name, found[name]) } }
  catch (e) { say(name, 'FAILS ' + (v.error?.message || e)) } v.remove() };
const source = name => v => { v.src = '/media/' + name };
const decodes = async (name, file) => { try { const x = new OfflineAudioContext(2, 44100, 44100), b = await x.decodeAudioData(await bytes(file)), d = b.getChannelData(0);
  let loud = 0; for (let i = 0; i < d.length; i += 50) loud = Math.max(loud, Math.abs(d[i])); say(name, `${b.duration.toFixed(2)} s, ${b.numberOfChannels} channels, loudest ${loud.toFixed(3)}`) } catch (e) { say(name, 'FAILS ' + e) } };
const call = async () => { const c = document.createElement('canvas'); c.width = 640; c.height = 360; const g = c.getContext('2d'); let n = 0;
  const timer = setInterval(() => { g.fillStyle = `hsl(${n++ * 9} 70% 50%)`; g.fillRect(0, 0, 640, 360) }, 50), a = new RTCPeerConnection(), b = new RTCPeerConnection();
  a.onicecandidate = e => e.candidate && b.addIceCandidate(e.candidate); b.onicecandidate = e => e.candidate && a.addIceCandidate(e.candidate);
  const v = document.createElement('video'); v.muted = true; document.body.append(v); b.ontrack = e => { v.srcObject = e.streams[0]; v.play() };
  const stream = c.captureStream(20), sender = a.addTransceiver(stream.getTracks()[0], { streams: [stream] }), all = RTCRtpSender.getCapabilities('video').codecs, h264 = all.filter(one => one.mimeType === 'video/H264');
  if (!h264.length) return say('call with H.264', 'NOT offered');
  sender.setCodecPreferences(h264); await a.setLocalDescription(); await b.setRemoteDescription(a.localDescription); await b.setLocalDescription(); await a.setRemoteDescription(b.localDescription); await wait(4000);
  let out = 'nothing arrives'; const stats = [...(await b.getStats()).values()]; for (const one of stats) if (one.type === 'inbound-rtp' && one.framesDecoded) out = `${stats.find(x => x.id === one.codecId)?.mimeType}, ${one.framesDecoded} pictures, by ${one.decoderImplementation}`;
  for (const one of (await a.getStats()).values()) if (one.type === 'outbound-rtp') out += `, sent by ${one.encoderImplementation}`; say('call with H.264', out); clearInterval(timer); a.close(); b.close() };
const records = async type => { if (!MediaRecorder.isTypeSupported(type)) return say('records ' + type, 'says it cannot');
  const c = document.createElement('canvas'); c.width = 640; c.height = 360; const g = c.getContext('2d'), timer = setInterval(() => { g.fillStyle = `hsl(${Date.now() / 9 % 360} 70% 50%)`; g.fillRect(0, 0, 640, 360) }, 40);
  const x = new AudioContext(), t = x.createOscillator(), d = x.createMediaStreamDestination(); t.connect(d); t.start(); const parts = [];
  try { const r = new MediaRecorder(new MediaStream([...c.captureStream(25).getTracks(), ...d.stream.getTracks()]), { mimeType: type }); r.ondataavailable = e => parts.push(e.data); r.start(); await wait(2500);
    await new Promise(done => { r.onstop = done; r.stop() }); const all = new Blob(parts, { type }); say('records ' + type, all.size + ' bytes'); await plays('plays what it recorded, ' + type, v => { v.src = URL.createObjectURL(all) }) } catch (e) { say('records ' + type, 'FAILS ' + e) } clearInterval(timer); x.close() };
(async () => {
  const v = document.createElement('video'); for (const type of ['video/mp4; codecs="avc1.42E01E, mp4a.40.2"', 'video/mp4; codecs="avc1.640028"', 'audio/aac', 'audio/mp4; codecs="mp4a.40.5"', 'video/mp4; codecs="hvc1.1.6.L93.B0"', 'application/vnd.apple.mpegurl'])
    say('can play ' + type, v.canPlayType(type) || 'no');
  await plays('film.mp4', source('film.mp4')); await plays('song.aac', source('song.aac')); await plays('song-he.m4a', source('song-he.m4a')); await plays('film.m3u8', source('film.m3u8'));
  await plays('MediaSource', async v => { const m = new MediaSource(); v.src = URL.createObjectURL(m); await new Promise(done => m.onsourceopen = done); const b = m.addSourceBuffer('video/mp4; codecs="avc1.42E01E, mp4a.40.2"');
    for (const name of ['film-start.mp4', 'film-1.m4s', 'film-2.m4s', 'film-3.m4s', 'film-4.m4s', 'film-5.m4s', 'film-6.m4s']) { b.appendBuffer(await bytes(name)); await new Promise((done, no) => { b.onupdateend = done; b.onerror = () => no(m.readyState) }) } m.endOfStream() });
  await decodes('decodes song.aac', 'song.aac'); await decodes('decodes song-he.m4a', 'song-he.m4a'); await decodes('decodes film.mp4', 'film.mp4');
  await call(); await records('video/mp4;codecs=avc1.42E01E,mp4a.40.2'); await records('video/webm;codecs=vp8,opus');
  document.title = 'Codecs done';
})()</script>""",
}


def answer(handler, name):
    """Sends a page or one of the files, also a part of it, which a film asks for when somebody jumps in it."""
    if name in PAGES:
        return handler.send(PAGES[name])
    kind = TYPES.get(name.rpartition(".")[2])
    if not kind or not re.fullmatch(r"[a-z0-9.-]+", name) or not os.path.exists(os.path.join(FOLDER, name)):
        return handler.send_error(404)
    with open(os.path.join(FOLDER, name), "rb") as file:
        body = file.read()
    part = re.fullmatch(r"bytes=(\d+)-(\d*)", handler.headers.get("Range") or "")
    start, end = (int(part[1]), min(int(part[2] or len(body) - 1), len(body) - 1)) if part else (0, len(body) - 1)
    handler.send_response(206 if part else 200)
    handler.send_header("Content-Type", kind)
    handler.send_header("Accept-Ranges", "bytes")
    if part:
        handler.send_header("Content-Range", f"bytes {start}-{end}/{len(body)}")
    handler.send_header("Content-Length", str(end + 1 - start))
    handler.end_headers()
    try:
        handler.wfile.write(body[start:end + 1])
    except (BrokenPipeError, ConnectionResetError):
        pass
