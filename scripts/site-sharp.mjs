#!/usr/bin/env node
// Looks whether every picture of the website has enough pixels for its place, on phones with three pixels for each
// point and on tablets and Macs with two. It opens the page without a window, scrolls through it, and takes the
// largest size at which each picture is drawn, movement included.
//   node scripts/site-sharp.mjs                     website/ of this checkout
//   node scripts/site-sharp.mjs https://nua.akalstack.com
//   ALL=1 lists every picture, not only the smallest ratio. ONLY=390 takes one width.
// Needs our Chromium or Chrome. CHROME names another one.
import { execFileSync, spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs'
import { createServer } from 'node:http'
import { tmpdir } from 'node:os'
import { extname, join, normalize } from 'node:path'

const folder = new URL('../website/', import.meta.url).pathname
const app = [
  process.env.CHROME,
  execFileSync(new URL('chromium/root.sh', import.meta.url).pathname).toString().trim() + '/src/out/arm64/Chromium.app/Contents/MacOS/Chromium',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
].find((file) => file && existsSync(file))
if (!app) { console.log('NOT LOOKED AT, because no Chromium was found. CHROME=<program> names one.'); process.exit(3) }

// Width, height, pixels for each point.
const SCREENS = [
  [320, 568, 3], [360, 800, 3], [375, 812, 3], [390, 844, 3], [402, 874, 3], [412, 915, 2.625], [414, 896, 2], [430, 932, 3], [440, 956, 3],
  [700, 900, 3], [844, 390, 3], [932, 430, 3],
  [768, 1024, 2], [834, 1194, 2], [1024, 1366, 2], [1180, 820, 2], [1440, 900, 2], [1920, 1080, 2],
].filter(([width]) => !process.env.ONLY || process.env.ONLY.split(',').includes(String(width)))

let at = process.argv[2], server
if (!at) {
  const kinds = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.jpg': 'image/jpeg', '.woff2': 'font/woff2' }
  server = createServer((ask, answer) => {
    let file = join(folder, normalize(decodeURIComponent(ask.url.split('?')[0])))
    if (file.endsWith('/')) file += 'index.html'
    if (!file.startsWith(folder) || !existsSync(file) || !statSync(file).isFile()) return answer.writeHead(404).end()
    answer.writeHead(200, { 'content-type': kinds[extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file))
  })
  await new Promise((done) => server.listen(0, '127.0.0.1', done))
  at = `http://127.0.0.1:${server.address().port}/`
}

/** A browser of its own. All pages of one wait for the same graphics process, so several browsers are much quicker. */
async function open() {
  const home = mkdtempSync(join(tmpdir(), 'nua-site-'))
  const browser = spawn(app, ['--headless=new', '--use-mock-keychain', '--no-first-run', '--remote-debugging-port=0', `--user-data-dir=${home}`, '--hide-scrollbars', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })
  const close = async () => {
    const gone = new Promise((done) => browser.once('exit', done)); browser.kill(); await gone
    rmSync(home, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
  }
  const door = await new Promise((done) => {
    let said = ''
    browser.stderr.on('data', (part) => { said += part; const found = /ws:\S+/.exec(said); if (found) done(new URL(found[0]).host) })
  })
  return { door, close }
}

/** A page of its own, so nothing is loaded already. */
async function page(door) {
  const made = await (await fetch(`http://${door}/json/new?about:blank`, { method: 'PUT' })).json()
  const line = new WebSocket(made.webSocketDebuggerUrl)
  await new Promise((done) => { line.onopen = done })
  let count = 0, bytes = 0
  const waiting = new Map(), loaded = new Map(), kinds = new Map()
  line.onmessage = ({ data }) => {
    const said = JSON.parse(data)
    if (said.id) { waiting.get(said.id)?.(said.result ?? said.error); waiting.delete(said.id) }
    if (said.method === 'Network.responseReceived') kinds.set(said.params.requestId, said.params.response.url)
    if (said.method === 'Network.loadingFinished') { bytes += said.params.encodedDataLength; loaded.set(kinds.get(said.params.requestId), said.params.encodedDataLength) }
  }
  const send = (method, params = {}) => new Promise((done) => { waiting.set(++count, done); line.send(JSON.stringify({ id: count, method, params })) })
  const run = async (code) => (await send('Runtime.evaluate', { expression: code, awaitPromise: true, returnByValue: true })).result?.value
  return { send, run, loaded, bytes: () => bytes, close: () => { line.close(); return fetch(`http://${door}/json/close/${made.id}`) } }
}

// Runs in the page. The size in the layout times every scale around it. A turn does not count as larger.
const LOOK = `(async () => {
  const seen = new Map(), frame = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)))
  const look = () => {
    for (const image of document.images) {
      if (image.currentSrc.endsWith('.svg')) continue
      const box = image.getBoundingClientRect()
      if (!box.width || box.bottom < 0 || box.top > innerHeight) continue
      let scale = 1
      for (let part = image; part; part = part.parentElement) {
        const turned = getComputedStyle(part).transform
        if (turned !== 'none') { const m = new DOMMatrix(turned); scale *= Math.sqrt(Math.abs(m.a * m.d - m.b * m.c)) }
      }
      const width = image.clientWidth * scale, height = image.clientHeight * scale, old = seen.get(image)
      if (!old || width > old.width) seen.set(image, { width, height })
    }
  }
  const end = document.documentElement.scrollHeight - innerHeight, step = innerHeight / 5
  for (let y = 0; y < end + step; y += step) { scrollTo({ top: y, behavior: 'instant' }); await frame(); look() }
  await Promise.all([...document.images].map((image) => image.decode().catch(() => {})))
  scrollTo({ top: 0, behavior: 'instant' }); await frame()
  const found = []
  for (const [image, drawn] of seen) {
    const file = new Image(); file.src = image.currentSrc; await file.decode().catch(() => {})
    const source = [...image.parentElement.querySelectorAll('source')].find((one) => matchMedia(one.media).matches) ?? image
    const widths = (source.srcset || '').split(',').map((one) => parseInt(one.trim().split(' ')[1]) || 0)
    // What object-fit: cover leaves out is drawn larger than the frame.
    const fit = Math.max(drawn.width / file.naturalWidth, drawn.height / file.naturalHeight)
    found.push({ name: image.currentSrc.split('/').pop(), width: drawn.width, pixels: file.naturalWidth, need: fit * file.naturalWidth * devicePixelRatio, isLargest: file.naturalWidth >= Math.max(...widths), broken: !file.naturalWidth })
  }
  return { found, wide: document.documentElement.scrollWidth > innerWidth }
})()`

const nap = (time) => new Promise((done) => setTimeout(done, time))
let failed = 0
async function look(door, [width, height, sharp], look) {
  const tab = await page(door), lines = []
  await tab.send('Page.enable'); await tab.send('Network.enable'); await tab.send('Network.clearBrowserCache')
  await tab.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: sharp, mobile: width < 1000 })
  await tab.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: look }] })
  await tab.send('Page.navigate', { url: at })
  for (let tries = 0; tries < 100 && !(await tab.run('document.readyState === "complete" && document.images.length > 0')); tries++) await nap(100)
  await nap(300)
  const first = tab.bytes(), { found, wide } = await tab.run(LOOK)
  let smallest = Infinity
  for (const one of found) {
    const ratio = one.pixels / one.need
    smallest = Math.min(smallest, ratio)
    // A phone has to get every pixel it can show. On a wide screen a close look may need more than the largest file has.
    const isBad = one.broken || (ratio < 0.999 && (width < 760 || !one.isLargest))
    if (isBad) failed++
    if (isBad || process.env.ALL) lines.push(`  ${isBad ? 'TOO SMALL' : 'ok       '} ${one.name.padEnd(36)} drawn ${one.width.toFixed(0).padStart(5)} wide, needs ${Math.ceil(one.need).toString().padStart(4)}, has ${one.pixels}  ${ratio.toFixed(2)}`)
  }
  if (wide) { failed++; lines.push('  TOO WIDE: the page scrolls sideways') }
  if (!found.length) { failed++; lines.push('  NO PICTURES were seen') }
  const size = (bytes) => `${Math.round(bytes / 1024)} KB`
  console.log([`${width} x ${height} at ${sharp}x, ${look}: ${found.length} pictures, smallest ratio ${smallest.toFixed(2)}, loads ${size(first)} at once and ${size(tab.bytes())} in all`, ...lines].join('\n'))
  await tab.close()
}
const jobs = SCREENS.flatMap((screen) => ['light', 'dark'].map((one) => [screen, one]))
try {
  await Promise.all(Array.from({ length: Math.min(4, jobs.length) }, async () => {
    const browser = await open()
    try { for (let job; (job = jobs.shift());) await look(browser.door, ...job) } finally { await browser.close() }
  }))
} finally {
  server?.close()
}
if (failed) { console.log(`${failed} too small. New pictures: scripts/site-pictures.sh, and "sizes" in index.html has to be the width at which a picture is shown.`); process.exit(1) }
console.log('ok: every picture of the website has the pixels for its place')
