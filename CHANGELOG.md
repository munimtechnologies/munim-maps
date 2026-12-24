# Changelog

All notable changes to this project are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.10.0] - 2026-12-24

### Added

- `interactive` on models (#6): `false` keeps a decorative model visible and lets taps reach the markers, overlays and map under it, on every engine and in `MapModelLayer`. Without an `onModelPress` no model takes taps at all, so `onPress` fires over models again. Swift: `MunimModel.interactive`, `MunimModelLayer.takesTap(at:)` / `handleTap(at:)`.
- `aboveModels` on markers and `MarkerView`, and `maplibre.layersAboveModels` for symbol layers (your own or the style's) (#7): MapLibre draws them over 3D models, at their place on the map and with its own collisions. On iOS the models are then drawn inside MapLibre's layer stack, in the same frame; on Android a second, see-through map over the models draws the chosen layers. `layersAboveModels` works in MapLibre GL JS too; there and on Cesium markers are always over the models. MapKit, Google Maps and Mapbox do not have it.
- Offline packs for MapLibre's GL JS renderer, with MapLibre Native's commands and events (`offlineCreatePack`, `offlineProgress`…): style, TileJSON, sprites, glyphs and tiles of a region, kept in the app and used without a network.
- MapKit: every point-of-interest category by name and in TypeScript (`PointOfInterestCategoryName`), with the eleven of iOS 27: `airportTerminal`, `restArea`, `scenicView`, `visitorCenter`, `rangerStation`, `picnicArea`, `ticketOffice`, `informationBooth`, `automotiveDealership`, `motorbikeDealership`, `commercialVehicleDealership`.
- `fullAddress` (several lines) and `cityWithContext` (`Cupertino, CA`) on addresses; on iOS 26 and later they, the city and the country come from `MKAddress` and `MKAddressRepresentations`.

### Changed

- A tap on a model has to be on the model. It used to count anywhere in a circle around its bounding box, which for a tall building is mostly empty street; now it is tested against the mesh (6 points beside it still count) on MapKit, Google Maps, MapLibre and MapLibre GL JS, and models smaller than a finger are tapped within 22 points as before. Android reads the triangles of GLB files for this; compressed or skinned ones use their bounding box.
- MapLibre's web renderer runs MapLibre GL JS 6.23.1 (was 5.24.1) with three.js 0.188.0. GL JS 6 comes as ES modules only; apps that bundle it (`maplibre: { bundledWeb: true }`) should install `maplibre-gl@6.23.1` and `three@0.188.0`, and ones still on GL JS 5 keep working, with a warning.
- CesiumJS 1.148.1 (was 1.147.0). It and GL JS 6 are written in ES2022: iOS 16.4 or an Android System WebView of version 94 is the least they need.
- Engine SDKs on Android: MapLibre 13.8.1, Mapbox 11.37.1. MapLibre Native 7 on iOS works, as do 6.30 and later. Google's Maps 3D SDK for Android stays at 0.2.2: 16.0 is built with a Kotlin that React Native 0.88 cannot read.
- Dependencies: React Native 0.88.2, Expo SDK 58.1.5 and React 19.3.0 in the example.

### Fixed

- iOS: a tap on a model fired `onModelPress` twice on MapLibre, Cesium and MapLibre GL JS; the 3D layer and the engine both reported it (#6).
- The categories `atm`, `evCharger` and `rvPark` matched nothing: MapKit writes them `ATM`, `EVCharger` and `RVPark`.
- Android, MapLibre: new `clusterStyles` now change the balloons already on the map.

## [0.9.1] - 2026-12-06

### Fixed

- iOS (MapKit): with `globe` and `showsUserLocation`, the blue user location dot no longer stays hidden for several seconds after the map opens (until a camera move or a later location update). The globe switch was flipped as soon as the 3D layer attached, before MapKit had placed its user location view; it now waits until the dot has been on screen for a second, or 10 seconds at most (straight away when the app may not use location). This also applies to `MapModelLayer` over another library's map (#5).
- A callback prop that changes from a function to `undefined` (`onUserLocationChange={ready ? fn : undefined}`) no longer throws in Fabric's `cloneNodeWithNewProps`. Once given, a callback prop stays set and calls the latest function, or nothing; a new inline function on each render is no longer sent to the native view either (#5).
- The npm README now shows the Munim Technologies star image too.

## [0.9.0] - 2026-11-16

### Added

- `animationDuration` on markers and `MarkerView`s: a marker glides to its new `coordinate` over that many milliseconds, drawn natively every frame, on every engine (MapKit, Google Maps, Mapbox, MapLibre, MapLibre GL JS and Cesium, iOS and Android), like react-native-maps' `animateMarkerToCoordinate`. A new coordinate mid-glide starts from where the marker is drawn; the same props again carry on; everything but the position changes at once. MapKit and Google Maps move the marker in place each frame (no new picture, clusters again when the glide ends); Mapbox and MapLibre Native get the markers once a frame; Cesium and MapLibre GL JS glide on their page. Swift: `MunimMapContainerView.setMarkers` / `setViewMarker` and the SwiftUI `MunimMap` glide too (`MunimMarkerTransitions`). The example's Glide screen (Engines › Glide) shows a gliding balloon, a gliding `MarkerView` and 1000 gliding dots.
- `rotation` and `flat` on markers (and `MarkerView`), like react-native-maps: `rotation` turns a marker clockwise about its anchor, from the screen's up or, with `flat`, from north, lying on the map so it turns and tilts with it. Google Maps (`GMSMarker.rotation` / `isFlat`, clustered markers too), Mapbox (`icon-rotate`, a manager per alignment), MapLibre (`icon-rotate`, a layer per alignment), MapLibre GL JS (marker rotation and alignments), Cesium (billboard rotation, aligned to the axis when flat) and MapKit (the annotation view turned, with the map's heading when flat; MapKit cannot tilt it). `google.markers[id].rotation` / `.flat` still win on Google.

### Changed

- Dependencies: React Native 0.88.1, React 19.3.1, Nitro Modules / nitrogen 0.37.2, Expo SDK 58.0.25 in the example, ESLint 9 (flat config), Prettier 3.10. Engine SDKs: Mapbox Android 11.35.0, MapLibre Android 13.7.1, Google Maps for Android 20.1.0, Google Maps Android Utils 4.5.2, Maps 3D SDK for Android 0.2.2, CesiumJS 1.147.0, MapLibre GL JS 5.24.1, three.js 0.187.0. Android `compileSdk` 37 and lint/test `targetSdk` 37.
- `MarkerView` on Android keeps its picture when only its props change (a new coordinate, title, anchor), as iOS does since 0.8.1: a marker that moves every second no longer draws its children four times per update.

### Performance

- List props (`markers`, `polylines`, `polygons`, `circles`, `tileOverlays`, `clusterStyles`, `models`, `zones`, `paths`) keep the previous native array while the items are equal, and equal items keep their previous objects. A re-render that rebuilds the same 5000 markers now sends nothing to the map (it sent all 5000 every time), for about 5 ms more JavaScript per render.
- Inline `mapPadding`, `cameraBoundary` and `initialCamera` objects are no longer sent on every render; MapKit laid the map out and redrew the 3D layer, and Google re-applied its settings, for each one. MapKit, Google iOS and every Android engine also skip an unchanged padding natively.
- MapLibre GL JS: screen-space clustering finds neighbours with a grid instead of comparing every pair (5000 markers: 3.9 ms instead of 72 ms per recluster in Node), with the same clusters.
- Google Maps for Android no longer reclusters every clustering id on every marker update, only the ones whose markers changed, and moves a marker whose only change is its position without drawing its icon again. MapKit does the same for markers that only moved.
- `MarkerView` on Cesium and MapLibre GL JS (iOS and Android) and on Google Maps and MapLibre for Android: the same picture sent again (new props only) is no longer encoded to PNG or given a new icon.

### Fixed

- `MarkerView`s stay on the map when the engine changes (a new `provider`, or MapLibre switching renderer); they used to vanish until their props changed.
- Android, Google's 3D map: built against the Maps 3D SDK 0.2.2 API (`Map3DInitConfig`; `Map3DOptions` is gone).

## [0.8.1] - 2026-11-06

### Fixed

- iOS: `MarkerView` pictures (profile photos in avatar pins) no longer go blank. The children are drawn with `CALayer.render(in:)`, which draws each layer's `contents`, and UIKit does not reliably keep an image view's `image` in its layer's `contents` (it fills them for the screen, and a `MarkerView`'s children are laid out far off screen). An `Image` that had loaded (`onLoad` fired) could be drawn as an empty frame, so a pin showed the photo, then the circle around it with nothing inside, once any later drawing replaced the picture. Each image view's layer now holds its own `image` while the children are drawn, and gets back what it had right after, in the same transaction. Template (tinted), resizable, animated and rotated images are drawn as before.
- iOS: a `MarkerView` whose own props change (`coordinate`, `title`, `subtitle`, `anchor`, `zIndex`…) keeps its picture instead of drawing its children again: those props are not in the picture. A map whose markers move or relabel every second no longer redraws every avatar on every update, and no longer gives such an update the chance to replace a good picture. Changes to the children, their size or a picture in them still redraw, as before.
- iOS: when `tracksViewChanges` turns `false`, the children are drawn a few more times as they settle, as `react-native-maps` does, instead of keeping whichever frame the 15-per-second timer drew last.

## [0.8.0] - 2026-11-01

Circles and polygons that glide (#2).

### Added

- `animationDuration` on `MapCircle` and `MapPolygon` (#2): when a circle's `center` or `radius`, or a polygon's `coordinates` and `holes`, change, the shape glides to the new geometry over that many milliseconds, drawn natively every frame, on every engine (MapKit, Google Maps, Mapbox, MapLibre, MapLibre GL JS and Cesium, iOS and Android). Set it to about the update interval and a zone updated once a second moves and shrinks continuously. A new value while a shape is gliding starts from where it is drawn; the same props again carry on. Polygons glide vertex by vertex, so only when every ring keeps its vertex count; otherwise they jump. Colours and widths change at once. The default, 0, draws each update as it comes, as before. iOS and Android run one transition driver for the native engines (a `CADisplayLink`, or a `Choreographer` callback, active only while a shape glides); Cesium and MapLibre GL JS glide on their page with `requestAnimationFrame`. In Swift, `MunimMapContainerView.setCircles` / `setPolygons` and the SwiftUI `MunimMap` glide them too.

### Changed

- MapKit circles and polygons change in place: new geometry or a new style redraws the overlay's renderer instead of removing the overlay and adding a new one, so a moving shape or a colour change no longer flickers. Only a new `zIndex` or `level` replaces the overlay.
- MapLibre (iOS and Android) updates polygon and circle sources in place when only their geometry changed, instead of removing and adding every shape layer. Mapbox on iOS only sends the sources and layers that changed. Cesium keeps a shape's entities when its props did not change, instead of rebuilding every shape of that kind.

### Fixed

- Android, Mapbox: polylines, polygons, circles and tile overlays keep their colours under Mapbox Standard's dusk and night light (`*-emissive-strength: 1`, as on iOS). At night they were drawn almost black.
- Android, Mapbox: a map shown again after a full-screen route covered it (react-native-screens) was black. The view no longer uses Mapbox's lifecycle plugin, which destroyed it with the covered screen; the engine starts, stops and destroys it itself.

## [0.7.1] - 2026-10-21

### Added

- `MunimMapView` `showsUserHeading`: the heading cone on the user location dot all the time, like Apple Maps, without following the user (MapKit only shows it with `userTrackingMode` `'followWithHeading'`, which also turns and moves the map). MapKit only. It uses MapKit switches that are not public API: Apple Maps' `_setAlwaysShowHeadingIndicatorIfSupported:`, then the switch `'followWithHeading'` uses when that one is refused. Each is checked before it is called, so on an iOS without them the dot shows no cone; App Review may reject an app for them. MapKit hides the cone while the compass is inaccurate, as in Apple Maps. Tried on iOS 27 (iPhone 17 Pro) and iPadOS 27 (iPad Air M3).

## [0.7.0] - 2026-10-18

Fixes from moving Lackin onto munim-maps. Breaking for Android apps that list `providers` and also use MapLibre: see the first entry.

### Changed

- **Android, Expo config plugin: `providers` is now the whole set of Android engines.** With a list (top level plus `android.providers`), the plugin writes every engine to `gradle.properties`: `true` for the listed ones and `false` for the rest, MapLibre and MapLibre GL JS (`maplibreWeb`) included. `{ "android": { "providers": ["mapbox"] } }` now builds Mapbox alone, with no MapLibre source set, SDK or GL JS page in the APK; before, the plugin only wrote the listed engines and MapLibre stayed on by default. Apps that list engines and also use `provider="maplibre"` on Android must add `"maplibre"` to the list. Without a list (or with an empty one) nothing changes: MapLibre with GL JS. New `maplibre: { web: false }` keeps MapLibre Native without the GL JS renderer.
- Android's default `provider` is the first engine built in of Google, MapLibre, Mapbox and Cesium, so an app built with Mapbox alone defaults to Mapbox instead of a MapLibre placeholder.
- `MarkerView` draws its children again only when something changed, instead of four times over 1.2 s after every React render: when the marker's props change (JavaScript keeps the same native marker while they are equal), when the children's elements or props change (`renderKey` is now a hash of them, callbacks ignored), when the children are resized, and when a picture in them finishes loading, however late (iOS watches the children's image views with KVO; Android checks `View.isDirty` on the children's view before each frame). The map only gets a picture that looks different from the last one. `tracksViewChanges` still draws 15 times a second, with the same check. A map that re-renders every second no longer redraws every avatar, and an avatar whose image loads more than 1.2 s after the last render no longer stays blank. `MarkerView` takes a ref (`MarkerViewRef`) with `redraw()`, for content that changes inside a child component's own state.
- `lift` raises a model up the screen instead of away from the ground, on iOS and Android. Seen from straight above, a lift away from the ground moved nothing on screen, so an avatar lifted over a bike or scooter hid it completely; now it floats above the vehicle at any tilt. A tilted map looks much as before. The stem of a lifted model ends at its `altitude`, not at the lifted model.

### Added

- `MunimMapView` `testID` (documented, but not passed on before): `accessibilityIdentifier` on iOS, the view's test id on Android, so end-to-end tests and `MapModelLayer`'s `mapTestID` find the map.
- `npm test`: unit tests (Node's test runner) for colour parsing, `MarkerView`'s change detection and the config plugin's Android properties; CI runs them.

### Fixed

- Colours on MapKit (and every other engine) accept any CSS colour: `rgb()`, `rgba()`, `hsl()`, `hsla()`, `transparent`, CSS names, `#RGBA`, as well as `#RRGGBB` and `#RRGGBBAA`. MapKit's parser read hex only, so `fillColor: 'rgba(…)'` drew nothing there while Mapbox on Android drew it. JavaScript now turns every colour of markers, clusters, callout accessories, polylines (including `strokeColors` gradients), polygons, circles, models, zones and paths into hex (`src/colors.ts`), so every engine gets the same input.
- `initialRegion` that arrives after the map is ready (a location that loads later) is applied, once, as in react-native-maps; before, only the value at `onMapReady` counted. Later changes are still ignored, and `region` and `initialCamera` still take precedence.

## [0.6.0] - 2026-10-16

React Native 0.88, Nitro Modules 0.37.1 and Expo SDK 58.

### Changed

- React Native 0.88 and Nitro Modules 0.37.1. The bindings are regenerated with nitrogen 0.37.1, and `react-native-nitro-modules` >= 0.37.1 is now required, because the view bindings use Nitro 0.37's `ReactProp`. Apps on React Native 0.83 or older with static CocoaPods cannot build Nitro 0.37 for iOS (margelo/nitro#1573) and should stay on 0.5.x.
- Example app: Expo SDK 58 (`react-native-maps` 1.29.11, `expo-maps` 58, `@rnmapbox/maps` 10.3.8). It writes check reports with `File.writeSync()` now that `File.write()` is asynchronous, and drops the `enableSceneSupport` workaround, which SDK 58 applies itself.

### Fixed

- Android on React Native 0.87 and newer: a map's base view props (`opacity`, `backgroundColor`, `transform` from `style`) no longer reached the native view, because React Native stopped filling a Nitro Hybrid View's raw props (margelo/nitro#1656). `scripts/patch-nitro-viewprops.js` (the workaround munim-xr ships, mirroring the unreleased margelo/nitro#1661) now runs after `nitrogen` for every munim-maps view.
- `MapControl`'s style type-checks with React Native 0.88's generated `StyleSheet` types.

### Documentation

- Apps that also use react-native-maps on Android: R8, which Expo SDK 58 turns on for release builds, breaks the WorkManager database that react-native-maps brings in, so the app stops at launch. `docs/providers.md` gives the two keep rules; the example passes them through `expo-build-properties`.

Device checks, Release builds with every engine:
- **iPad Air M3, iPadOS 27.0.1, with Google 3D:**
  - MapKit self-test 47/47
  - Google 30/30
  - Google photorealistic 3D 6/6
  - Mapbox 38/38
  - MapLibre Native 27/27
  - MapLibre GL JS 41/41
  - Cesium 26/26
  - shared region checks 5/5 on all five engines
- **Galaxy A14, Android 15:**
  - Google 30/30
  - Google photorealistic 3D 6/6
  - Mapbox 38/38
  - MapLibre Native 27/27
  - MapLibre GL JS 41/41
  - Cesium 26/26
  - shared region checks 5/5 on all four engines

## [0.5.2] - 2026-10-07

### Fixed

- The README in the npm package was the 0.5.0 one without the MapLibre GL JS renderer (globe, 3D terrain, sky) or `MapModelLayer` over `@rnmapbox/maps` and react-native-maps on Android; it now matches the repository's. No code changes.

## [0.5.1] - 2026-10-07

Google's photorealistic 3D map on iOS, a globe, 3D terrain and sky for MapLibre (through MapLibre GL JS), and `MapModelLayer` over `@rnmapbox/maps` and react-native-maps on Android.

### Added

- **MapLibre: globe, 3D terrain and sky** through a second renderer for the `maplibre` provider, MapLibre GL JS 5 in a WebView, since MapLibre Native has neither. `maplibre={{ renderer: 'auto' | 'native' | 'web' }}`: `auto` (default) keeps MapLibre Native unless the map asks for something only GL JS has (the `globe` prop, `maplibre.projection` other than Mercator, `maplibre.terrain`, `maplibre.sky`, or a `styleJson` with its own projection, terrain or sky; `resolveMapLibreRenderer()` tells you which and why). New options: `projection: 'globe' | 'vertical-perspective' | {…}`, `terrain` (`true` for keyless AWS Terrain Tiles, or your `raster-dem` tiles, with `exaggeration`), `sky` (`true`, `false` or a style-spec `sky`, with the globe's atmosphere), `fov`, `fadeDuration`, `allowEvaluate`. The same API as the Native renderer (markers with dragging and continuous `onMarkerDrag`, clustering, callouts, `MarkerView`, shapes with dashes and gradients, tile overlays, camera, regions, fitting, flights, conversions on the terrain, the whole style spec at runtime, the MapLibre commands, `onProviderEvent`), plus `maplibreCommands(ref)` `getRenderer`, `setProjection`, `getProjection`, `isGlobe`, `setTerrain`, `getTerrain`, `queryTerrainElevation`, `setSky`, `getSky`, `easeTo`, `jumpTo` and `evaluate`, and the `renderer` and `projectionTransition` events.
- munim-maps' 3D layer drawn inside GL JS (a custom layer rendered with three.js in GL JS's own WebGL context): GLB models, shapes, avatars, labels, stems, zones, paths and effects stay on the map on the flat map, on the globe and through the globe-to-Mercator transition, stand on the terrain under them and are hidden by terrain and the style's 3D buildings. `measureAlignment()` measures them against GL JS's own projection.
- GL JS 5.24.0 and three.js 0.186.1 load from jsDelivr through the engine's URL handler (same origin, cached on disk). To bundle them, add `maplibre-gl@5.24.0` (and `three@0.186.1`) to the app and turn on `maplibre: { bundledWeb: true }` (Expo), `munimMaps.maplibreBundled=true` (Gradle) or `MUNIM_MAPS_MAPLIBRE_BUNDLED=1` (CocoaPods); `scripts/maplibre/copy-maplibre-web.js` copies them with their licences. The npm package carries neither (the renderer's page is about 160 KB).
- iOS: the `NitroMunimMaps/MapLibreWeb` subspec (included by `/MapLibre`; `MUNIM_MAPS_PROVIDERS=maplibre-web` builds GL JS alone). Android: `munimMaps.maplibreWeb` (on with MapLibre).
- Swift and Kotlin: `MunimMapEngine.variant` (an engine can have more than one implementation; the container swaps when it changes), `MunimMapEngines.variant(for:options:)`, and `fetchCamera`, `fetchVisibleRegion`, `fetchPoint`, `fetchCoordinate`, `fetchAlignment` and `fetchOverlayHit` hooks (defaulted to the synchronous getters) that JavaScript's promises now use, so WebView engines answer exactly.
- Example: `munimmapsexample://maplibre/web` (globe, city and Alps cameras) and `munimmapsexample://maplibre/web/checks`.
- `MapModelLayer` over `@rnmapbox/maps` on Android: the layer finds the Mapbox `MapView` (by `mapTestID`, or the nearest one) and draws with Mapbox's own camera (centre, zoom on 512-point tiles, pitch, bearing, padding, Mapbox's 36.87° field of view), every frame. No flag: the adapter compiles whenever `@rnmapbox/maps` (or munim-maps' Mapbox engine) is in the app, against the Mapbox SDK version `@rnmapbox/maps` builds with (`compileOnly`, nothing added to the APK). Taps on models fire `onModelPress` through Mapbox's gestures plugin, next to `@rnmapbox/maps`' own `onPress`. On a Galaxy A14: within 0.09 pt of Mapbox's `pixelForCoordinate` at seven cameras (one padded) and during an animation, within 2 pt on screenshots while dragging.
- `MapModelLayer` over react-native-maps on Android (Google Maps) without munim-maps' Google engine: the Google adapter compiles whenever react-native-maps is in the app. It finds the camera's centre with Google's projection, so react-native-maps' `mapPadding` is followed. On a Galaxy A14: within 0.35 pt of Google's projection, within 2 pt on screenshots while dragging. No `onModelPress` here: Google's map has a single click listener, react-native-maps'.
- Example: `munimmapsexample://layer/rnmapbox` and `layer/rnmaps-google` (Android): vehicles, avatars, shapes, effects, zones and paths over each library's map; `/check` measures them against the host's own projection at seven cameras (one with map padding) and during a host-driven animation (`MUNIM_MAPS_LAYER_OVER` log lines), `/pan`, `/pan45` and `/pan45pad` (`/tex`: the Mapbox map in a TextureView) show a probe (the host's magenta circle under munim-maps' green tile) for screenshots while dragging: `example/scripts/layer-pan.sh` drags and saves frames, `layer-probe.py` measures them, `run-check.sh` runs a deep link and keeps its log. `@rnmapbox/maps` is in the example for Android only (`example/react-native.config.js`), its token from the same keys file as the others.
- Google's photorealistic 3D map on iOS: `google={{ mode: '3d' }}` now works on both platforms, with the same API as Android: munim models drawn as Google's own glTF models (`modelRendering` `auto` / `native`; `overlay` falls back to native with an error), polylines, polygons and markers drawn natively, `googleMap(ref).flyTo`, `flyAround`, `stopCameraAnimation`, `getCamera3d`, `setCamera3d`, and the `map3dReady`, `map3dSteady`, `cameraAnimationEnd` and `modeChange` events. Turn it on with the Expo plugin's `googleMaps3d: true` (now for iOS too) or `"munimMaps.googleMaps3d": "true"` in `ios/Podfile.properties.json` (`MUNIM_MAPS_GOOGLE_MAPS_3D=1`); the key needs the Maps 3D SDK for iOS. Google ships that SDK only as a SwiftUI Swift package (`GoogleMaps3D` 1.0.0): the new `NitroMunimMaps/Google3D` subspec hosts its map in the Google engine's view, the podspec adds the package to the pod with React Native's `spm_dependency`, and the config plugin adds a Run Script phase to the app target that embeds its framework and resource bundle (`scripts/google3d/embed-google-maps-3d.sh`; without Expo, add a Run Script phase at the end of the app target that runs `bash "${SRCROOT}/../node_modules/munim-maps/scripts/google3d/embed-google-maps-3d.sh"`). On iOS, `screenSize` is approximated from the camera's distance and `tint` recolours the model's `paint*` materials. See [docs/providers.md](docs/providers.md#google-maps-engine-checklist).
- `googleMap(ref).map3dDiagnostics()` (iOS): how munim-maps drives the 3D map (camera log, flights, models).

### Fixed

- Android, Google photorealistic 3D map: munim models stood on their tails (the bus upright on its back end, the balloon on its side), because Google's Maps 3D SDK reads glTF files Z-up and turns a model's +Z to its heading. They are now stood up (`tilt` -90) and turned 180°, as on iOS, so they stand upright and heading 0 faces north (checked from the side and from above on a Galaxy A14). Example: `munimmapsexample://google/3d/cam/<lat>,<lng>,<altitude>,<heading>,<tilt>,<range>` starts the 3D map at that camera.
- Android, Google photorealistic 3D map: `screenSize` was ignored, so every model was drawn at its real size (a 26-point bus was a few pixels from 2 km away). It now scales from the camera's distance, as on iOS: the model's height is read from its glTF (remote models are downloaded and cached first), and since the Maps 3D SDK (0.2.0) keeps drawing a model at the scale it was added with, a model whose scale changes is added again. On a Galaxy A14 a `screenSize: 60` balloon is 59 points tall from 2.4 km.
- Cesium: `getCamera()` and `getVisibleRegion()` could answer with the previous camera, because the page posts its region 150 ms after the camera stops: on a Galaxy A14 the region after a `fitToCoordinates` was still the one before it. Both now ask the page (the `fetchCamera` / `fetchVisibleRegion` hooks), on iOS and Android.
- Android: the 3D layer stayed one frame behind once the map stopped moving whenever Filament skipped the last frame (the GPU busy during a fast drag); a skipped frame is now drawn on the next one.
- Android, Mapbox engine: models were off with camera padding on a pitched map (38 pt with 160 points of top padding at 50°, measured over `@rnmapbox/maps` with the same camera code): Mapbox moves its centre of perspective to the padded centre, which `MapCameraState` now models (`principalX` / `principalY`, drawn with Filament's camera shift).
- Android, Google: with map padding the camera's field of view was measured as if the target were straight ahead (17.6° instead of 30°, 11 pt off). Padded cameras now use the field of view measured without padding, and Google's starting field of view is the 30° measured on Android.

### Changed
- Android: `MapModelLayer` keeps its 3D view exactly over the map's view (position and size, before every draw), so it lines up even when the layer and the map are not the same size, and finds the map again after it is remounted.
- Android: `MapViewAdapters` finds its built-in adapters by class name (like the engines); `MapCameraSource.setTapListener` (default: none) lets an adapter pass map taps to the layer.
- iOS: two-format model sources (`munim-maps-vehicles`) resolve to GLB on the Google engine in 3D mode (`modelFormatFor(provider, modelRendering, googleMode)`).
- Swift: Mapbox's glTF reader moved to the shared `GLBInfo` (`Core/GLBInfo.swift`), which also writes tinted GLB copies.

Found running Google's photorealistic 3D map on an iPad (Maps 3D SDK for iOS 1.0.0), and worked around:

- The SDK's `flyCameraTo` / `flyCameraAround` modifiers fly to the camera of the previous SwiftUI update, so munim-maps flies the camera itself through the map's camera binding.
- Changes to a model the map already shows are applied one SwiftUI update late, so a still model that changes is drawn anew (markers, polylines and polygons are too); moving models are updated in place.
- glTF models are read Z-up and turned by their +Z axis: munim-maps stands them up (`tilt` -90) and turns them 180°.
- A package product of a static-library pod is linked into the app but not embedded, and linking the product into the app target as well links its wrapper twice (Debug builds then fail with duplicate `Bundle.module` symbols), so the config plugin adds a build phase that copies the framework and its resource bundle into the app and signs it.


## [0.5.0] - 2026-10-07

munim-maps is one API over five map engines (MapKit, Google Maps, Mapbox, MapLibre and Cesium) on iOS and Android, and ships no 3D models any more: the vehicle catalogue is the separate `munim-maps-vehicles` package. See [docs/providers.md](docs/providers.md).

### Breaking

- `munim-maps/vehicles` and `munim-maps/vehicles-glb` throw an error that points to `munim-maps-vehicles`. The npm package no longer carries the 34 MB of models, and apps no longer bundle all 57: install `munim-maps-vehicles` and `import { VEHICLES } from 'munim-maps-vehicles'` (remote, cached on the device) or `import car from 'munim-maps-vehicles/bundled/car-ev'` (one model in the app). The Swift Package's `MunimMapsVehicles` has the names and remote URLs (`MunimVehicles.url(_:)`, `glbURL(_:)`, `baseURL`) and no resources.
- The Cesium engine loads CesiumJS from jsDelivr by default, and the npm package no longer carries CesiumJS (13 MB). To bundle it, add `cesium` to the app (`npm install cesium@1.146.0`, the version the engine is written for; other versions build with a warning) and turn on `cesium: { bundled: true }` (Expo), `munimMaps.cesiumBundled=true` (Gradle) or `MUNIM_MAPS_CESIUM_BUNDLED=1` (CocoaPods): the minified build, its `LICENSE.md` and `ThirdParty.json` are copied from the app's `cesium` package at `pod install` (into the `MunimMapsCesium` resource bundle) and by a Gradle task (`munimMapsCopyCesium`, generated assets). `MUNIM_MAPS_CESIUM_DIR` / `munimMaps.cesiumDir` point at another `cesium` folder.
- Android with Mapbox: Mapbox's Maven repository comes from the Expo config plugin (or your `android/build.gradle`), no longer from a `rootProject.allprojects` hook in munim-maps' build file.

### Added

**Engines and setup**

- `provider` on `MunimMapView`: `'mapkit'` (default on iOS), `'google'`, `'mapbox'`, `'maplibre'` (default on Android without Google) or `'cesium'`, with `styleUrl` and per-engine options in `google`, `mapbox`, `maplibre`, `cesium` and `mapkit` props. Engines that are not built in show a placeholder and report `onError`.
- `configureMunimMaps({ googleMapsApiKey, mapboxAccessToken, cesiumIonToken, maplibreStyleUrl, mapboxStyleUrl, defaultProvider })`, `availableProviders()`, `installedProviders()`, `isProviderAvailable()` and `MAP_PROVIDERS`.
- Expo config plugin (`"plugins": [["munim-maps", { "providers": [...], ...keys }]]`): turns engines on (CocoaPods subspecs through `Podfile.properties.json`, Gradle properties) and writes their keys into Info.plist, the manifest and strings.xml. It also adds Mapbox's Maven repository on Android, `googleMaps3d` and `cesium: { bundled }`.
- Opt-in engines: `NitroMunimMaps/Google`, `/Mapbox`, `/MapLibre` and `/Cesium` subspecs on iOS (the default install is still MapKit only), `munimMaps.google`, `mapbox`, `maplibre` and `cesium` Gradle properties on Android.
- Swift: the `MunimMapEngine` protocol, `MunimMapContainerView`, `MunimMapEngines`, `MunimMapsConfiguration`, and `MapCameraSource` / `MapCameraState`, so `MunimModelLayer.attach(to:)` can draw over any engine's map.

**Shared API on every engine**

- `modelRendering: 'auto' | 'native' | 'overlay'` on `MunimMapView`: who draws `models`. `auto` lets Mapbox (its model layer), Cesium (entities) and Google's photorealistic 3D map (Android) draw them, and uses munim-maps' 3D layer on MapKit, MapLibre and the Google 2D map; whatever an engine cannot draw stays on the 3D layer, except on Cesium. `google.modelRendering`, `mapbox.modelRendering` and `cesium.modelRendering` are aliases.
- Engine-only methods and events through one channel: `ref.current.providerCommand(command, argsJson)` and `onProviderEvent({ provider, name, data })`, with `providerCommand(ref, name, args)`, `parseProviderEvent`, `callProvider` / `addProviderEventListener` for engine-level commands that need no map, and typed wrappers per engine (`googleMap`, `googleEvent`, `mapboxMap`, `maplibreCommands`, `cesiumCommands`, `parseCesiumEvent`).
- `onMarkerDrag`: a marker's position while it is dragged, between `onMarkerDragStart` and `onMarkerDragEnd`, on every engine (MapKit reads the dragged view on a display link).
- react-native-maps' region API: `initialRegion`, a controlled `region`, `onRegionChangeStart`, `onRegionChangeComplete(region)` and `ref.animateToRegion(region, ms)`; `initialCamera` is optional when a region is given.
- `MarkerView` on Android, on every engine: the views are drawn into a bitmap (again on change with `tracksViewChanges`); Mapbox shows them as view annotations, Google, MapLibre and Cesium as image markers.
- `selectableMapFeatures` reaches every Android engine (Mapbox: Standard's POI, landmark and place-label featuresets).
- Remote models (`http(s)://`, such as munim-maps-vehicles') are cached on disk on Android too, and Mapbox's model layer and Cesium read the cached files, so maps work offline after the first load. Two-format sources (`{ uri, usdz, glb }`) let munim-maps pick USDZ or GLB per engine and platform.

**Vehicle catalogue package**

- `munim-maps-vehicles`: the 57 models as USDZ and GLB; `VEHICLES[name]` (jsDelivr URLs at the package's version), `VEHICLE_NAMES`, `VehicleName`, `vehicleSource(name)`, `configureMunimMapsVehicles({ baseUrl })` for self-hosting, and `munim-maps-vehicles/bundled/<name>` / `bundled/glb/<name>` (one file per model). `scripts/vehicles/write-catalogue.mjs` generates its files from the models `make-vehicles.swift` writes.

**Android**

- **Android**: `MunimMapView` and `MapModelLayer` are Kotlin Nitro views. `MunimMapView` draws MapLibre Native with OpenFreeMap (no key) and GLB / glTF models through a Filament 3D layer driven by the same camera model as iOS (position, altitude, heading, scale, `screenSize`, `tint`, spin, `motion`, `onModelPress`, `measureAlignment`), with the camera API, regions, conversions, gestures and map events.
- **Android 3D layer at parity with iOS**, on every engine (it reads only `MapCameraState`): built-in shapes, pictures (avatars with rings and badges), labels, stems, `lift`, ground shadows, embedded glTF animations, effects (`exhaust`, `smoke`, `contrail`), `occluder` models, zones, 3D paths, `occlusion="buildings"` (vector tiles), the Earth hiding the globe's far side, `altitudeReference: 'sea'` and `followTerrain` (Terrarium terrain tiles), and `flyCamera` / `stopFlight` stepped on the layer's frame clock for any engine that can set its camera.
- `groundElevation()` on Android.
- Android: `hasLookAround` / `openLookAround` go to the engine (Google's Street View); `MapModelLayer` can draw over react-native-maps' Google `MapView` when the Google engine is built in.

**Google Maps**

- **Google Maps engine** (`provider="google"`) on iOS (Maps SDK for iOS 10 + Google Maps Utils 7, `NitroMunimMaps/Google`) and Android (Maps SDK 20 + android-maps-utils 3.20, `munimMaps.google=true`): map types, cloud styling (`google.mapId`) and JSON styles, dark mode, buildings, traffic, transit, indoor maps with level events and `setIndoorLevel`, lite mode (Android), every gesture and UI control (compass, my-location button, zoom controls and map toolbar on Android), padding, zoom limits and camera target bounds; markers of every style with info windows, dragging, flat / rotated markers, advanced markers with pins and collision behaviour, `MarkerView`, clustering with `clusterStyles`; polylines with gradients, spans, patterns, caps, joints and texture / sprite stamps, polygons with holes, circles, overlay taps, tile overlays (`{x}{y}{z}`, `{-y}`, `{quadkey}`, `file://`), ground overlays, heatmaps, KML and GeoJSON layers, data-driven styling of boundaries and datasets; Street View (`openLookAround`, `hasLookAround`, `googleMap(ref).streetView`); snapshots, reverse geocoding, POI taps, camera-move reasons; and the 3D layer on Google's camera, with Google's field of view measured from its projection.
- Google photorealistic 3D mode on Android (`google={{ mode: '3d' }}`, Maps 3D SDK `play-services-maps3d` 0.2.0 behind `munimMaps.googleMaps3d=true` / the Expo plugin's `googleMaps3d`): models as native Google glTF models (`modelRendering: 'auto' | 'native' | 'overlay'`), native polylines, polygons and markers, `flyTo` / `flyAround`. Needs the Map Tiles API and the Maps 3D SDK for Android on the key.
- `googleMapsServices({ apiKey })`: Places API (New) autocomplete, details, text and nearby search and photos, the Geocoding API and the Routes API (routes with decoded lines, route matrices), for keys with those APIs on; `googleGeometry` and `encodePolyline` / `decodePolyline` in JavaScript.

**Mapbox**

- **Mapbox engine** (`provider="mapbox"`, Mapbox Maps SDK 11.32 on iOS and Android): Mapbox Standard and Standard Satellite with light presets, themes and the rest of their config, globe, terrain, atmosphere, lights, snow and rain, style imports and colour themes; every style-spec source and layer type, images and glTF models from the declarative `mapbox={{ … }}` options (`MapboxMapOptions`); markers as point annotations with clustering and dragging, shapes and tile overlays as layers in Standard's slots, `MarkerView`s as view annotations; the location puck (2D / 3D, heading, pulsing), follow and follow-with-heading through Mapbox's viewport; featureset taps; Mapbox map events; munim-maps' 3D layer aligned to Mapbox's camera. `mapboxMap(ref)` methods (queries, feature state, clusters, runtime styling, Mapbox's camera, free camera, viewport, `Snapshotter`, elevation, location override, tile cover, statistics), `MapboxOffline` (style packs, tile regions) and `MapboxServices` (Geocoding, Search Box, Directions, Matrix, Isochrone). See the checklist in docs/providers.md.
- Mapbox draws glTF / GLB `models` natively in its model layer (`mapbox={{ modelRendering: 'auto' | 'native' | 'overlay' }}`, `auto` by default): lit, shadowed and hidden by Mapbox's buildings and terrain, with motion, spin, `screenSize` and `tint`; avatars, labels, stems, effects, zones and paths stay on munim-maps' 3D layer.

**MapLibre (open maps)**

- **MapLibre engine** (`provider="maplibre"`, open maps: OpenStreetMap data from OpenFreeMap, no key) on iOS (`NitroMunimMaps/MapLibre`, MapLibre Native 6.30+) and Android (built in, MapLibre Native 13.6): the shared API (camera, flights, regions, conversions, gestures, limits, padding, markers of every style with callouts, dragging and clustering, polylines with gradients and dashes, polygons, circles, tile overlays, overlay taps, tappable base-map places, user location and tracking, compass, scale bar, tracking button, snapshots, `addressForCoordinate`) and the munim 3D layer on MapLibre's camera.
- `maplibre={{ … }}` (`MapLibreMapOptions`): style presets (OpenFreeMap Liberty, Bright, Positron, Dark, Fiord; MapLibre demo tiles; MapTiler and Stadia with `apiKey`), `styleJson`, dark style, satellite tiles for `mapStyle` imagery/hybrid, style-spec `sources` (vector, raster, raster-dem, GeoJSON with clustering, image, PMTiles, MLT) and `layers` (all ten layer types, expressions, filters), `images`, `light`, `transition`, `hillshade` and `colorRelief` from keyless AWS Terrain Tiles, `labelLanguage`, ornaments, gesture tuning, zoom/pitch limits and roll, rendering options (fps, prefetch, tile cache and LOD, frustum offset, debug overlays), location puck options, HTTP headers, log level.
- `maplibreCommands(ref)`: typed MapLibre commands: rendered and source feature queries, cluster leaves / children / expansion zoom, runtime styling (add / remove / move sources and layers, paint and layout properties, filters, zoom ranges, images, light), feature state, `flyTo`, `resetNorth`, an offscreen snapshotter, offline packs (create, list, resume, suspend, delete, invalidate, progress events, ambient cache, database merge) and connectivity. Events: `styleLoaded`, `mapLoadFailed`, `cameraMoveStarted`, `idle`, `renderedMap`, `sourceChanged`, `styleImageMissing`, `renderError`, `offlineProgress`, `offlineError`.
- `openMapsServices` and `configureOpenMapsServices`: Nominatim geocoding, Photon search and OSRM / Valhalla routing with configurable endpoints (the public servers are for light use only), and `decodePolyline`.

**Cesium**

- **Cesium engine** (`provider="cesium"`, iOS and Android): CesiumJS 1.146.0 (Apache-2.0), loaded from jsDelivr at that version and kept on the device (or bundled in the app from its own `cesium` package with `cesium: { bundled: true }`; 13 MB, minified build only) and run in a WebView the engine owns (`WKWebView` with a `munim-cesium://` scheme handler, `android.webkit.WebView` serving `https://appassets.androidplatform.net/`), no `react-native-webview`. OpenStreetMap imagery and an ellipsoid without a key; `cesiumIonToken` adds Cesium World Terrain, Bing imagery, OSM Buildings and ion assets. The shared API works on it: camera (set, animate, fly through keyframes, regions, fit, conversions, limits, boundary, padding, gestures), events, markers (pin, balloon, image, avatar, label, dot, badges, callouts with accessories, dragging, clustering, `MarkerView` on iOS), polylines (dashes, gradients, trimming), polygons with holes, circles, tile overlays, user location and tracking, compass / scale / tracking / 2D-3D controls, snapshots, reverse geocoding, and the 3D layer: GLB / glTF models (the vehicle catalogue) drawn by Cesium with heading, altitude, `screenSize`, `tint`, spin, animations, `motion`, labels, stems, `lift`, ground shadows, effects (exhaust, smoke, contrail), zones and paths, hidden by terrain and 3D Tiles; other files (USDZ on iOS) on the native layer over Cesium's camera (`measureAlignment`); `cesium.modelRendering`: `auto` / `native` (Cesium entities and primitives) or `overlay` (munim-maps' native 3D layer over the WebView). `cesium={{ … }}` (`CesiumMapOptions`) reaches the rest of CesiumJS: scene modes, every imagery and terrain provider, 3D Tiles (OSM Buildings, Google Photorealistic, I3S, voxels, vector tiles, iTwin), CZML entities, CZML / GeoJSON / KML / GPX data sources, the clock, lighting, atmosphere, shadows, fog, clouds, post-processing and Viewer widgets.
- `cesiumCommands(ref)`: Cesium's own methods (flights, `lookAt`, orbit, picking, `pickPosition`, measuring, terrain heights, screenshots, entities, data sources, tilesets and styles, imagery layers, terrain, clock, particle systems, panoramas, model animations and styles, `evaluate`), and `onProviderEvent` with `parseCesiumEvent` (`pick`, `tilesetLoaded`, `dataSourceLoaded`, `morphComplete`…).

**Example**

- One engine picker (`munimmapsexample://providers[/<provider>]`, the start screen on Android) shows the same models on each engine with the 3D layer's measured alignment and opens every other screen: each engine's own screen, the 3D layer on the picked engine, and on iOS the MapKit, react-native-maps and expo-maps examples. Development keys are read at build time from `example/.env.local` or `~/.config/munim-maps/keys.env`.
- Each engine's screen with every feature group and on-device checks behind a button or a deep link: `munimmapsexample://google[/checks]`, `mapbox[/checks]`, `maplibre[/check]`, `cesium[/checks]`, `layer3d[/<provider>][/check]`. Checks never run on their own, except the MapKit self-test on a plain iOS launch.
- Models come from munim-maps-vehicles (`EXPO_PUBLIC_MUNIM_MAPS_VEHICLES_BASE_URL` points it at a local server before publishing); the engine picker's balloon is a bundled model.

### Changed

- The MapKit map and its features moved to `ios/Engines/MapKit/` behind `MunimMapEngine`; the 3D renderer now reads only the camera state, not `MKMapView`. Behaviour is unchanged (the on-device self-test still passes 47 of 47).
- `decodePolyline` is one implementation (Google's services and the OpenStreetMap services share it).
- Cesium draws at most 2 device pixels per CSS pixel (it drew 2 x the device resolution: 5.25 pixels per CSS pixel on a 420 dpi phone, 4 x the pixels on an iPad).

### Fixed

Found running every engine's checks on Android:

- Google: apps no longer stop when a Google map is created on devices with older Google Play services (`org.apache.http.legacy`, not required, in the library manifest); `hasLookAround` / `streetView.hasCoverage` work (the probe panorama was never started).
- Mapbox: clustered markers, `MarkerView` (added twice before its first layout; plain layout params in Mapbox's FrameLayout) and callouts no longer crash; `setViewport({ state: 'overview' })` no longer throws `IllegalAccessError`; `getNativeModels` exists on Android; overlay taps ignore off-screen projections; a location override set before following starts moves the follow camera.
- MapLibre: `getFeatureState`, `setFeatureState`, `removeFeatureState` and the offscreen `snapshot` command answer JSON.

Found running Google's photorealistic 3D map on a phone (Maps 3D SDK 0.2.0):

- Google 3D (Android): the initial camera, models, markers, polylines and polygons were given to the SDK before its map was ready and were lost (the map stayed on the whole Earth, with no models); they are applied once the map is ready, including an `initialCamera` that arrives after `google.mode: '3d'`. `getCamera`, `getCamera3d` and relative `flyTo` / `setCamera3d` read the camera set in code (the SDK reports only gestures), camera changes made in code reach `onCameraChange`, and `map3dReady` fires once instead of on every loading-progress update.
- Cesium: without terrain, the camera centre and distance (`getCamera`, `getVisibleRegion`, `pointForCoordinate`, `cameraChange`) are measured on the ellipsoid, not on the globe's loading tiles, which sag up to tens of kilometres below it until finer tiles arrive (on a slow phone, `getCamera` read 3 to 30 km for a 1.1 km camera for several seconds after the map was ready).

## [0.4.0] - 2026-10-06

### Added

- Terrain height. MapKit does not expose it, so munim-maps reads the free public Terrarium elevation tiles on AWS (zoom 14, bilinear, cached in memory and on disk, one request per tile at a time):
  - `altitudeReference: 'sea'` on models and paths: `altitude` is metres above sea level, such as a phone's GPS altitude, and the ground height there is taken off natively. The model shows once its tile has loaded; moving models load the tiles along their keyframes ahead of time.
  - `followTerrain` on `MapModelLayer` and `MunimMapView` (`followsTerrain` in Swift): on satellite imagery with realistic elevation, where MapKit draws real 3D terrain, models, paths and zones stay on the mountains instead of at the height of the ground at the map's centre. Models above sea level always follow the terrain.
  - `groundElevation(coordinates)`: the height of the ground above sea level, from JavaScript, and `MunimTerrain.shared.groundElevations(for:)` in Swift.
- `MapModelLayer` is tested over expo-maps' `AppleMaps.View` (SwiftUI `Map`) on device: it finds the `MKMapView` inside, and the self-test measures it within 1.6 points at three zoom levels.
- Example: Yosemite in 3D with heights above sea level (`munimmapsexample://terrain`), models over expo-maps (`munimmapsexample://expomaps`), and terrain and expo-maps checks in the self-test.
- MapKit parity on `MunimMapView`:
  - `userTrackingMode="followWithHeading"` is handed to MapKit, which owns the following (heading beam included, nothing recentres from JavaScript); `onUserTrackingModeChange` reports when MapKit drops it after a pan or zoom, or the tracking button changes it. Camera moves from code end tracking the same way. Location access is requested when needed. The old `'follow-with-heading'` spelling still works.
  - Controls: `compassVisibility` and `scaleVisibility` (`adaptive`, `visible`, `hidden`), `showsUserTrackingButton`, `pitchButtonVisibility` (iOS 17+), and standalone `MapCompass`, `MapScale` and `MapUserTrackingButton` that drive the map with the same `mapScope`.
  - `selectionAccessory`: Apple's place card for tapped places (`MKSelectionAccessory`, iOS 18+), and `mapItemForFeature(id)` for the full place behind `onMapFeaturePress`.
  - Markers: `displayPriority`, `collisionMode`, `titleVisibility` / `subtitleVisibility`, SF Symbol glyphs (`glyphSymbol`, `selectedGlyphSymbol`), `glyphColor`, `animatesWhenAdded`, callout buttons and pictures (`calloutLeft`, `calloutRight`, `onCalloutAccessoryPress`) and `calloutDetail`.
  - `clusterStyles` (balloon colour, `{count}` glyph and title) and `onClusterPress` with the member ids.
  - `<MarkerView>`: React Native views as markers, drawn into a real MapKit marker (`tracksViewChanges` for live content).
  - Overlays: gradient polylines (`strokeColors`, `strokeColorLocations`), `lineJoin`, `strokeStart` / `strokeEnd` (updated in place, to animate a route), `level` (`aboveRoads`, `aboveLabels`) on every overlay, and `onOverlayPress` with `tappable` hit-testing for polylines, polygons and circles (`overlayAtPoint(point)` on the ref).
  - `pointsOfInterest` accepts short category names such as `'cafe'`.
- `<LookAroundView>`: Apple's Look Around embedded in your layout (`coordinate` or `mapItemId`, `showsRoadLabels`, `pointsOfInterest`, `navigationEnabled`, `badgePosition`, `onSceneChange`, `onFullScreenChange`).
- MapKit services, no map needed: `searchPlaces`, `createSearchCompleter` (autocomplete, resolved to places), `pointsOfInterest`, `directions` and `eta` (transport types, alternates, dates, avoiding tolls and highways, steps), `geocode` and `reverseGeocode` (iOS 26 `MKGeocodingRequest` / `MKReverseGeocodingRequest`, `CLGeocoder` before), `mapItem(id)`, `openInMaps`, `mapSnapshot`, `hasLookAround`, `lookAroundSnapshot`, `formatDistance`, and `routePolyline` to draw a route.
- Example: a MapKit screen with all of it (`munimmapsexample://parity`, `/follow`, `/callout`) and 16 more self-test checks (services, overlay hit-testing, `MarkerView`, user tracking).

### Fixed

- The self-test's render check looked at one pixel in the middle of each model, which fell between the beams of the lattice Starbase tower at "close, pitched 70, heading 315" (on both `MunimMapView` and react-native-maps). It now looks for the model's pixels anywhere in its projected bounding box; alignment there was always within 1.7 points.
- Updating markers no longer re-configures unchanged ones, which closed an open callout.

### Changed

- The vehicle catalogue is rebuilt to the jets' level of detail. Bodies are skinned through measured cross-sections, wings and tails are airfoil sections, and windows, seams, lights, stripes and markings are laid onto the skin, so they follow its curves instead of sitting on it as flat boxes:
  - Cars: beltline creases, flush glass split by the pillars, door seams and handles, lamps, grilles and bumpers on the body, arch-cut wheel openings and dished alloy wheels; the convertible has an open cabin.
  - Vans, trucks and buses: fitted windscreens and windows, sliding and swing doors, arch flares, DOT tape and roll-up doors; a long-hood semi tractor with a chrome grille and air cleaners, a crew-cab pumper, a 40 ft city bus and a conventional school bus.
  - Motorcycles: twin-spar, cradle and perimeter frames, swingarms, forks through triple clamps, round-profile tyres on cast or laced wheels with discs, an inline-four, a finned V-twin and a single, exhausts and lofted bodywork; a step-through scooter.
  - Boats: deep-V hulls with chines; a bowrider with an outboard, a 33 ft sloop, a 35 m superyacht and a personal watercraft.
  - Aircraft: airliners with winglets, nacelles, window rows and gear (`plane-widebody` is now its own twin-aisle, not a scaled narrow-body), a business jet with a T-tail, a Cessna 172-style high wing and a Bell 407-style helicopter.
  - Rail: a two-section tram and a high-speed train with a sculpted nose, bogies and pantographs.
  - Rockets: the Space Shuttle orbiter (double delta, tiles, OMS pods, main engines) now faces the front of the stack; Falcon 9 and Saturn V gain engines, legs, grid fins, fins and paint patterns.
- Vehicle models share vertices across their markings and drop body sections that add no shape, so the jets are about 40% lighter; the whole catalogue is 15 MB.

## [0.3.0] - 2026-10-06

### Added

- `MunimMapView` is now a full MapKit map, so apps no longer need react-native-maps on iOS: markers (pins, balloons with glyphs, images, round avatars with ring and corner badges, label pills, dots) with clustering, dragging, callouts and z-order; polylines (dashed, geodesic), polygons with holes, circles and tile overlays; point-of-interest filters, traffic, compass, scale, user location and tracking modes, gesture switches, camera distance limits and boundaries, map padding and tappable map features.
- `MunimMapView` events and methods: `onMapReady`, `onPress`, `onLongPress`, `onCameraMove`, `onCameraChange`, marker and callout events, `onUserLocationChange`, `onMapFeaturePress`; `setCamera`, `animateCamera`, `getCamera`, `setRegion`, `getVisibleRegion`, `fitToCoordinates`, `fitToMarkers`, `pointForCoordinate`, `coordinateForPoint`, `selectMarker`, `deselectMarker`, `takeSnapshot`, `addressForCoordinate`, `hasLookAround`, `openLookAround`.
- `globe`: the standard map becomes a globe when zoomed far out, like Apple Maps. It uses a MapKit switch that is not public API; see the README.
- Models, labels, stems and zones are placed on the sphere whenever MapKit draws a globe (the standard map with `globe`, or `hybrid` / `imagery` with realistic elevation), and hidden when they go round the far side.
- `paths`: lines drawn in 3D, a fixed number of points wide, at any height and on the globe (orbits, flight paths). They also work over react-native-maps.
- `occlusion="buildings"`: models are hidden behind buildings, using OpenStreetMap footprints and heights from vector tiles around the camera (OpenFreeMap by default, or `buildingTilesUrl`). Avatars, labels and stems stay visible.
- glTF 2.0 models (`.glb`, `.gltf`): PBR materials and textures, skins and the first animation, from bundles, URLs (with their buffers and images) or files. PLY, STL and Alembic files load through Model I/O alongside OBJ.
- `effect`: particle effects, `exhaust` (a methane engine plume with shock diamonds, sized to the model and stopping at the ground), `smoke` (a launch-pad cloud) and `contrail` (trails left in the sky), with `effectIntensity` to throttle them.
- `occluder`: a model that draws nothing but hides other models behind it, for stand-ins such as a bridge's railings and towers.
- `effectOrigins`: where an effect starts on a model, such as one contrail per engine.
- `motion` on models and `flyCamera` on `MunimMapView`: keyframes interpolated natively every frame on one shared clock, so moving models and camera moves stay smooth and locked to the map whatever JavaScript is doing. `animateCamera` now steps the camera the same way instead of a UIKit animation, during which MapKit reported the destination camera and models slid.
- The four fighter jets are rebuilt from measured three-view drawings, with intakes, control surfaces, nozzles, canopies, camouflage and markings.
- Seven spacecraft in the vehicle catalogue: the ISS, a Starlink satellite, Hubble, a GPS III satellite, a 3U CubeSat, Crew Dragon and the James Webb Space Telescope.
- Starbase: `starbase-tower` (the launch tower with its chopsticks and quick-disconnect arm) and `starbase-mount` (the orbital launch mount), and a rebuilt `rocket-starship` with grid fins, chines, the hot-staging ring, 33 Raptors and the ship's heat shield and flaps (57 models).
- `realisticElevation` on `MapModelLayer`: keeps a map library's flat style on realistic elevation.
- Swift Package Manager: the `MunimMaps` and `MunimMapsVehicles` products bring `MunimMapKitView`, the SwiftUI `MunimMap` and `MunimModelLayer` to native apps without React Native.
- Example: satellites orbiting the globe (`munimmapsexample://orbit`), cities on the globe, scripted demo shots (`munimmapsexample://demo/<shot>`, with traffic on real Chicago streets from OpenStreetMap and a GLB sample), and globe checks in the self-test.

### Fixed

- Badges longer than the picture (`Floor 103`) were cut off; the badge now widens to fit.
- Geodesic polylines crashed: `MKGeodesicPolyline`'s initialiser never returns a subclass, so the overlay's own properties were written past the end of the object.

## [0.2.0] - 2026-10-05

### Added

- Vehicle catalogue in `munim-maps/vehicles`: 48 detailed models (13 cars including EV, off-roader, supercar, pickup, taxi and police; vans, trucks, fire engine and buses; bikes, scooters and motorcycles; tram and high-speed train; boats; airliners, business jet, prop plane, F-16, F-22, F-35, YF-23, helicopter, hot air balloon; Starship, Falcon 9, Saturn V and the Space Shuttle), generated by `scripts/vehicles/make-vehicles.swift`.
- `tint`: recolours a model's paint (materials named `paint…`) at runtime.
- Avatar models: `image` draws a round picture that always faces the camera, with `imageBorder` and a `badge` pill (such as `5F`), sized in points by `screenSize`.
- `stem`: a line from the ground up to a floating model, with a dot on the ground, for people on upper floors.
- `lift`: raises a model by a number of points at any zoom, to float an avatar over a vehicle.
- `label`: a text pill floating above any model.
- `gem` shape, for power-ups.
- `zones`: circles or polygons drawn as see-through walls with solid top and bottom edges.
- Example: friends on Chicago skyscrapers, the vehicle catalogue with tints, power-ups and zones, an Orbit toggle, and a lag test (`munimmapsexample://lagtest`).

### Fixed

- Models trailed the map by a frame or more while it moved, and stayed slightly off once it stopped. SceneKit's transaction is now flushed before each frame, and frames are presented straight from the GPU. Mid-animation the models now stay within 0.2 px of MapKit's own overlays.
- Screen-size models no longer redraw every frame while the map is still.
- Badge pills stay readable on light rings.

## [0.1.0] - 2026-10-05

### Added

- `MapModelLayer`: draws 3D models over an existing MapKit map, such as `react-native-maps`' `MapView` on iOS, found by `testID` or as the nearest map on screen.
- `MunimMapView`: a MapKit map with models built in, with `standard`, `muted`, `hybrid` and `imagery` styles, flat or realistic elevation, and `setCamera` / `getCamera`.
- Models from USDZ, USD, SCN or OBJ files (bundled, `file://` or cached `http(s)://`) or built-in shapes, with altitude, heading, scale, spin, embedded animations, screen-constant sizing, ground shadows and day/night lighting.
- Camera matching that measures MapKit's focal length from the map itself, and same-frame rendering through a pre-commit run-loop observer.
- `onModelPress` taps and `measureAlignment()` for checking the drawing against MapKit.
