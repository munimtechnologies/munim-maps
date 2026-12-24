import MapKit
import Metal
import QuartzCore
import SceneKit
import UIKit
import simd

/// The view a renderer draws into. It never takes touches, so the map under
/// it keeps every gesture.
final class MapModelHostView: UIView {
  var onWindowChange: (() -> Void)?
  var onLayout: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = true
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    onWindowChange?()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}

/// Draws 3D models over a map, matching its camera.
///
/// The map can be any engine's: the renderer only reads `MapCameraState`
/// from a `MapCameraSource` (MapKit's is `MapKitCameraSource`) and never
/// looks at the engine's view beyond its frame and taps.
///
/// The models are rendered by SceneKit into a Metal layer that lies exactly
/// over the map. The SceneKit camera is rebuilt from the map's camera at the
/// end of each run-loop pass (an observer that runs just before Core
/// Animation commits), SceneKit's transaction is flushed so the frame really
/// uses those positions, and the drawable is presented straight from the
/// GPU. Measured against MapKit's own overlays mid-animation, the models land
/// in the same frame as the map.
final class MapModelRenderer: NSObject, UIGestureRecognizerDelegate {
  let hostView: MapModelHostView

  /// A tap on the map, in its coordinates. Not for sources that handle taps
  /// themselves (`MapCameraSource.handlesModelTaps`).
  var onTap: ((CGPoint) -> Void)?
  var onError: ((String) -> Void)?
  /// Runs at the start of every frame pass, before anything is drawn.
  var beforeFrame: (() -> Void)?

  var lighting: MunimLighting = .auto {
    didSet { setNeedsRender() }
  }

  var maxCameraDistance: Double = 50_000 {
    didSet { setNeedsRender() }
  }

  /// Where the camera comes from. Held weakly: an engine usually owns the
  /// layer that owns this renderer.
  private(set) weak var source: MapCameraSource?
  /// Keeps a source the renderer made itself (`attach(to: MKMapView)`).
  private var ownedSource: MapCameraSource?

  /// The MapKit map, when the source is one.
  var mapView: MKMapView? { (source as? MapKitCameraSource)?.mapView }

  /// Set by an engine that draws the scene inside its own map, below some of
  /// its layers (`encode(into:size:)` from the map's render pass), instead of
  /// in this renderer's layer over the map. Called when the scene changed and
  /// the map has to draw again; camera moves redraw the map by themselves.
  var requestMapDraw: (() -> Void)? {
    didSet {
      guard (requestMapDraw == nil) != (oldValue == nil) else { return }
      if requestMapDraw != nil { clearDrawable() } else { mapTexture = nil }
      lastRendered = nil
      setNeedsRender()
    }
  }
  /// The scene as drawn for the engine's own map (`encode(into:size:)`).
  private var mapTexture: MTLTexture?

  private let metalLayer = CAMetalLayer()
  private let device: MTLDevice?
  private let commandQueue: MTLCommandQueue?
  private let sceneRenderer: SCNRenderer?
  private let scene = SCNScene()
  private let cameraNode = SCNNode()
  private let modelsRoot = SCNNode()
  /// On the globe, the Earth itself: drawn into depth only, so models on
  /// the far side are hidden behind it.
  private let earthOccluder = SCNNode()
  let buildings = BuildingOccluder()
  private let ambientLight = SCNNode()
  private let sunLight = SCNNode()

  private var entries: [String: Entry] = [:]
  private var zoneEntries: [String: ZoneEntry] = [:]
  private let zonesRoot = SCNNode()
  private var pathEntries: [String: PathEntry] = [:]
  private let pathsRoot = SCNNode()
  private var tapRecognizer: UITapGestureRecognizer?
  private var displayLink: CADisplayLink?
  private var commitObserver: CFRunLoopObserver?
  private var lastRendered: MapCameraState?
  private var lastSnapshot: MapCameraState?
  private var needsRender = true
  private var animationsActive = false
  private var colorTexture: MTLTexture?
  private var depthTexture: MTLTexture?
  private var reportedRenderError = false
  private var nightLighting = false
  /// Keeps models whose altitude is above the ground on MapKit's 3D
  /// terrain (see `MunimModelLayer.followsTerrain`).
  var followsTerrain = false {
    didSet {
      refreshTerrainUse()
      setNeedsRender()
    }
  }
  /// Whether anything needs terrain heights: a model or path above sea
  /// level, or `followsTerrain`.
  private var usesTerrain = false
  /// Ground height at the camera's centre the last time it was known.
  private var lastCenterGround: Double?
  private var reportedTerrainError = false
  private var terrainObservers: [NSObjectProtocol] = []

  private static let sampleCount = 4

  init(hostView: MapModelHostView) {
    self.hostView = hostView
    device = MTLCreateSystemDefaultDevice()
    commandQueue = device?.makeCommandQueue()
    sceneRenderer = device.map { SCNRenderer(device: $0, options: nil) }
    super.init()
    buildings.onChange = { [weak self] in self?.setNeedsRender() }
    buildings.onError = { [weak self] message in self?.onError?(message) }
    let center = NotificationCenter.default
    terrainObservers = [
      center.addObserver(forName: MunimTerrain.didLoadTileNotification, object: nil, queue: .main) { [weak self] _ in
        guard let self, self.usesTerrain else { return }
        self.setNeedsRender()
      },
      center.addObserver(forName: MunimTerrain.didFailNotification, object: nil, queue: .main) { [weak self] note in
        guard let self, self.usesTerrain, !self.reportedTerrainError else { return }
        self.reportedTerrainError = true
        self.onError?(note.userInfo?["message"] as? String ?? "Could not load terrain")
      },
    ]

    metalLayer.device = device
    metalLayer.pixelFormat = .bgra8Unorm_srgb
    metalLayer.isOpaque = false
    metalLayer.framebufferOnly = true
    metalLayer.allowsNextDrawableTimeout = true
    metalLayer.backgroundColor = UIColor.clear.cgColor
    hostView.layer.addSublayer(metalLayer)

    let camera = SCNCamera()
    camera.automaticallyAdjustsZRange = false
    cameraNode.camera = camera
    scene.rootNode.addChildNode(cameraNode)
    scene.rootNode.addChildNode(modelsRoot)
    scene.rootNode.addChildNode(zonesRoot)
    scene.rootNode.addChildNode(pathsRoot)

    // A little inside the real radius so models on the ground never sink
    // into it, and finely divided so the edge of the Earth stays true.
    let sphere = SCNSphere(radius: CGFloat(MapCameraState.earthRadius * 0.9995))
    sphere.segmentCount = 192
    let occluderMaterial = SCNMaterial()
    occluderMaterial.colorBufferWriteMask = []
    occluderMaterial.lightingModel = .constant
    sphere.materials = [occluderMaterial]
    earthOccluder.geometry = sphere
    earthOccluder.renderingOrder = -100
    earthOccluder.castsShadow = false
    earthOccluder.isHidden = true
    scene.rootNode.addChildNode(earthOccluder)
    scene.rootNode.addChildNode(buildings.root)

    ambientLight.light = SCNLight()
    ambientLight.light?.type = .ambient
    scene.rootNode.addChildNode(ambientLight)

    let sun = SCNLight()
    sun.type = .directional
    sun.castsShadow = false
    sunLight.light = sun
    // Afternoon sun from the south-west.
    sunLight.simdOrientation = simd_quatf(angle: -.pi / 4, axis: SIMD3(0, 1, 0))
      * simd_quatf(angle: -.pi / 3, axis: SIMD3(1, 0, 0))
    scene.rootNode.addChildNode(sunLight)

    scene.lightingEnvironment.contents = MapModelNodes.environmentImage
    applyLighting(night: false)

    if let sceneRenderer {
      sceneRenderer.scene = scene
      sceneRenderer.pointOfView = cameraNode
      sceneRenderer.autoenablesDefaultLighting = false
      sceneRenderer.isPlaying = true
      sceneRenderer.loops = true
    }
  }

