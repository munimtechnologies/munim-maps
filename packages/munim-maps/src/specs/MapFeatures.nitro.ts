import type { MapCoordinate } from './MapModelLayer.nitro'

/**
 * Native map features for `MunimMapView`: markers, shapes and tile
 * overlays, everything react-native-maps draws on iOS, as plain data.
 *
 * Every field is required so no optional struct or enum crosses the bridge
 * (margelo/nitro#1319); the JavaScript wrapper fills the defaults.
 */

/**
 * - `pin`: the classic MapKit pin.
 * - `marker`: MapKit's balloon marker, with `glyph` text or emoji inside.
 * - `image`: a picture from `imageUri`, `imageSize` points wide.
 * - `avatar`: a round picture with a ring and corner badges.
 * - `label`: a text pill (`title`).
 * - `dot`: a small filled circle.
 */
export type MarkerStyle =
  'pin' | 'marker' | 'image' | 'avatar' | 'label' | 'dot'

/** `adaptive`: MapKit shows it when it is useful (the compass while the map is rotated, the scale while zooming, a title when there is room). */
export type FeatureVisibility = 'adaptive' | 'visible' | 'hidden'

/** How a marker avoids its neighbours when MapKit hides overlapping ones. */
export type MarkerCollisionMode = 'rectangle' | 'circle' | 'none'

/**
 * A button or picture at one end of a marker's callout:
 * `detail` and `info` are UIKit's buttons, `button` a text or SF Symbol
 * button, `image` a picture (`imageUri`) or SF Symbol that is not a button.
 */
export type CalloutAccessoryKind =
  'none' | 'detail' | 'info' | 'button' | 'image'

export interface NativeCalloutAccessory {
  kind: CalloutAccessoryKind
  text: string
  /** SF Symbol name. */
  symbol: string
  imageUri: string
  color: string
}

export type CalloutAccessorySide = 'left' | 'right'

export interface CalloutAccessoryEvent {
  id: string
  side: CalloutAccessorySide
}

export interface ClusterPressEvent {
  clusteringId: string
  /** Ids of the markers in the cluster, comma-separated. */
  markerIds: string
  latitude: number
  longitude: number
}

/** The look of a cluster of markers sharing `clusteringId`. */
export interface NativeClusterStyle {
  clusteringId: string
  /** Balloon colour. */
  color: string
  glyphColor: string
  /**
   * Text in the balloon; `{count}` is the number of markers. Empty shows the
   * count. (MapKit draws no glyph images on cluster balloons, so no SF Symbol.)
   */
  glyph: string
  /** Title under the balloon; `{count}` is the number of markers. */
  title: string
  subtitle: string
  displayPriority: number
}

export type MarkerBadgePosition =
  'top-left' | 'top-right' | 'bottom-left' | 'bottom-right' | 'bottom'

/** A small pill on an avatar or image marker, such as `5F` or an emoji. */
export interface MarkerBadge {
  text: string
  position: MarkerBadgePosition
  /** Pill colour; empty for near-black. */
  color: string
  /** Text colour; empty for white. */
  textColor: string
}

export interface NativeMarker {
  id: string
  latitude: number
  longitude: number
  title: string
  subtitle: string
  style: MarkerStyle
  /** Pin, balloon, dot or label colour. */
  color: string
  /** Text or emoji in a `marker` balloon. */
  glyph: string
  /** `file://`, absolute path or `http(s)://` PNG/JPEG for `image` and `avatar`. */
  imageUri: string
  /** Width in points for `image`, diameter for `avatar` and `dot`. */
  imageSize: number
  borderColor: string
  /** Ring width in points. */
  borderWidth: number
  badges: MarkerBadge[]
  /** Anchor in the marker image, 0...1 (0.5, 1 is the bottom centre). */
  anchorX: number
  anchorY: number
  zIndex: number
  draggable: boolean
  /** Markers with the same id merge into a count when they overlap. */
  clusteringId: string
  /** Show MapKit's callout with the title and subtitle on tap. */
  calloutEnabled: boolean
  /** Fade the marker, 0...1. */
  opacity: number
  visible: boolean
  /** 0...1000: MapKit hides lower ones first where markers overlap (1000 never hides). */
  displayPriority: number
  collisionMode: MarkerCollisionMode
  /** `marker` style: when the title and subtitle show under the balloon. */
  titleVisibility: FeatureVisibility
  subtitleVisibility: FeatureVisibility
  /** `marker` style: SF Symbol in the balloon, and while selected. */
  glyphSymbol: string
  selectedGlyphSymbol: string
  glyphColor: string
  /** `marker` style: MapKit's drop-in animation. */
  animatesWhenAdded: boolean
  leftCalloutAccessory: NativeCalloutAccessory
  rightCalloutAccessory: NativeCalloutAccessory
  /** Several lines of text in the callout, in place of the subtitle. */
  calloutDetail: string
  /**
   * Glide to a new coordinate over this many ms (0 = jump), drawn natively
   * every frame.
   */
  animationDuration: number
  /** Degrees clockwise: from the screen's up, or from north when `flat`. */
  rotation: number
  /** Lie on the map: turn (and tilt, where the engine can) with it. */
  flat: boolean
  /** Draw over 3D models instead of being covered by them. */
  aboveModels: boolean
}

