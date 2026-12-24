const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { test } = require('node:test')
const vm = require('node:vm')

// The GL JS page's offline packs (maplibre/page/munim-maplibre/js/offline.js)
// against a store and a server made up here.
const source = fs.readFileSync(
  path.join(__dirname, '../maplibre/page/munim-maplibre/js/offline.js'),
  'utf8'
)

const HOST = 'https://tiles.example.com'

function page({ style, kept = [], fail = () => false }) {
  const stored = new Map()
  const packs = new Map(kept.map((p) => [p.id, p]))
  const events = []
  const answer = (body, status = 200) => ({
    ok: status === 200,
    status,
    json: async () => body,
    arrayBuffer: async () => new ArrayBuffer(4),
  })
  const fetch = async (target) => {
    const url = new URL(target, 'https://page/')
    const q = Object.fromEntries(url.searchParams)
    switch (url.pathname) {
      case '/offline/list':
        return answer([...packs.values()])
      case '/offline/put':
        packs.set(q.id, JSON.parse(q.json))
        return answer(null)
      case '/offline/store':
        if (fail(q.url)) return answer(null, 403)
        stored.set(q.url, q.pack)
        return answer({ bytes: 10 })
      case '/offline/get':
        return answer(q.url.endsWith('style.json') ? style : style.tileJson)
      case '/offline/delete':
        packs.delete(q.id)
        for (const [u, p] of stored) if (p === q.id) stored.delete(u)
        return answer(null)
      default:
        return answer(null, 404)
    }
  }
  const M = {
    methods: {},
    method: (name, fn) => (M.methods[name] = fn),
    num: (v, d) => (typeof v === 'number' && isFinite(v) ? v : d),
    toRad: (d) => (d * Math.PI) / 180,
    styleLoaded: () => false,
    resolveStyle: () => ({ style: `${HOST}/style.json` }),
    providerEvent: (name, data) => events.push({ ...data, name }),
  }
  const window = { munimMapLibre: M, devicePixelRatio: 2 }
  vm.runInNewContext(source, { window, fetch, URLSearchParams, setTimeout })
  const settled = async () => {
    for (let i = 0; i < 200; i++) {
      await new Promise((resolve) => setTimeout(resolve, 5))
      const list = await M.methods.offlineListPacks()
      if (list.every((p) => p.state !== 'active')) return list
    }
    throw new Error('still downloading')
  }
  return { M, stored, packs, events, settled }
}

const STYLE = {
  sprite: `${HOST}/sprite?v=1`,
  glyphs: `${HOST}/fonts/{fontstack}/{range}.pbf`,
  tileJson: {
    tiles: [`${HOST}/a/{z}/{x}/{y}.pbf`, `${HOST}/b/{z}/{x}/{y}.pbf`],
    maxzoom: 12,
  },
  sources: {
    streets: { type: 'vector', url: `${HOST}/tiles.json` },
    photo: {
      type: 'raster',
      tiles: [`${HOST}/r/{z}/{x}/{y}{ratio}.jpg`],
      tileSize: 256,
      scheme: 'tms',
    },
  },
  layers: [
    {
      type: 'symbol',
      layout: {
        'text-field': '{name}',
        'text-font': [
          'case',
          ['get', 'big'],
          ['literal', ['Noto Sans Bold']],
          ['literal', ['Noto Sans Regular']],
        ],
      },
    },
  ],
}
// Inside one tile at every zoom used here: z12 1050/1522.
const LOOP = { west: -87.68, south: 41.87, east: -87.65, north: 41.89 }

