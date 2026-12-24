// Loads MapLibre GL JS, then the page's own scripts in order. GL JS 6 is ES
// modules only (its worker is a module too, found next to it); an app that
// still bundles GL JS 5 has the classic build, which is tried after it.
function script(src) {
  return new Promise((resolve, reject) => {
    const el = document.createElement('script')
    el.src = src
    el.onload = resolve
    el.onerror = () => reject(new Error(`could not load ${src}`))
    document.head.appendChild(el)
  })
}

try {
  const [maplibregl, worker] = await Promise.all([
    import('../maplibre-gl/maplibre-gl.mjs'),
    fetch('maplibre-gl/maplibre-gl-worker.mjs').then((r) => (r.ok ? r.blob() : Promise.reject(new Error(`worker: HTTP ${r.status}`)))),
  ])
  // From a blob: WebKit does not start workers from an app's own URL scheme.
  maplibregl.setWorkerUrl(URL.createObjectURL(new Blob([worker], { type: 'text/javascript' })))
  // The scripts use the global, as GL JS 5 set it.
  window.maplibregl = maplibregl
} catch (e) {
  // main.js reports it when this fails too.
  await script('maplibre-gl/maplibre-gl.js').catch(() => {})
}
for (const name of ['core', 'map', 'camera', 'shape-tween', 'screen-clusters', 'features', 'models', 'controls', 'commands', 'offline', 'main']) {
  // The map's first requests may be for files of an offline pack.
  if (name === 'main') await window.munimMapLibre.offlineReady
  await script(`js/${name}.js`)
}