  deinit {
    stopFrameLoop()
    for observer in terrainObservers { NotificationCenter.default.removeObserver(observer) }
  }

  // MARK: Attaching

  var isAttached: Bool { source?.cameraView != nil }

  func attach(to mapView: MKMapView) {
    if self.mapView === mapView { return }
    let source = MapKitCameraSource(mapView: mapView)
    attach(to: source)
    ownedSource = source
  }

  func attach(to source: MapCameraSource) {
    if self.source === source { return }
    detach()
    self.source = source

    if !source.handlesModelTaps, let view = source.cameraView {
      let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
      tap.cancelsTouchesInView = false
      tap.delaysTouchesEnded = false
      tap.delegate = self
      view.addGestureRecognizer(tap)
      tapRecognizer = tap
    }

    if device == nil || sceneRenderer == nil {
      onError?("Metal is not available on this device, so munim-maps cannot draw models")
    }
    lastRendered = nil
    setNeedsRender()
    updateFrameLoop()
  }

  func detach() {
    if let tapRecognizer {
      tapRecognizer.view?.removeGestureRecognizer(tapRecognizer)
    }
    tapRecognizer = nil
    source = nil
    ownedSource = nil
    stopFrameLoop()
    clearDrawable()
  }

  /// Starts or stops the per-frame work depending on whether there is
  /// anything on screen to keep in step with.
  func updateFrameLoop() {
    if source != nil, hostView.window != nil {
      startFrameLoop()
      setNeedsRender()
    } else {
      stopFrameLoop()
    }
  }