test('a pack has the style, TileJSON, sprites, glyphs and tiles of a region', async () => {
  const { M, stored, events, settled } = page({ style: STYLE })
  await M.methods.offlineCreatePack({
    name: 'Loop',
    bounds: LOOP,
    minZoom: 11,
    maxZoom: 14,
  })
  const [pack] = await settled()
  assert.equal(pack.state, 'complete')
  assert.equal(pack.isComplete, true)
  assert.equal(pack.completedResources, pack.expectedResources)
  assert.equal(pack.completedResources, stored.size)
  const urls = [...stored.keys()]
  assert.ok(urls.includes(`${HOST}/style.json`))
  assert.ok(urls.includes(`${HOST}/tiles.json`))
  assert.ok(urls.includes(`${HOST}/sprite@2x.png?v=1`))
  assert.ok(urls.includes(`${HOST}/sprite@2x.json?v=1`))
  assert.ok(urls.includes(`${HOST}/fonts/Noto Sans Bold/0-255.pbf`))
  assert.ok(urls.includes(`${HOST}/fonts/Noto Sans Regular/0-255.pbf`))
  // Chinese, Japanese and Korean are drawn with the device's fonts.
  assert.ok(!urls.some((u) => u.includes('/19968-20223.pbf')))
  // Vector tiles stop at the source's own deepest zoom; the host alternates.
  const vector = urls.filter((u) => /\/[ab]\//.test(u))
  assert.deepEqual([...new Set(vector.map((u) => +u.split('/')[4]))], [11, 12])
  assert.ok(vector.includes(`${HOST}/a/12/1050/1522.pbf`))
  // 256-point raster tiles are asked for one zoom deeper, rows from the south.
  const raster = urls.filter((u) => u.includes('/r/'))
  assert.deepEqual(
    [...new Set(raster.map((u) => +u.split('/')[4]))],
    [12, 13, 14, 15]
  )
  assert.ok(raster.includes(`${HOST}/r/12/1050/${4095 - 1522}@2x.jpg`))
  assert.equal(events.at(-1).name, 'offlineProgress')
})

test('requests go through the store only while there are packs', async () => {
  const { M } = page({ style: STYLE })
  assert.equal(M.offlineUrl(`${HOST}/x`), `${HOST}/x`)
  await M.methods.offlineCreatePack({ bounds: LOOP, minZoom: 1, maxZoom: 1 })
  assert.equal(M.offlineUrl(`${HOST}/x`), `munim-offline://${HOST}/x`)
  assert.equal(M.offlineUrl('data:image/png;base64,'), 'data:image/png;base64,')
})

test('a region can be a polygon: only the tiles it touches', async () => {
  const count = async (region) => {
    const { M, stored, settled } = page({ style: STYLE })
    await M.methods.offlineCreatePack({ ...region, minZoom: 13, maxZoom: 13 })
    await settled()
    return [...stored.keys()].filter((u) => u.includes('/r/')).length
  }
  const box = { west: -88, south: 41.5, east: -87.5, north: 42 }
  const triangle = [
    [-88, 41.5],
    [-87.5, 41.5],
    [-88, 42],
    [-88, 41.5],
  ]
  const all = await count({ bounds: box })
  const half = await count({
    geometry: { type: 'Polygon', coordinates: [triangle] },
  })
  assert.ok(half > all * 0.45 && half < all * 0.62, `${half} of ${all}`)
})

test('a refused file ends the download as an error that can be resumed', async () => {
  let refused = true
  const { M, events, settled } = page({
    style: STYLE,
    fail: (url) => refused && url.includes('/b/'),
  })
  const { id } = await M.methods.offlineCreatePack({
    bounds: { west: -88, south: 41.5, east: -87.5, north: 42 },
    minZoom: 12,
    maxZoom: 12,
  })
  assert.equal((await settled())[0].state, 'inactive')
  assert.ok(events.some((e) => e.name === 'offlineError' && e.id === id))
  refused = false
  await M.methods.offlineResumePack({ id })
  assert.equal((await settled())[0].state, 'complete')
  await M.methods.offlineDeletePack({ id })
  assert.equal((await M.methods.offlineListPacks()).length, 0)
  await assert.rejects(M.methods.offlineResumePack({ id }), /Unknown pack/)
})

test('a pack cut off when the app ended can be resumed', async () => {
  const kept = { id: 'abc', name: 'Old', state: 'active', bounds: LOOP }
  const { M } = page({ style: STYLE, kept: [kept] })
  const [pack] = await M.methods.offlineListPacks()
  assert.equal(pack.state, 'inactive')
})

test("OpenStreetMap's tile server is not used for packs", async () => {
  const osm = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
  const { M, events, settled } = page({
    style: { sources: { osm: { type: 'raster', tiles: [osm] } }, layers: [] },
  })
  await M.methods.offlineCreatePack({ bounds: LOOP, minZoom: 1, maxZoom: 3 })
  assert.equal((await settled())[0].state, 'inactive')
  assert.match(
    events.find((e) => e.name === 'offlineError').message,
    /bulk downloads/
  )
})
