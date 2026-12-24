package com.munimmaps.engines.maplibre

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import org.json.JSONObject
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.FillLayer
import org.maplibre.android.style.layers.Layer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.RasterLayer
import org.maplibre.android.style.layers.SymbolLayer

/**
 * What is drawn over the 3D models on Android: `aboveModels` markers and
 * `maplibre.layersAboveModels`. The models are on a view of their own over
 * the map, so nothing in the map can be over them; a second, see-through map
 * above that view, moved with the first one's camera, draws only the chosen
 * layers. It exists only while there are some.
 *
 * The first map keeps the same layers, at the top of its style and too faint
 * to see ([fade]): they still take their place in its collisions (labels
 * under them make room, as for any symbol at the top of the style) and still
 * answer taps and `queryRenderedFeatures`.
 */
internal class MapLibreAboveModels(
  private val context: Context,
  private val imageMissing: (Style, String) -> Boolean,
) {
  /** Over the models' view; never takes touches. */
  val view: View get() = frame

  @SuppressLint("ViewConstructor")
  private val frame = object : FrameLayout(context) {
    override fun dispatchTouchEvent(event: MotionEvent) = false
  }.apply {
    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
  }
  private var mapView: MapView? = null
  private var map: MapLibreMap? = null
  private var started = false
  private var generation = 0
  private var pending: Pair<String, (Style) -> Unit>? = null

  /** The loaded style, while the map is shown. */
  var style: Style? = null
    private set

  /** Whether the map exists (its style may still be loading). */
  val isShown: Boolean get() = mapView != null

  /** Loads a style (JSON) into the map, making the map when there is none. */
  fun load(json: String, pixelRatio: Float, base: MapLibreMap, loaded: (Style) -> Unit) {
    generation += 1
    style = null
    pending = json to loaded
    if (mapView == null) {
      val options = MapLibreMapOptions.createFromAttributes(context)
        .textureMode(true)
        .translucentTextureSurface(true)
        .foregroundLoadColor(Color.TRANSPARENT)
        .compassEnabled(false)
        .logoEnabled(false)
        .attributionEnabled(false)
        .scrollGesturesEnabled(false)
        .zoomGesturesEnabled(false)
        .rotateGesturesEnabled(false)
        .tiltGesturesEnabled(false)
        .doubleTapGesturesEnabled(false)
        .quickZoomGesturesEnabled(false)
      if (pixelRatio > 0) options.pixelRatio(pixelRatio)
      val view = MapView(context, options)
      mapView = view
      frame.addView(view, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
      view.onCreate(null)
      view.addOnStyleImageMissingListener { id -> style?.let { imageMissing(it, id) } }
      if (started) {
        view.onStart()
        view.onResume()
      }
      view.getMapAsync { map ->
        if (mapView !== view) return@getMapAsync
        this.map = map
        map.setMaxPitchPreference(85.0)
        follow(base)
        loadPending()
      }
    } else {
      loadPending()
    }
  }

  private fun loadPending() {
    val map = map ?: return
    val (json, loaded) = pending ?: return
    pending = null
    val current = generation
    map.setStyle(Style.Builder().fromJson(json)) { style ->
      if (current != generation || mapView == null) return@setStyle
      this.style = style
      loaded(style)
    }
  }

  /** Moves the camera to the first map's. */
  fun follow(base: MapLibreMap) {
    map?.moveCamera(CameraUpdateFactory.newCameraPosition(base.cameraPosition))
  }

  fun start() {
    started = true
    mapView?.onStart()
    mapView?.onResume()
  }

  fun stop() {
    started = false
    mapView?.onPause()
    mapView?.onStop()
  }

  /** Takes the map away; [load] makes a new one. */
  fun clear() {
    val view = mapView ?: return
    generation += 1
    pending = null
    style = null
    map = null
    mapView = null
    frame.removeView(view)
    if (started) {
      view.onPause()
      view.onStop()
    }
    view.onDestroy()
  }

  companion object {
    /** Not 0: MapLibre leaves layers it need not draw out of placement and queries. */
    const val FAINT = 0.001f

    /** A style with nothing in it, for markers alone (their pictures are added). */
    val EMPTY_STYLE: String = JSONObject()
      .put("version", 8)
      .put("sources", JSONObject())
      .put("layers", org.json.JSONArray())
      .toString()

    /** Makes a layer of the first map too faint to see. False for kinds that cannot be. */
    fun fade(layer: Layer): Boolean {
      when (layer) {
        is SymbolLayer -> layer.setProperties(PropertyFactory.iconOpacity(FAINT), PropertyFactory.textOpacity(FAINT))
        is CircleLayer -> layer.setProperties(PropertyFactory.circleOpacity(FAINT), PropertyFactory.circleStrokeOpacity(FAINT))
        is LineLayer -> layer.setProperties(PropertyFactory.lineOpacity(FAINT))
        is FillLayer -> layer.setProperties(PropertyFactory.fillOpacity(FAINT))
        is RasterLayer -> layer.setProperties(PropertyFactory.rasterOpacity(FAINT))
        else -> return false
      }
      return true
    }
  }
}