  private func startFrameLoop() {
    if displayLink == nil {
      let link = CADisplayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick))
      link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
      link.add(to: .main, forMode: .common)
      displayLink = link
    }
    if commitObserver == nil {
      // Core Animation commits at order 2,000,000; run just before it so the
      // map has already moved for this frame.
      let observer = CFRunLoopObserverCreateWithHandler(
        kCFAllocatorDefault,
        CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
        true,
        1_999_000
      ) { [weak self] _, _ in
        self?.renderIfNeeded()
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
      commitObserver = observer
    }
  }

  private func stopFrameLoop() {
    displayLink?.invalidate()
    displayLink = nil
    if let commitObserver {
      CFRunLoopRemoveObserver(CFRunLoopGetMain(), commitObserver, .commonModes)
      CFRunLoopObserverInvalidate(commitObserver)
    }
    commitObserver = nil
  }

  fileprivate func displayLinkFired() {
    // Waking the run loop every frame is enough: the commit observer then
    // checks whether the camera moved. Animated models redraw every frame.
    if animationsActive { needsRender = true }
  }

  func setNeedsRender() {
    needsRender = true
  }

  // MARK: Models

  func setModels(_ models: [MunimModel]) {
    var seen = Set<String>()
    for model in models {
      guard !seen.contains(model.id) else {
        onError?("Duplicate model id \"\(model.id)\"; only the first is drawn")
        continue
      }
      seen.insert(model.id)
      if let entry = entries[model.id] {
        entry.update(model, renderer: self)
      } else {
        let entry = Entry(model: model)
        entries[model.id] = entry
        entry.addNodes(to: modelsRoot)
        entry.update(model, renderer: self, force: true)
      }
    }
    for (id, entry) in entries where !seen.contains(id) {
      entry.removeNodes()
      entries[id] = nil
    }
    refreshAnimationState()
    refreshTerrainUse()
    setNeedsRender()
  }

  func setZones(_ zones: [MunimZone]) {
    var seen = Set<String>()
    for zone in zones where !seen.contains(zone.id) {
      seen.insert(zone.id)
      if let entry = zoneEntries[zone.id] {
        entry.update(zone)
      } else {
        let entry = ZoneEntry(zone: zone)
        zoneEntries[zone.id] = entry
        zonesRoot.addChildNode(entry.node)
      }
    }
    for (id, entry) in zoneEntries where !seen.contains(id) {
      entry.node.removeFromParentNode()
      zoneEntries[id] = nil
    }
    setNeedsRender()
  }

  func setPaths(_ paths: [MunimPath]) {
    var seen = Set<String>()
    for path in paths where !seen.contains(path.id) {
      seen.insert(path.id)
      if let entry = pathEntries[path.id] {
        entry.path = path
      } else {
        let entry = PathEntry(path: path)
        pathEntries[path.id] = entry
        pathsRoot.addChildNode(entry.node)
      }
    }
    for (id, entry) in pathEntries where !seen.contains(id) {
      entry.node.removeFromParentNode()
      pathEntries[id] = nil
    }
    refreshTerrainUse()
    setNeedsRender()
  }

  fileprivate func refreshAnimationState() {
    animationsActive = entries.values.contains { $0.isAnimating }
  }

  private func refreshTerrainUse() {
    usesTerrain = followsTerrain
      || entries.values.contains { $0.model.altitudeReference == .sea }
      || pathEntries.values.contains { $0.path.altitudeReference == .sea }
  }

  /// How the ground is drawn this frame.
  private func terrainFrame(for snapshot: MapCameraState) -> TerrainFrame {
    guard usesTerrain, snapshot.drawsTerrain else {
      return TerrainFrame(drawn: false, centerGround: nil, follow: followsTerrain)
    }
    // Engines draw 3D terrain around a camera centred on the ground at the
    // centre coordinate, so the scene's ground plane is at that height.
    if let ground = Self.groundHeight(latitude: snapshot.latitude, longitude: snapshot.longitude) {
      lastCenterGround = ground
    }
    return TerrainFrame(drawn: true, centerGround: lastCenterGround, follow: followsTerrain)
  }

  /// Height of the ground above sea level, for models placed above sea
  /// level, or nil until its terrain tile has loaded. Below sea level
  /// counts as sea level: the tiles carry the sea floor, and the map draws
  /// water at sea level.
  fileprivate static func groundHeight(latitude: Double, longitude: Double) -> Double? {
    MunimTerrain.shared
      .cachedGroundElevation(at: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
      .map { max(0, $0) }
  }

  fileprivate func reportError(_ message: String) {
    onError?(message)
  }

  // MARK: Rendering

  private func renderIfNeeded() {
    guard let source, let view = source.cameraView, hostView.window != nil, !hostView.isHidden else { return }
    beforeFrame?()
    // Nothing to draw: skip reading the camera, but clear what was drawn.
    if isEmpty {
      // Nothing to hide, so no need for buildings either.
      if lastRendered != nil {
        clearDrawable()
        requestMapDraw?()
      }
      return
    }
    guard let snapshot = source.cameraState(previous: lastSnapshot) else { return }
    lastSnapshot = snapshot

    let night = resolveNight(for: snapshot)
    if night != nightLighting {
      applyLighting(night: night)
      needsRender = true
    }

    if let requestMapDraw {
      // The map calls `encode` when it draws, for a moved camera too.
      if needsRender || snapshot != lastRendered {
        needsRender = false
        requestMapDraw()
      }
      return
    }

    if !needsRender, snapshot == lastRendered { return }
    needsRender = false
    lastRendered = snapshot
    render(snapshot, mapView: view)
  }

  private var isEmpty: Bool { entries.isEmpty && zoneEntries.isEmpty && pathEntries.isEmpty }

  /// Draws the scene into a texture of `size` pixels, with the map's own
  /// command buffer, for an engine that puts it between its map's layers.
  /// No encoder may be active on `commandBuffer`. The texture holds
  /// premultiplied, sRGB-encoded colour, like the layer over the map; nil
  /// when there is nothing to draw.
  func encode(into commandBuffer: MTLCommandBuffer, size: CGSize) -> MTLTexture? {
    guard let source, let device, let sceneRenderer, !isEmpty, commandBuffer.device === device,
          size.width >= 1, size.height >= 1,
          let snapshot = source.cameraState(previous: lastSnapshot)
    else { return nil }
    lastSnapshot = snapshot
    lastRendered = snapshot

    SCNTransaction.begin()
    SCNTransaction.disableActions = true
    updateScene(for: snapshot)
    SCNTransaction.commit()
    SCNTransaction.flush()

    ensureTargets(device: device, size: size)
    let width = Int(size.width)
    let height = Int(size.height)
    if mapTexture?.width != width || mapTexture?.height != height {
      let resolved = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: metalLayer.pixelFormat, width: width, height: height, mipmapped: false)
      resolved.usage = [.renderTarget, .shaderRead, .pixelFormatView]
      resolved.storageMode = .private
      mapTexture = device.makeTexture(descriptor: resolved)
    }
    guard let mapTexture, let pass = scenePass(resolvingTo: mapTexture) else { return nil }
    sceneRenderer.render(
      atTime: CACurrentMediaTime(),
      viewport: CGRect(origin: .zero, size: size),
      commandBuffer: commandBuffer,
      passDescriptor: pass)
    return mapTexture
  }

  /// A pass that draws the scene with 4x multisampling and resolves it.
  private func scenePass(resolvingTo texture: MTLTexture) -> MTLRenderPassDescriptor? {
    guard let colorTexture, let depthTexture else { return nil }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = colorTexture
    pass.colorAttachments[0].resolveTexture = texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .multisampleResolve
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.depthAttachment.texture = depthTexture
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.storeAction = .dontCare
    pass.depthAttachment.clearDepth = 1
    return pass
  }

  private func render(_ snapshot: MapCameraState, mapView: UIView) {
    guard let device, let commandQueue, let sceneRenderer else { return }

    let scale = hostView.window?.screen.scale ?? UIScreen.main.scale
    let frame = mapView.convert(mapView.bounds, to: hostView)
    let drawableSize = CGSize(
      width: (frame.width * scale).rounded(),
      height: (frame.height * scale).rounded())
    guard drawableSize.width >= 1, drawableSize.height >= 1 else { return }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if metalLayer.frame != frame { metalLayer.frame = frame }
    metalLayer.contentsScale = scale
    if metalLayer.drawableSize != drawableSize { metalLayer.drawableSize = drawableSize }
    CATransaction.commit()

    // SceneKit only hands node changes to its renderer when a transaction
    // flushes, normally at the end of the run loop. Flush now, or this frame
    // would draw the previous frame's positions (one frame behind the map,
    // and never catching up once the map stops).
    SCNTransaction.begin()
    SCNTransaction.disableActions = true
    updateScene(for: snapshot)
    SCNTransaction.commit()
    SCNTransaction.flush()

    guard let drawable = metalLayer.nextDrawable() else {
      // Try again on the next pass rather than leaving a stale frame up.
      needsRender = true
      return
    }
    ensureTargets(device: device, size: drawableSize)
    guard let pass = scenePass(resolvingTo: drawable.texture),
          let commandBuffer = commandQueue.makeCommandBuffer()
    else { return }

    sceneRenderer.render(
      atTime: CACurrentMediaTime(),
      viewport: CGRect(origin: .zero, size: drawableSize),
      commandBuffer: commandBuffer,
      passDescriptor: pass)
    // Present straight from the GPU, the way MapKit presents the map.
    // Presenting through the Core Animation transaction instead
    // (`presentsWithTransaction`) measured several frames behind the map.
    commandBuffer.present(drawable)
    commandBuffer.commit()
  }

  private func ensureTargets(device: MTLDevice, size: CGSize) {
    let width = Int(size.width)
    let height = Int(size.height)
    if let colorTexture, colorTexture.width == width, colorTexture.height == height { return }

    let color = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: metalLayer.pixelFormat, width: width, height: height, mipmapped: false)
    color.textureType = .type2DMultisample
    color.sampleCount = Self.sampleCount
    color.usage = .renderTarget
    color.storageMode = .memoryless
    colorTexture = device.makeTexture(descriptor: color)

    let depth = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
    depth.textureType = .type2DMultisample
    depth.sampleCount = Self.sampleCount
    depth.usage = .renderTarget
    depth.storageMode = .memoryless
    depthTexture = device.makeTexture(descriptor: depth)
  }

  private func clearDrawable() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    metalLayer.frame = .zero
    CATransaction.commit()
    lastRendered = nil
  }

  /// Moves the camera and every model to match `snapshot`.
  private func updateScene(for snapshot: MapCameraState) {
    cameraNode.simdTransform = snapshot.cameraTransform
    cameraNode.camera?.zNear = Double(snapshot.nearPlane)
    cameraNode.camera?.zFar = Double(snapshot.farPlane)
    cameraNode.camera?.projectionTransform = SCNMatrix4(snapshot.projection)

    if buildings.enabled { buildings.update(for: snapshot, region: source?.visibleRegion()) }
    earthOccluder.isHidden = !snapshot.globe
    earthOccluder.simdPosition = SIMD3(0, -Float(MapCameraState.earthRadius), 0)

    let tooFar = snapshot.distance > maxCameraDistance
    modelsRoot.isHidden = tooFar
    zonesRoot.isHidden = tooFar
    pathsRoot.isHidden = tooFar
    if tooFar { return }

    let terrain = terrainFrame(for: snapshot)
    for entry in entries.values {
      entry.place(in: snapshot, terrain: terrain)
    }
    for zone in zoneEntries.values {
      zone.place(in: snapshot, terrain: terrain)
    }
    for path in pathEntries.values {
      path.place(in: snapshot, terrain: terrain)
    }
  }

  private func resolveNight(for snapshot: MapCameraState) -> Bool {
    switch lighting {
    case .day: return false
    case .night: return true
    case .auto: return snapshot.darkAppearance
    }
  }

  private func applyLighting(night: Bool) {
    nightLighting = night
    ambientLight.light?.intensity = night ? 180 : 420
    ambientLight.light?.color = night
      ? UIColor(red: 0.6, green: 0.68, blue: 1, alpha: 1) : UIColor.white
    sunLight.light?.intensity = night ? 220 : 1100
    sunLight.light?.color = night
      ? UIColor(red: 0.7, green: 0.78, blue: 1, alpha: 1) : UIColor(white: 1, alpha: 1)
    scene.lightingEnvironment.intensity = night ? 0.25 : 1
  }

  // MARK: Taps

  @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
    guard recognizer.state == .ended, let view = source?.cameraView else { return }
    onTap?(recognizer.location(in: view))
  }

  /// The id of the nearest model that takes taps (`MunimModel.interactive`)
  /// under `point` (in the map's coordinates).
  func modelHit(at point: CGPoint) -> String? {
    guard let snapshot = lastRendered, !modelsRoot.isHidden else { return nil }
    var best: (id: String, depth: Float)?
    for entry in entries.values {
      guard let hit = entry.hitTest(point, in: snapshot) else { continue }
      if best == nil || hit < best!.depth { best = (entry.id, hit) }
    }
    return best?.id
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool { true }

  // MARK: Measuring

  /// Compares where each model's ground point is drawn with where the
  /// engine draws the same coordinate, and checks the rendered pixels.
  func measureAlignment() -> MunimAlignmentReport {
    guard let source, let mapView = source.cameraView,
          let snapshot = source.cameraState(previous: lastSnapshot)
    else {
      return MunimAlignmentReport(
        attached: source?.cameraView != nil, modelsMeasured: 0, maxErrorPoints: -1,
        meanErrorPoints: -1, modelsVisibleInRender: 0, cameraDistance: 0,
        cameraPitch: 0, cameraHeading: 0, fieldOfViewDegrees: 0)
    }
    SCNTransaction.begin()
    SCNTransaction.disableActions = true
    updateScene(for: snapshot)
    SCNTransaction.commit()
    SCNTransaction.flush()

    var errors: [Double] = []
    var targets: [CGRect] = []
    for entry in entries.values where entry.model.visible {
      let coordinate = CLLocationCoordinate2D(
        latitude: entry.model.latitude, longitude: entry.model.longitude)
      let ground = snapshot.scenePosition(
        latitude: coordinate.latitude, longitude: coordinate.longitude, altitude: 0)
      if snapshot.globe {
        // Only the side of the globe facing the camera.
        let up = snapshot.localUp(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if simd_dot(up, snapshot.position - ground) <= 0 { continue }
      }
      guard let ours = snapshot.project(ground)?.point else { continue }
      guard mapView.bounds.insetBy(dx: 4, dy: 4).contains(ours) else { continue }
      guard let theirs = source.screenPoint(for: coordinate) else { continue }
      errors.append(Double(hypot(ours.x - theirs.x, ours.y - theirs.y)))
      if let rect = entry.screenRect(in: snapshot) { targets.append(rect) }
    }

    // A model counts as drawn when any of its pixels is on screen. Checking
    // one point (its middle) missed see-through models such as lattice
    // towers, whose middle can fall between the beams.
    var visible = 0
    if let sceneRenderer, !targets.isEmpty {
      let size = snapshot.mapSize
      let image = sceneRenderer.snapshot(
        atTime: CACurrentMediaTime(), with: size, antialiasingMode: .none)
      let screen = CGRect(origin: .zero, size: size)
      for target in targets where image.mapModelHasPixels(in: target.intersection(screen)) {
        visible += 1
      }
    }

    return MunimAlignmentReport(
      attached: true,
      modelsMeasured: Double(errors.count),
      maxErrorPoints: errors.max() ?? 0,
      meanErrorPoints: errors.isEmpty ? 0 : errors.reduce(0, +) / Double(errors.count),
      modelsVisibleInRender: Double(visible),
      cameraDistance: snapshot.distance,
      cameraPitch: snapshot.pitch,
      cameraHeading: snapshot.heading,
      fieldOfViewDegrees: snapshot.fieldOfView * 180 / .pi)
  }
}

/// Breaks the retain cycle between `CADisplayLink` and its target.
private final class DisplayLinkTarget: NSObject {
  weak var owner: MapModelRenderer?

  init(_ owner: MapModelRenderer) {
    self.owner = owner
  }

  @objc func tick() {
    owner?.displayLinkFired()
  }
}

// MARK: - Entry

/// How the ground is drawn this frame, for placing things on terrain.
fileprivate struct TerrainFrame {
  /// MapKit is drawing 3D terrain, with the scene's ground plane at the
  /// height of the ground at the camera's centre.
  var drawn: Bool
  /// That height, once its terrain tile has loaded.
  var centerGround: Double?
  /// Things above the ground follow the terrain too.
  var follow: Bool

  /// Whether something at `reference` is lifted onto the drawn terrain.
  func lifts(_ reference: MunimAltitudeReference) -> Bool {
    drawn && (reference == .sea || follow)
  }

  /// Whether the ground height under something at `reference` is needed.
  func needsGround(_ reference: MunimAltitudeReference) -> Bool {
    reference == .sea || lifts(reference)
  }
}

private final class Entry {
  let id: String
  /// Positioned on the map and turned to the model's heading.
  let root = SCNNode()
  /// Carries the spin action and the screen-size scale.
  let body = SCNNode()
  /// Line from the ground up to a floating model, and its dot on the ground.
  /// Kept outside `root` so the model's scale does not stretch them.
  let stem = MapModelNodes.stemNode(color: .white)
  let stemDot = MapModelNodes.stemNode(color: .white)
  /// Text pill above the model, kept at a fixed size on screen.
  private var labelNode: SCNNode?
  private let labelHolder = SCNNode()
  private var content: SCNNode?
  private var shadow: SCNNode?
  private(set) var model: MunimModel
  private var contentKey = ""
  private var loadGeneration = 0
  private var contentHeight: Float = 1
  private var contentRadius: Float = 1
  private var contentWidth: Float = 1
  private var effectNode: SCNNode?
  private var effectKey = ""
  private var hasEmbeddedAnimations = false
  /// Bent by a skeleton: SceneKit's ray test sees the unbent mesh.
  private var isSkinned = false
  private var currentScale: Float = 1
  /// Metres above the ground this frame.
  private var currentAltitude: Double = 0
  /// For models above sea level: the last ground height found, kept while
  /// a moving model waits for the next terrain tile.
  private var lastGround: Double?
  /// Hidden until the ground height under a model above sea level is known.
  private var waitingForGround = false

  init(model: MunimModel) {
    id = model.id
    self.model = model
    root.addChildNode(body)
    stem.isHidden = true
    stemDot.isHidden = true
    Self.drawOnTop(stem)
    Self.drawOnTop(stemDot)
    Self.drawOnTop(labelHolder)
  }

  /// Depth only: hides what is behind it and shows nothing itself.
  static func makeOccluder(_ node: SCNNode) {
    node.enumerateHierarchy { child, _ in
      child.renderingOrder = -20
      child.castsShadow = false
      for material in child.geometry?.materials ?? [] {
        material.colorBufferWriteMask = []
        material.writesToDepthBuffer = true
        material.lightingModel = .constant
      }
    }
  }

  /// Avatars, labels and stems are markers: they stay visible in front of
  /// buildings and other models, so a person inside a building still shows.
  static func drawOnTop(_ node: SCNNode) {
    node.enumerateHierarchy { child, _ in
      child.renderingOrder = 100
      for material in child.geometry?.materials ?? [] { material.readsFromDepthBuffer = false }
    }
  }

  func addNodes(to parent: SCNNode) {
    parent.addChildNode(root)
    parent.addChildNode(stem)
    parent.addChildNode(stemDot)
    parent.addChildNode(labelHolder)
  }

  func removeNodes() {
    root.removeFromParentNode()
    stem.removeFromParentNode()
    stemDot.removeFromParentNode()
    labelHolder.removeFromParentNode()
  }

  /// Screen-size models and stems are resized whenever the camera moves,
  /// which already triggers a redraw, so only real motion counts here.
  var isAnimating: Bool {
    model.visible && (model.spinDegreesPerSecond != 0
      || (model.playAnimations && hasEmbeddedAnimations)
      || (model.effect != .none && model.effectIntensity > 0)
      || model.motion.count > 1)
  }

  func update(_ model: MunimModel, renderer: MapModelRenderer, force: Bool = false) {
    let previous = self.model
    self.model = model
    root.isHidden = !model.visible || waitingForGround
    if model.altitudeReference == .sea,
       force || previous.altitudeReference != .sea || previous.motion.count != model.motion.count
        || previous.motionStart != model.motionStart
    {
      prefetchTerrain()
    }

    let key = [
      model.uri, model.shape.stringValue, "\(model.width)", "\(model.height)",
      "\(model.length)", model.color, "\(model.emissive)", model.imageUri,
      model.imageBorderColor, "\(model.imageBorderWidth)", model.imageBadge,
      model.imageUri.isEmpty ? "" : "\(model.screenSize)", "\(model.occluder)",
    ].joined(separator: "|")
    if force || key != contentKey {
      contentKey = key
      loadContent(renderer: renderer)
    }

    updateEffect()

    if force || previous.spinDegreesPerSecond != model.spinDegreesPerSecond {
      body.removeAction(forKey: "spin")
      if model.spinDegreesPerSecond != 0 {
        let radians = CGFloat(-model.spinDegreesPerSecond * .pi / 180)
        body.runAction(.repeatForever(.rotateBy(x: 0, y: radians, z: 0, duration: 1)), forKey: "spin")
      }
    }
    if force || previous.playAnimations != model.playAnimations, let content {
      MapModelNodes.setAnimationsPlaying(model.playAnimations, in: content)
    }
    if force || previous.groundShadow != model.groundShadow {
      shadow?.isHidden = !model.groundShadow
    }
    if force || previous.tintColor != model.tintColor {
      applyTint()
    }
    if force || previous.label != model.label {
      labelNode?.removeFromParentNode()
      labelNode = model.label.isEmpty ? nil : MapModelNodes.labelNode(text: model.label)
      if let labelNode { Self.drawOnTop(labelNode) }
      if let labelNode { labelHolder.addChildNode(labelNode) }
    }
    labelHolder.isHidden = !model.visible || waitingForGround
    if force || previous.stemColor != model.stemColor {
      let color = UIColor(mapModelHex: model.stemColor) ?? .white
      stem.geometry?.firstMaterial?.diffuse.contents = color
      stemDot.geometry?.firstMaterial?.diffuse.contents = color
    }
  }

  /// Builds the particle effect for the current size, and throttles it.
  private func updateEffect() {
    guard model.effect != .none else {
      effectNode?.removeFromParentNode()
      effectNode = nil
      effectKey = ""
      return
    }
    // Sized to the model when there is one, otherwise to `width`/`height`.
    let hasContent = content != nil
    let height = hasContent ? contentHeight : Float(model.height)
    let width = hasContent ? contentWidth : Float(model.width)
    let key = "\(model.effect.stringValue)|\(height)|\(width)|\(model.effectOrigins)"
    if key != effectKey {
      effectKey = key
      effectNode?.removeFromParentNode()
      let node = MapModelNodes.effectNode(model.effect, height: height, width: width, origins: model.effectOrigins)
      body.addChildNode(node)
      effectNode = node
    }
    if let effectNode {
      MapModelNodes.setEffectIntensity(Float(model.effectIntensity), in: effectNode)
      effectNode.isHidden = !model.visible
    }
  }

  private func loadContent(renderer: MapModelRenderer) {
    loadGeneration += 1
    let generation = loadGeneration
    if !model.imageUri.isEmpty {
      let snapshot = model
      MapModelNodes.loadImage(uri: model.imageUri) { [weak self, weak renderer] result in
        DispatchQueue.main.async {
          guard let self, let renderer, generation == self.loadGeneration else { return }
          switch result {
          case .success(let image):
            self.install(MapModelNodes.avatarNode(image: image, model: snapshot), renderer: renderer)
          case .failure(let error):
            renderer.reportError("Could not load image for \"\(self.id)\": \(error.localizedDescription)")
          }
        }
      }
      return
    }
    if model.shape != .none || model.uri.isEmpty {
      install(MapModelNodes.shapeNode(for: model), renderer: renderer)
      return
    }
    MapModelNodes.loadAsset(uri: model.uri) { [weak self, weak renderer] result in
      DispatchQueue.main.async {
        guard let self, let renderer, generation == self.loadGeneration else { return }
        switch result {
        case .success(let node):
          self.install(node, renderer: renderer)
        case .failure(let error):
          renderer.reportError("Could not load model \"\(self.id)\": \(error.localizedDescription)")
        }
      }
    }
  }

  private func install(_ node: SCNNode?, renderer: MapModelRenderer) {
    content?.removeFromParentNode()
    shadow?.removeFromParentNode()
    content = node
    shadow = nil
    guard let node else { return }
    if !model.imageUri.isEmpty { Self.drawOnTop(node) }
    if model.occluder { Self.makeOccluder(node) }
    body.addChildNode(node)

    let bounds = MapModelNodes.subtreeBounds(node)
    let minimum = bounds?.0 ?? .zero
    let maximum = bounds?.1 ?? SIMD3(1, 1, 1)
    let extent = maximum - minimum
    contentHeight = max(0.01, extent.y)
    contentRadius = max(0.01, simd_length(extent) / 2)
    contentWidth = max(0.01, max(extent.x, extent.z))
    isSkinned = false
    node.enumerateHierarchy { child, stop in
      if child.skinner != nil {
        self.isSkinned = true
        stop.pointee = true
      }
    }
    effectKey = ""
    updateEffect()

    let shadowNode = MapModelNodes.groundShadowNode(diameter: max(extent.x, extent.z) * 1.6)
    shadowNode.isHidden = !model.groundShadow
    body.addChildNode(shadowNode)
    shadow = shadowNode

    applyTint()
    hasEmbeddedAnimations = MapModelNodes.hasAnimations(node)
    if hasEmbeddedAnimations {
      MapModelNodes.setAnimationsPlaying(model.playAnimations, in: node)
    }
    renderer.refreshAnimationState()
    renderer.setNeedsRender()
  }

  /// Loads the terrain under the model's path ahead of time, so a moving
  /// model above sea level does not wait for tiles on the way.
  private func prefetchTerrain() {
    var points = [model.coordinate]
    for (a, b) in zip(model.motion, model.motion.dropFirst()) {
      let dy = (b.latitude - a.latitude) * 111_320
      let dx = (b.longitude - a.longitude) * 111_320 * cos(a.latitude * .pi / 180)
      // A sample every kilometre catches every tile on the way.
      let steps = max(1, min(200, Int(hypot(dx, dy) / 1000)))
      for i in 0...steps {
        let f = Double(i) / Double(steps)
        points.append(CLLocationCoordinate2D(
          latitude: a.latitude + (b.latitude - a.latitude) * f,
          longitude: a.longitude + (b.longitude - a.longitude) * f))
      }
    }
    MunimTerrain.shared.prefetch(points)
  }

  private func setWaitingForGround(_ waiting: Bool) {
    guard waiting != waitingForGround else { return }
    waitingForGround = waiting
    root.isHidden = !model.visible || waiting
    labelHolder.isHidden = !model.visible || waiting
    if waiting {
      stem.isHidden = true
      stemDot.isHidden = true
    }
  }

  func place(in snapshot: MapCameraState, terrain: TerrainFrame) {
    let pose = model.pose(at: Date().timeIntervalSince1970)
    // Metres above the ground, and where the ground is in the scene.
    var altitude = pose.altitude
    var groundLevel = 0.0
    let reference = model.altitudeReference
    if terrain.needsGround(reference) {
      if let ground = MapModelRenderer.groundHeight(latitude: pose.latitude, longitude: pose.longitude) {
        lastGround = ground
      }
      guard let ground = lastGround, !terrain.lifts(reference) || terrain.centerGround != nil else {
        setWaitingForGround(true)
        return
      }
      if reference == .sea { altitude -= ground }
      if terrain.lifts(reference), let center = terrain.centerGround { groundLevel = ground - center }
    }
    setWaitingForGround(false)
    currentAltitude = altitude
    let ground = snapshot.scenePosition(latitude: pose.latitude, longitude: pose.longitude, altitude: groundLevel)
    let local = snapshot.localOrientation(latitude: pose.latitude, longitude: pose.longitude)
    let up = local.act(SIMD3<Float>(0, 1, 0))
    var position = snapshot.scenePosition(
      latitude: pose.latitude, longitude: pose.longitude, altitude: groundLevel + altitude)
    // The stem ends here, at the model's real spot, below any lift.
    let anchor = position
    let focal = Float(snapshot.focalLength)
    if model.liftPoints != 0, let depth = snapshot.project(position)?.depth, depth > 0 {
      // Up the screen, not away from the ground: seen from straight above, a
      // lift away from the ground leaves an avatar covering what it rides.
      position += snapshot.screenUp * (Float(model.liftPoints) * depth / focal)
    }
    root.simdPosition = position
    root.simdOrientation = local * simd_quatf(angle: Float(-pose.heading * .pi / 180), axis: SIMD3(0, 1, 0))

    var scale = Float(model.scale)
    if model.screenSize > 0, let depth = snapshot.project(position)?.depth, depth > 0 {
      // Height on screen is focal * height / depth.
      let targetHeight = Float(model.screenSize) * depth / Float(snapshot.focalLength)
      scale *= targetHeight / contentHeight
    }
    if scale != currentScale {
      currentScale = scale
      root.simdScale = SIMD3(repeating: scale)
    }
    if let effectNode, scale > 0 {
      MapModelNodes.setEffectGroundDistance(Float(altitude) / scale, in: effectNode)
      if model.effect == .contrail {
        // Ground speed from the motion, in model units.
        let now = Date().timeIntervalSince1970
        let ahead = model.pose(at: now + 0.2)
        let dy = (ahead.latitude - pose.latitude) * 111_320
        let dx = (ahead.longitude - pose.longitude) * 111_320 * cos(pose.latitude * .pi / 180)
        let metersPerSecond = Float(hypot(dx, dy) / 0.2)
        MapModelNodes.setEffectSpeed(metersPerSecond / scale, in: effectNode)
      }
    }
    placeStem(in: snapshot, top: anchor, ground: ground, up: up)
    placeLabel(in: snapshot, base: position, up: up)
  }

  /// Puts the label 22 points tall, 4 points above the top of the model.
  private func placeLabel(in snapshot: MapCameraState, base: SIMD3<Float>, up: SIMD3<Float>) {
    guard labelNode != nil, model.visible else { return }
    let top = base + up * ((content == nil ? 0 : contentHeight) * currentScale)
    let depth = max(1, snapshot.project(top)?.depth ?? Float(snapshot.distance))
    let pointsToMeters = depth / Float(snapshot.focalLength)
    labelHolder.simdPosition = top + up * (4 * pointsToMeters)
    labelHolder.simdScale = SIMD3(repeating: 22 * pointsToMeters)
  }

  /// Original paint colours, so clearing the tint restores them.
  private var originalPaint: [ObjectIdentifier: Any] = [:]

  /// Recolours materials named `paint…` (the export may add `_2`, `_3`).
  private func applyTint() {
    guard let content else { return }
    let tint = UIColor(mapModelHex: model.tintColor)
    content.enumerateHierarchy { node, _ in
      for material in node.geometry?.materials ?? [] {
        guard material.name?.lowercased().hasPrefix("paint") == true else { continue }
        let key = ObjectIdentifier(material)
        if originalPaint[key] == nil, let contents = material.diffuse.contents {
          originalPaint[key] = contents
        }
        material.diffuse.contents = tint ?? originalPaint[key]
      }
    }
  }

  /// Keeps the stem about 2 points wide and the dot about 8 points across.
  private func placeStem(in snapshot: MapCameraState, top: SIMD3<Float>, ground: SIMD3<Float>, up: SIMD3<Float>) {
    let show = model.visible && model.stem && currentAltitude > 0.5
    stem.isHidden = !show
    stemDot.isHidden = !show
    guard show else { return }
    let middle = (ground + top) / 2
    let focal = Float(snapshot.focalLength)
    let middleDepth = max(1, snapshot.project(middle)?.depth ?? Float(snapshot.distance))
    let groundDepth = max(1, snapshot.project(ground)?.depth ?? Float(snapshot.distance))
    let width = 2 * middleDepth / focal
    let tilt = simd_quatf(from: SIMD3(0, 1, 0), to: up)
    stem.simdPosition = middle
    stem.simdOrientation = tilt
    stem.simdScale = SIMD3(width, simd_length(top - ground), width)
    let dot = 8 * groundDepth / focal
    stemDot.simdPosition = ground + up * 0.2
    stemDot.simdOrientation = tilt
    stemDot.simdScale = SIMD3(dot, 0.05, dot)
  }

  /// The screen rectangle covering the model's bounding box.
  func screenRect(in snapshot: MapCameraState) -> CGRect? {
    guard let content, let bounds = MapModelNodes.subtreeBounds(content), !root.isHidden else { return nil }
    var rect = CGRect.null
    for i in 0..<8 {
      let corner = SIMD3<Float>(
        i & 1 == 0 ? bounds.0.x : bounds.1.x,
        i & 2 == 0 ? bounds.0.y : bounds.1.y,
        i & 4 == 0 ? bounds.0.z : bounds.1.z)
      let world = body.simdConvertPosition(corner, to: nil)
      guard let projected = snapshot.project(world), projected.depth > 0 else { continue }
      rect = rect.union(CGRect(origin: projected.point, size: .zero))
    }
    return rect.isNull ? nil : rect.insetBy(dx: -1, dy: -1)
  }

  /// A model smaller than this on screen (a radius, in points) is tapped
  /// anywhere within it: a finger is not more precise.
  private static let touchRadius: CGFloat = 22
  /// How far beside a bigger model's mesh a tap still counts, in points.
  private static let touchSlop: CGFloat = 6

  /// Depth of the model if `point` falls on it: on its mesh, or within a
  /// finger's reach of a small one.
  func hitTest(_ point: CGPoint, in snapshot: MapCameraState) -> Float? {
    guard model.visible, model.interactive, !waitingForGround, let content else { return nil }
    let base = root.simdPosition
    let center = base + root.simdOrientation.act(SIMD3(0, contentHeight * currentScale / 2, 0))
    guard let projected = snapshot.project(center), projected.depth > 0 else { return nil }
    let radius = CGFloat(Float(snapshot.focalLength) * contentRadius * currentScale / projected.depth)
    let distance = hypot(point.x - projected.point.x, point.y - projected.point.y)
    // Small models, and pictures (round, and turned to the camera by
    // SceneKit as it draws).
    if radius <= Self.touchRadius || !model.imageUri.isEmpty {
      return distance <= max(radius, Self.touchRadius) ? projected.depth : nil
    }
    // The bounding sphere first, which is cheap, then the mesh itself.
    guard distance <= radius + Self.touchSlop else { return nil }
    if isSkinned {
      let box = screenRect(in: snapshot)?.insetBy(dx: -Self.touchSlop, dy: -Self.touchSlop)
      return box?.contains(point) == true ? projected.depth : nil
    }
    let reach = contentRadius * currentScale
    let slop = Self.touchSlop
    for offset in [CGPoint.zero, CGPoint(x: slop, y: 0), CGPoint(x: -slop, y: 0), CGPoint(x: 0, y: slop), CGPoint(x: 0, y: -slop)] {
      let ray = snapshot.ray(through: CGPoint(x: point.x + offset.x, y: point.y + offset.y))
      // Only the stretch of the ray that can meet the model.
      let near = max(snapshot.nearPlane, projected.depth - reach * 1.5)
      let from = content.simdConvertPosition(ray.origin + ray.direction * near, from: nil)
      let to = content.simdConvertPosition(ray.origin + ray.direction * (projected.depth + reach * 1.5), from: nil)
      let hits = content.hitTestWithSegment(
        from: SCNVector3(from), to: SCNVector3(to),
        options: [
          SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue,
          SCNHitTestOption.backFaceCulling.rawValue: false,
        ])
      if let hit = hits.first {
        return snapshot.project(SIMD3<Float>(hit.worldCoordinates))?.depth ?? projected.depth
      }
    }
    return nil
  }
}

private extension UIImage {
  /// Whether any pixel in `rect` (in points) is mostly opaque.
  func mapModelHasPixels(in rect: CGRect) -> Bool {
    guard let cgImage, !rect.isNull, rect.width >= 1, rect.height >= 1 else { return false }
    let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale,
                        height: rect.height * scale).integral
    guard let cropped = cgImage.cropping(to: pixels) else { return false }
    let width = cropped.width
    let height = cropped.height
    var data = [UInt8](repeating: 0, count: width * height * 4)
    guard let context = CGContext(
      data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return false }
    context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
    var index = 3
    while index < data.count {
      if data[index] > 127 { return true }
      index += 4
    }
    return false
  }
}

