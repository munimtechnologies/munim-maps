// Offline packs for GL JS, which has none of its own: the same commands and
// `offlineProgress` / `offlineError` events as MapLibre Native's. The page
// works out what a region needs (style, TileJSON, tiles, glyphs, sprites) and
// asks the app for each file; the app keeps them on disk, outside its caches
// (MapLibreWebOffline.swift / MapLibreWebOffline.kt, at `offline/…` of this
// page's origin). While there are packs, every request of the map goes to the
// app first, which answers from disk or, for what no pack has, from the
// network. A download runs while a GL JS map is on screen; `offlineResumePack`
// carries on, without loading again what is there.
/* global maplibregl */
;(function () {
  'use strict'
  const M = window.munimMapLibre

  const PROTOCOL = 'munim-offline'
  const PARALLEL = 6
  const TRIES = 3
  /** A pack this big is a mistake in the zooms, not a region. */
  const MAX_RESOURCES = 200000

  /** id -> pack record, as the app keeps it. */
  const packs = new Map()
  /** Packs being downloaded: id -> { cancelled }. */
  const running = new Map()

  // MARK: The app's store

  async function store(command, query) {
    const search = new URLSearchParams(query || {}).toString()
    const response = await fetch(`offline/${command}${search ? `?${search}` : ''}`)
    if (!response.ok) {
      const error = new Error(`HTTP ${response.status}`)
      error.status = response.status
      throw error
    }
    return response.json()
  }

  const loaded = store('list').then(
    (list) => {
      for (const pack of list) {
        // The app ended while it was downloading.
        if (pack.state === 'active') pack.state = 'inactive'
        packs.set(pack.id, pack)
      }
    },
    () => {} // No store (a test page): no packs.
  )
  /** Resolves when the packs are known: load.js waits for it, so the map's first requests can use them. */
  M.offlineReady = loaded

  const save = (pack) => store('put', { id: pack.id, json: JSON.stringify(pack) })

  /** What the app sees of a pack (`MapLibreOfflinePack`). */
  function describe(pack) {
    const { id, name, metadata, state, completedResources, expectedResources, completedTiles, completedBytes } = pack
    return { id, name, metadata, state, completedResources, expectedResources, completedTiles, completedBytes, isComplete: state === 'complete' }
  }

  // MARK: The map's requests

  if (window.maplibregl) {
    maplibregl.addProtocol(PROTOCOL, async (request, abort) => {
      const url = request.url.slice(PROTOCOL.length + 3)
      const response = await fetch(`offline/get?${new URLSearchParams({ url })}`, { headers: request.headers, signal: abort && abort.signal })
      if (!response.ok) {
        const error = new Error(`HTTP ${response.status} for ${url}`)
        error.status = response.status
        throw error
      }
      return { data: request.type === 'json' ? await response.json() : await response.arrayBuffer() }
    })
  }

  /** A request's URL through the app's store, while there are packs. */
  M.offlineUrl = (url) => (packs.size && /^https?:/i.test(url) ? `${PROTOCOL}://${url}` : url)

  // MARK: What a region needs

  const clampLat = (lat) => Math.max(-85.051128, Math.min(85.051128, lat))
  const tileX = (lng, z) => ((lng + 180) / 360) * 2 ** z
  const tileY = (lat, z) => {
    const s = Math.sin(M.toRad(clampLat(lat)))
    return (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * 2 ** z
  }

  /** The outer rings of a GeoJSON geometry, feature or collection. */
  function ringsOf(json) {
    if (!json) return []
    if (json.type === 'FeatureCollection') return json.features.flatMap(ringsOf)
    if (json.type === 'Feature') return ringsOf(json.geometry)
    if (json.type === 'GeometryCollection') return json.geometries.flatMap(ringsOf)
    if (json.type === 'Polygon') return [json.coordinates[0]]
    if (json.type === 'MultiPolygon') return json.coordinates.map((p) => p[0])
    if (json.type === 'Point') return [[json.coordinates]]
    if (json.type === 'LineString' || json.type === 'MultiPoint') return [json.coordinates]
    if (json.type === 'MultiLineString') return json.coordinates
    return []
  }

  function inside(ring, x, y) {
    let odd = false
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [xi, yi] = ring[i]
      const [xj, yj] = ring[j]
      if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) odd = !odd
    }
    return odd
  }

  /** Whether a segment meets the unit square at (x, y). */
  function meets([x1, y1], [x2, y2], x, y) {
    let t0 = 0
    let t1 = 1
    const dx = x2 - x1
    const dy = y2 - y1
    for (const [p, q] of [
      [-dx, x1 - x],
      [dx, x + 1 - x1],
      [-dy, y1 - y],
      [dy, y + 1 - y1],
    ]) {
      if (p === 0) {
        if (q < 0) return false
      } else if (p < 0) t0 = Math.max(t0, q / p)
      else t1 = Math.min(t1, q / p)
    }
    return t0 <= t1
  }

  /** The tiles at a zoom that a region touches, as `[x, y]`. */
  function* cover(region, z) {
    const n = 2 ** z
    if (region.bounds) {
      const { west, south, east, north } = region.bounds
      // Across the antimeridian: two stretches.
      const spans = west > east ? [[west, 180], [-180, east]] : [[west, east]]
      const y0 = Math.max(0, Math.floor(tileY(north, z)))
      const y1 = Math.min(n - 1, Math.floor(tileY(south, z)))
      const seen = new Set()
      for (const [w, e] of spans) {
        for (let x = Math.max(0, Math.floor(tileX(w, z))); x <= Math.min(n - 1, Math.floor(tileX(e, z))); x++) {
          if (seen.has(x)) continue
          seen.add(x)
          for (let y = y0; y <= y1; y++) yield [x, y]
        }
      }
      return
    }
    const seen = new Set()
    for (const ring of ringsOf(region.geometry)) {
      const points = ring.map(([lng, lat]) => [tileX(lng, z), tileY(lat, z)])
      const xs = points.map((p) => p[0])
      const ys = points.map((p) => p[1])
      const area = ring.length > 3 && xs[0] === xs[xs.length - 1] && ys[0] === ys[ys.length - 1]
      for (let x = Math.max(0, Math.floor(Math.min(...xs))); x <= Math.min(n - 1, Math.floor(Math.max(...xs))); x++) {
        for (let y = Math.max(0, Math.floor(Math.min(...ys))); y <= Math.min(n - 1, Math.floor(Math.max(...ys))); y++) {
          const key = x * n + y
          if (seen.has(key)) continue
          const touches =
            points.some(([px, py]) => Math.floor(px) === x && Math.floor(py) === y) ||
            (area && inside(points, x + 0.5, y + 0.5)) ||
            points.some((p, i) => i > 0 && meets(points[i - 1], p, x, y))
          if (!touches) continue
          seen.add(key)
          yield [x, y]
        }
      }
    }
  }

  function quadkey(x, y, z) {
    let key = ''
    for (let i = z; i > 0; i--) {
      const mask = 1 << (i - 1)
      key += (x & mask ? 1 : 0) + (y & mask ? 2 : 0)
    }
    return key
  }

  const MERCATOR = 20037508.342789244

  /** A tile's URL, exactly as GL JS writes it (`CanonicalTileID.url`): the store finds files by it. */
  function tileUrl(templates, x, y, z, scheme) {
    const size = (2 * MERCATOR) / 2 ** z
    const west = x * size - MERCATOR
    const south = MERCATOR - (y + 1) * size
    return templates[(x + y) % templates.length]
      .replace(/{prefix}/g, (x % 16).toString(16) + (y % 16).toString(16))
      .replace(/{z}/g, String(z))
      .replace(/{x}/g, String(x))
      .replace(/{y}/g, String(scheme === 'tms' ? 2 ** z - y - 1 : y))
      .replace(/{ratio}/g, pixelRatio() > 1 ? '@2x' : '')
      .replace(/{quadkey}/g, quadkey(x, y, z))
      .replace(/{bbox-epsg-3857}/g, [west, south, west + size, south + size].join(','))
  }

  const pixelRatio = () => (M.map && M.map.getPixelRatio ? M.map.getPixelRatio() : window.devicePixelRatio || 1)

  /** Every font stack a layer can ask for: arrays of names anywhere in `text-font`. */
  function fontStacks(style) {
    const stacks = new Set()
    const walk = (value) => {
      if (!Array.isArray(value) || !value.length) return
      if (value[0] === 'literal') return walk(value[1])
      const names = value.every((v) => typeof v === 'string')
      if (names && !['get', 'global-state', 'feature-state'].includes(value[0])) stacks.add(value.join(','))
      else value.forEach(walk)
    }
    for (const layer of style.layers || []) {
      if (layer.type !== 'symbol' || !layer.layout || layer.layout['text-field'] === undefined) continue
      const font = layer.layout['text-font']
      if (font && !Array.isArray(font) && font.stops) font.stops.forEach((s) => walk(s[1]))
      else walk(font || ['Open Sans Regular', 'Arial Unicode MS Regular'])
    }
    return [...stacks]
  }

  /** Scripts GL JS draws with the device's own fonts: their glyphs are not needed. */
  const ideographs = (range) => range >= 0x2e80 && range <= 0xd7ff

  function spriteUrls(sprite) {
    const list = typeof sprite === 'string' ? [sprite] : (sprite || []).map((s) => s.url)
    const ratio = pixelRatio() > 1 ? '@2x' : ''
    return list.flatMap((url) => {
      const at = url.indexOf('?')
      const [path, query] = at < 0 ? [url, ''] : [url.slice(0, at), url.slice(at)]
      return ['.json', '.png'].map((ext) => `${path}${ratio}${ext}${query}`)
    })
  }

  /** The files a pack needs, as `{ url, tile }`. Loads (and stores) the style and TileJSON to know. */
  async function resources(pack) {
    const list = []
    const seen = new Set()
    const add = (url, tile) => {
      if (!/^https?:/i.test(url) || seen.has(url)) return
      if (/^https:\/\/([a-c]\.)?tile\.openstreetmap\.org\//i.test(url)) {
        throw new Error("OpenStreetMap's own tile server does not allow bulk downloads; use another tile host")
      }
      seen.add(url)
      if (seen.size > MAX_RESOURCES) throw new Error(`more than ${MAX_RESOURCES} files; use a smaller region or a lower maxZoom`)
      list.push({ url, tile: !!tile })
    }
    const json = async (url) => {
      await store('store', { url, pack: pack.id })
      add(url)
      return (await fetch(`offline/get?${new URLSearchParams({ url })}`)).json()
    }
    let style
    if (pack.styleUrl) style = await json(pack.styleUrl)
    else {
      const current = M.resolveStyle().style
      style = typeof current === 'string' ? await json(current) : current
    }
    const sources = Object.assign({}, style.sources)
    // What the map added to its own style: `maplibre.sources`, terrain, hillshade.
    if (!pack.styleUrl && M.map && M.styleLoaded()) {
      for (const [id, source] of Object.entries(M.map.getStyle().sources || {})) if (!sources[id]) sources[id] = source
    }
    for (const url of spriteUrls(style.sprite)) add(url)
    if (style.glyphs) {
      for (const stack of fontStacks(style)) {
        for (let start = 0; start < 65536; start += 256) {
          if (!pack.includeIdeographs && ideographs(start)) continue
          add(style.glyphs.replace('{fontstack}', stack).replace('{range}', `${start}-${start + 255}`))
        }
      }
    }
    for (const source of Object.values(sources)) {
      if (source.type === 'geojson') {
        if (typeof source.data === 'string') add(source.data)
        continue
      }
      if (source.type === 'image') add(source.url)
      if (!['vector', 'raster', 'raster-dem'].includes(source.type)) continue
      const spec = source.url && !source.tiles ? Object.assign({}, await json(source.url), withoutUndefined(source)) : source
      const templates = spec.tiles || []
      if (!templates.length) continue
      // Raster tiles smaller than GL JS's 512 are asked for deeper.
      const deeper = source.type === 'vector' ? 0 : Math.log2(512 / M.num(spec.tileSize, 512))
      const pick = source.type === 'vector' ? Math.floor : Math.round
      const from = Math.max(M.num(spec.minzoom, 0), pick(pack.minZoom + deeper))
      const to = Math.min(M.num(spec.maxzoom, 22), pick(pack.maxZoom + deeper))
      // A region past the source's deepest zoom still needs that zoom.
      for (let z = Math.min(from, to); z <= to; z++) {
        for (const [x, y] of cover(pack, z)) add(tileUrl(templates, x, y, z, spec.scheme), true)
      }
    }
    return list
  }

  const withoutUndefined = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined))

  // MARK: Downloading

  let lastProgress = 0
  function progress(pack, now) {
    if (!now && Date.now() - lastProgress < 200) return
    lastProgress = Date.now()
    M.providerEvent('offlineProgress', describe(pack))
  }

  async function fetchInto(pack, item) {
    for (let attempt = 1; ; attempt++) {
      try {
        return await store('store', { url: item.url, pack: pack.id })
      } catch (e) {
        // The server said no: asking again changes nothing.
        if (attempt >= TRIES || (e.status >= 400 && e.status < 500 && e.status !== 408 && e.status !== 429)) throw e
        await new Promise((resolve) => setTimeout(resolve, 500 * 2 ** attempt))
      }
    }
  }

  async function download(pack) {
    if (running.has(pack.id)) return
    const run = { cancelled: false }
    running.set(pack.id, run)
    Object.assign(pack, { state: 'active', completedResources: 0, completedTiles: 0, completedBytes: 0 })
    try {
      await save(pack)
      progress(pack, true)
      const list = await resources(pack)
      pack.expectedResources = list.length
      let next = 0
      const worker = async () => {
        while (!run.cancelled && next < list.length) {
          const item = list[next++]
          const stored = await fetchInto(pack, item)
          pack.completedResources += 1
          pack.completedBytes += stored.bytes
          if (item.tile) pack.completedTiles += 1
          progress(pack, false)
        }
      }
      await Promise.all(Array.from({ length: PARALLEL }, worker))
      if (!run.cancelled) pack.state = 'complete'
    } catch (e) {
      if (!run.cancelled) M.providerEvent('offlineError', { id: pack.id, message: String((e && e.message) || e) })
      run.cancelled = true
    } finally {
      running.delete(pack.id)
      if (pack.state === 'active') pack.state = 'inactive'
      // Not when it was deleted meanwhile.
      if (packs.has(pack.id)) {
        await save(pack).catch(() => {})
        progress(pack, true)
      }
    }
  }

  function suspend(id) {
    const run = running.get(id)
    if (run) run.cancelled = true
  }

  /** Suspends, and waits for the files on their way: they belong to the pack. */
  async function stop(id) {
    suspend(id)
    while (running.has(id)) await new Promise((resolve) => setTimeout(resolve, 50))
  }

  // MARK: Commands

  async function pack(id) {
    await loaded
    const found = packs.get(String(id))
    if (!found) throw new Error(`Unknown pack '${id}'`)
    return found
  }

  M.method('offlineCreatePack', async (a) => {
    await loaded
    if (!a.bounds && !ringsOf(a.geometry).length) throw new Error('offlineCreatePack needs bounds or geometry')
    const minZoom = M.num(a.minZoom, 0)
    const maxZoom = M.num(a.maxZoom, 16)
    if (minZoom > maxZoom) throw new Error('offlineCreatePack: minZoom is above maxZoom')
    const created = {
      id: `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`,
      name: String(a.name || ''),
      metadata: a.metadata || {},
      state: 'inactive',
      completedResources: 0,
      expectedResources: 0,
      completedTiles: 0,
      completedBytes: 0,
      bounds: a.bounds,
      geometry: a.bounds ? undefined : a.geometry,
      minZoom,
      maxZoom,
      styleUrl: a.styleUrl || '',
      includeIdeographs: !!a.includeIdeographs,
    }
    packs.set(created.id, created)
    await save(created)
    download(created)
    return describe(created)
  })
  M.method('offlineListPacks', async () => {
    await loaded
    return [...packs.values()].map(describe)
  })
  M.method('offlineResumePack', async (a) => {
    const found = await pack(a.id)
    if (found.state !== 'complete') download(found)
    return null
  })
  M.method('offlineSuspendPack', async (a) => {
    suspend((await pack(a.id)).id)
    return null
  })
  M.method('offlineDeletePack', async (a) => {
    const { id } = await pack(a.id)
    packs.delete(id)
    await stop(id)
    await store('delete', { id })
    return null
  })
  M.method('offlineInvalidatePack', async (a) => {
    const found = await pack(a.id)
    await stop(found.id)
    // Its files again from the network (those other packs share stay).
    await store('delete', { id: found.id })
    download(found)
    return null
  })
  M.method('offlineResetDatabase', async () => {
    await loaded
    packs.clear()
    await Promise.all([...running.keys()].map(stop))
    await store('reset')
    return null
  })
})()