export type LineCap = 'round' | 'butt' | 'square'
export type LineJoin = 'round' | 'bevel' | 'miter'

/**
 * Where an overlay sits in MapKit's layers: `aboveRoads` (under labels and
 * buildings, the default for tile overlays) or `aboveLabels`.
 */
export type OverlayLevel = 'aboveRoads' | 'aboveLabels'

export interface NativePolyline {
  id: string
  coordinates: MapCoordinate[]
  strokeColor: string
  strokeWidth: number
  /** Dash and gap lengths in points, alternating; empty for a solid line. */
  dashPattern: string
  /** Follow the curve of the Earth between points. */
  geodesic: boolean
  lineCap: LineCap
  zIndex: number
  /** Colours along the line, comma-separated, for a gradient (MKGradientPolylineRenderer). */
  strokeColors: string
  /** Where each of `strokeColors` sits, 0...1, comma-separated; empty spaces them evenly. */
  strokeColorLocations: string
  lineJoin: LineJoin
  /** Draw only this part of the line, 0...1 (animate a route being drawn). */
  strokeStart: number
  strokeEnd: number
  level: OverlayLevel
  /** Taps on it fire `onOverlayPress`. */
  tappable: boolean
}

export interface OverlayPressEvent {
  id: string
  /** `polyline`, `polygon` or `circle`. */
  kind: string
  latitude: number
  longitude: number
}

export interface NativePolygon {
  id: string
  coordinates: MapCoordinate[]
  /** Cut-outs, each a ring of coordinates. */
  holes: MapCoordinate[][]
  strokeColor: string
  fillColor: string
  strokeWidth: number
  dashPattern: string
  zIndex: number
  lineJoin: LineJoin
  level: OverlayLevel
  tappable: boolean
  /** Glide to new coordinates over this many ms (0 = jump). */
  animationDuration: number
}

export interface NativeCircle {
  id: string
  latitude: number
  longitude: number
  /** Metres. */
  radius: number
  strokeColor: string
  fillColor: string
  strokeWidth: number
  dashPattern: string
  zIndex: number
  level: OverlayLevel
  tappable: boolean
  /** Glide to a new centre and radius over this many ms (0 = jump). */
  animationDuration: number
}

export interface NativeTileOverlay {
  id: string
  /** `https://tile.example.com/{z}/{x}/{y}.png`. */
  urlTemplate: string
  /** Hide Apple's map under the tiles (your own base map). */
  replacesMap: boolean
  minimumZoom: number
  maximumZoom: number
  opacity: number
  zIndex: number
  level: OverlayLevel
}

export interface MapPoint {
  x: number
  y: number
}

export interface MapRegion {
  latitude: number
  longitude: number
  latitudeDelta: number
  longitudeDelta: number
}

export interface MapPressEvent {
  latitude: number
  longitude: number
  x: number
  y: number
}

export interface MarkerDragEvent {
  id: string
  latitude: number
  longitude: number
}

export interface UserLocationEvent {
  latitude: number
  longitude: number
  /** Metres above sea level. */
  altitude: number
  horizontalAccuracy: number
  verticalAccuracy: number
  /** Degrees, or -1 when unknown. */
  heading: number
  /** Metres per second, or -1 when unknown. */
  speed: number
}

/** A place on Apple's map that the user tapped (`selectableMapFeatures`). */
export interface MapFeatureEvent {
  title: string
  latitude: number
  longitude: number
  /** `pointOfInterest`, `territory` or `physicalFeature`. */
  kind: string
  /** The point-of-interest category, such as `MKPOICategoryCafe`, or empty. */
  category: string
  /** For `mapItemForFeature`. */
  id: string
}

export interface MapAddress {
  name: string
  street: string
  city: string
  region: string
  postalCode: string
  country: string
  countryCode: string
  formatted: string
  /** iOS 26 `MKAddress.shortAddress`, or the street and city. */
  shortAddress: string
  /** The whole address on several lines, as on an envelope (iOS 26 `MKAddress.fullAddress`); elsewhere `formatted`. */
  fullAddress: string
  /** The city with what tells it apart, such as `Cupertino, CA` (iOS 26 `cityWithContext`); elsewhere the city and region. */
  cityWithContext: string
}

/** A place from Apple Maps: a point of interest, an address or a feature. */
export interface MapItem {
  /** `MKMapItem.Identifier` (iOS 18+), stable between launches; empty when Apple has none. */
  identifier: string
  name: string
  phoneNumber: string
  url: string
  /** `MKPOICategory…` raw value, or empty. */
  category: string
  /** IANA time zone, such as `America/Chicago`, or empty. */
  timeZone: string
  latitude: number
  longitude: number
  address: MapAddress
  isCurrentLocation: boolean
}