// MARK: - Paths

/// A ribbon a fixed number of points wide, rebuilt each frame so it keeps
/// facing the camera.
private final class PathEntry {
  let node = SCNNode()
  var path: MunimPath {
    didSet {
      if oldValue.color != path.color { material.diffuse.contents = color }
      if oldValue.altitudeReference != path.altitudeReference
        || oldValue.coordinates.count != path.coordinates.count
        || !zip(oldValue.coordinates, path.coordinates).allSatisfy({
          $0.latitude == $1.latitude && $0.longitude == $1.longitude
        })
      {
        grounds = []
      }
    }
  }
  private let material = SCNMaterial()
  /// For paths above sea level: the ground height under each point, filled
  /// in as terrain tiles load.
  private var grounds: [Double?] = []

  /// Ground heights under every point, or nil while some are still loading.
  private func groundHeights() -> [Double]? {
    if grounds.count != path.coordinates.count {
      grounds = Array(repeating: nil, count: path.coordinates.count)
    }
    var complete = true
    for (index, c) in path.coordinates.enumerated() where grounds[index] == nil {
      grounds[index] = MapModelRenderer.groundHeight(latitude: c.latitude, longitude: c.longitude)
      if grounds[index] == nil { complete = false }
    }
    return complete ? grounds.map { $0 ?? 0 } : nil
  }

