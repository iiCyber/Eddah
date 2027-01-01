// Makes the still pictures of the lists: node tools/pictures/make.mjs <clone of talktofit-3d-exercises> [ids]
// The clone needs `npm install three esbuild`. Chromium comes from Playwright.
import { createRequire } from 'node:module'
import { createServer } from 'node:http'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { dirname, extname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url)), root = resolve(here, '../..')
const source = resolve(process.argv[2])
const out = resolve(process.env.OUT ?? join(root, 'Pictures'))
const { build } = createRequire(join(source, 'x.js'))('esbuild')
const { chromium } = createRequire(import.meta.url)('playwright')

const core = new Set(JSON.parse(await readFile(join(root, 'content/core-exercises.json'))).core)
const all = JSON.parse(await readFile(join(root, 'Data3D/catalog.json')))
const only = process.argv[3]?.split(',')
const exercises = only ? only.map((id) => all.find((e) => e.id === id)) : all

const { outputFiles } = await build({ entryPoints: [join(here, 'page.ts')], bundle: true, format: 'esm', write: false, target: 'esnext',
  nodePaths: [join(source, 'node_modules')], alias: { player: join(source, 'web/src/player') } })
const server = createServer(async (request, response) => {
  const path = decodeURIComponent(new URL(request.url, 'http://x').pathname)
  try {
    if (path === '/') return response.setHeader('content-type', 'text/html'), response.end('<canvas id="c" style="width:600px;height:600px"></canvas><script type="module" src="/page.js"></script>')
    if (path === '/page.js') return response.setHeader('content-type', 'text/javascript'), response.end(outputFiles[0].contents)
    const file = await readFile(join(root, 'Data3D', path.replace('/data', '')))
    response.setHeader('content-type', { '.jpg': 'image/jpeg', '.png': 'image/png', '.webp': 'image/webp' }[extname(path)] ?? 'application/octet-stream')
    response.end(file)
  } catch { response.statusCode = 404; response.end() }
}).listen(0)
await new Promise((done) => server.once('listening', done))

await mkdir(out, { recursive: true })
const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] })
const queue = [...exercises]
let bytes = 0
await Promise.all([0, 1, 2].map(async () => {
  const page = await browser.newPage({ deviceScaleFactor: 2 })
  page.on('pageerror', (e) => console.error(String(e)))
  await page.goto(`http://localhost:${server.address().port}/`)
  await page.waitForFunction('window.picture')
  for (let e; (e = queue.shift()); ) {
    // The exercises of the plans are also shown large.
    const { url, cut } = await page.evaluate((a) => window.picture(...a), [e.id, e.muscles.map((m) => m.share), core.has(e.id) ? 880 : 400])
    if (cut) console.log(`${e.id} does not fit`)
    const data = Buffer.from(url.split(',')[1], 'base64')
    bytes += data.length
    await writeFile(join(out, e.id + '.webp'), data)
  }
}))
await browser.close()
server.close()
console.log(`${exercises.length} pictures, ${Math.round(bytes / 1e5) / 10} MB`)