  init(path: MunimPath) {
    self.path = path
    material.lightingModel = .constant
    material.isDoubleSided = true
    material.blendMode = .alpha
    material.writesToDepthBuffer = false
    material.diffuse.contents = color
    node.renderingOrder = 40
    node.castsShadow = false
  }

  private var color: UIColor { UIColor(mapModelHex: path.color) ?? .white }

  func place(in snapshot: MapCameraState, terrain: TerrainFrame) {
    let count = path.coordinates.count
    guard path.visible, count >= 2 else {
      node.geometry = nil
      return
    }
    // Scene height of each point: above sea level, less the ground there
    // (flat map) or less the ground at the camera's centre (3D terrain);
    // above the ground, plus the rise of the drawn terrain when following it.
    let reference = path.altitudeReference
    var ground: [Double] = []
    var center = 0.0
    if terrain.needsGround(reference) {
      guard let heights = groundHeights(), !terrain.lifts(reference) || terrain.centerGround != nil else {
        node.geometry = nil
        return
      }
      ground = heights
      center = terrain.centerGround ?? 0
    }
    let lifted = terrain.lifts(reference)
    let points = path.coordinates.enumerated().map { index, c in
      var altitude = path.altitude(at: index)
      if !ground.isEmpty {
        if reference == .sea { altitude -= ground[index] }
        if lifted { altitude += ground[index] - center }
      }
      return snapshot.scenePosition(latitude: c.latitude, longitude: c.longitude, altitude: altitude)
    }
    let eye = snapshot.position
    let focal = Float(snapshot.focalLength)
    let halfWidth = Float(max(0.5, path.width)) / 2
    let closed = path.closed && count >= 3
    var vertices: [SCNVector3] = []
    vertices.reserveCapacity((count + 1) * 2)
    for i in 0..<(closed ? count + 1 : count) {
      let index = i % count
      let p = points[index]
      let previous = closed ? points[(index + count - 1) % count] : points[max(0, index - 1)]
      let next = closed ? points[(index + 1) % count] : points[min(count - 1, index + 1)]
      let toEye = eye - p
      var side = simd_cross(next - previous, toEye)
      let length = simd_length(side)
      side = length > 0 ? side / length : SIMD3(1, 0, 0)
      let depth = max(1, simd_length(toEye))
      let offset = side * (halfWidth * depth / focal)
      vertices.append(SCNVector3(p - offset))
      vertices.append(SCNVector3(p + offset))
    }
    let element = SCNGeometryElement(
      indices: (0..<UInt32(vertices.count)).map { $0 }, primitiveType: .triangleStrip)
    let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [element])
    geometry.materials = [material]
    node.geometry = geometry
  }
}

// MARK: - Zones

/// A see-through wall on a zone outline, built once in metres around the
/// zone's first point and moved with the map each frame.
private final class ZoneEntry {
  let node = SCNNode()
  private var zone: MunimZone
  private var key = ""
  private var anchor = CLLocationCoordinate2D()
  /// Ground height at the anchor, for following the terrain.
  private var anchorGround: Double?

  init(zone: MunimZone) {
    self.zone = zone
    update(zone, force: true)
  }

  func update(_ zone: MunimZone, force: Bool = false) {
    self.zone = zone
    node.isHidden = !zone.visible
    let points = zone.points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ";")
    let newKey = "\(points)|\(zone.height)|\(zone.color)"
    guard force || newKey != key else { return }
    key = newKey
    node.geometry = buildGeometry()
    anchorGround = nil
  }

  /// With `followsTerrain` on 3D terrain the wall stands on the ground at
  /// its first point.
  func place(in snapshot: MapCameraState, terrain: TerrainFrame) {
    guard zone.visible, node.geometry != nil else { return }
    var level = 0.0
    if terrain.lifts(.ground) {
      if anchorGround == nil {
        anchorGround = MapModelRenderer.groundHeight(latitude: anchor.latitude, longitude: anchor.longitude)
      }
      if let anchorGround, let center = terrain.centerGround { level = anchorGround - center }
    }
    node.simdPosition = snapshot.scenePosition(
      latitude: anchor.latitude, longitude: anchor.longitude, altitude: level)
    node.simdOrientation = snapshot.localOrientation(latitude: anchor.latitude, longitude: anchor.longitude)
  }

  private func buildGeometry() -> SCNGeometry? {
    let coordinates = zone.points.map {
      CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
    }
    guard coordinates.count >= 2, let first = coordinates.first else { return nil }
    anchor = first
    let origin = MKMapPoint(first)
    let scale = MKMetersPerMapPointAtLatitude(first.latitude)
    let ground: [SIMD3<Float>] = coordinates.map {
      let point = MKMapPoint($0)
      return SIMD3(Float((point.x - origin.x) * scale), 0, Float((point.y - origin.y) * scale))
    }
    let height = Float(max(0.5, zone.height))
    let color = UIColor(mapModelHex: zone.color) ?? UIColor(red: 0, green: 0.48, blue: 1, alpha: 0.25)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    // Premultiplied colours. The wall is see-through (the colour's alpha,
    // lighter towards the top) between two solid bands, like a map outline
    // stood up as a fence.
    func rgba(_ alpha: CGFloat) -> SIMD4<Float> {
      SIMD4(Float(r * alpha), Float(g * alpha), Float(b * alpha), Float(alpha))
    }
    let band = min(height * 0.25, max(0.8, height * 0.05))
    let layers: [(Float, Float, SIMD4<Float>, SIMD4<Float>)] = [ // (y0, y1, colour at y0, colour at y1)
      (0, band, rgba(0.95), rgba(0.95)),
      (band, height - band, rgba(a), rgba(a * 0.45)),
      (height - band, height, rgba(0.95), rgba(0.95)),
    ]

    var positions: [SCNVector3] = []
    var colors: [SIMD4<Float>] = []
    var indices: [UInt32] = []
    let count = ground.count
    let closed = count >= 3
    for i in 0..<(closed ? count : count - 1) {
      let p0 = ground[i]
      let p1 = ground[(i + 1) % count]
      for (y0, y1, c0, c1) in layers {
        let base = UInt32(positions.count)
        positions += [
          SCNVector3(p0.x, y0, p0.z), SCNVector3(p1.x, y0, p1.z),
          SCNVector3(p1.x, y1, p1.z), SCNVector3(p0.x, y1, p0.z),
        ]
        colors += [c0, c0, c1, c1]
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
      }
    }
    let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
    let colorSource = SCNGeometrySource(
      data: colorData, semantic: .color, vectorCount: colors.count,
      usesFloatComponents: true, componentsPerVector: 4,
      bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
      dataStride: MemoryLayout<SIMD4<Float>>.stride)
    let geometry = SCNGeometry(
      sources: [SCNGeometrySource(vertices: positions), colorSource],
      elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.diffuse.contents = UIColor.white
    material.blendMode = .alpha
    material.transparencyMode = .singleLayer
    material.isDoubleSided = true
    material.writesToDepthBuffer = false
    geometry.materials = [material]
    node.renderingOrder = 50
    node.castsShadow = false
    return geometry
  }
}
