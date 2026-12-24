#if canImport(MapLibre)
import MapLibre
import Metal
import UIKit

/// The 3D models inside MapLibre's own layer stack, so chosen symbol layers
/// (`aboveModels` markers, `maplibre.layersAboveModels`) can be drawn over
/// them. The engine adds this layer only while there are such layers; without
/// any, the models stay on the view over the map.
///
/// Before the map's render pass the scene is drawn into a texture with the
/// map's own command buffer and camera, so models and map are always the
/// same frame; in the pass that texture is laid over the layers below.
final class MapLibreModelsLayer: MLNCustomStyleLayer {
  static let layerId = "munim-models"

  private weak var models: MunimModelLayer?
  private let onError: (String) -> Void
  private var texture: MTLTexture?
  private var pipeline: MTLRenderPipelineState?
  private var pipelineKey = ""
  private var depthStencil: MTLDepthStencilState?
  private var reportedError = false

  init(models: MunimModelLayer, onError: @escaping (String) -> Void) {
    self.models = models
    self.onError = onError
    super.init(identifier: Self.layerId)
  }

  override func preDraw(in mapView: MLNMapView, with context: MLNStyleLayerDrawingContext) {
    texture = nil
    guard let models, let commandBuffer, let target = renderPassDesc?.colorAttachments[0].texture,
          let drawn = models.encode(into: commandBuffer, size: CGSize(width: target.width, height: target.height))
    else { return }
    // The map is drawn without sRGB conversion, so read the texture's
    // encoded values as they are: the same blending as a view over the map.
    texture = drawn.makeTextureView(pixelFormat: .bgra8Unorm)
    preparePipeline(device: drawn.device, pass: renderPassDesc)
  }

  override func draw(in mapView: MLNMapView, with context: MLNStyleLayerDrawingContext) {
    guard let texture, let pipeline, let depthStencil, let renderEncoder else { return }
    renderEncoder.setRenderPipelineState(pipeline)
    renderEncoder.setDepthStencilState(depthStencil)
    renderEncoder.setCullMode(.none)
    renderEncoder.setFragmentTexture(texture, index: 0)
    renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  }

  private func preparePipeline(device: MTLDevice, pass: MTLRenderPassDescriptor?) {
    guard let color = pass?.colorAttachments[0].texture else { return }
    let depth = pass?.depthAttachment.texture?.pixelFormat ?? .invalid
    let stencil = pass?.stencilAttachment.texture?.pixelFormat ?? .invalid
    let key = "\(color.pixelFormat.rawValue)|\(depth.rawValue)|\(stencil.rawValue)|\(color.sampleCount)"
    guard pipeline == nil || key != pipelineKey else { return }
    pipelineKey = key
    do {
      let library = try device.makeLibrary(source: Self.shader, options: nil)
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = library.makeFunction(name: "munim_models_vertex")
      descriptor.fragmentFunction = library.makeFunction(name: "munim_models_fragment")
      descriptor.rasterSampleCount = max(1, color.sampleCount)
      descriptor.depthAttachmentPixelFormat = depth
      descriptor.stencilAttachmentPixelFormat = stencil
      let attachment = descriptor.colorAttachments[0]!
      attachment.pixelFormat = color.pixelFormat
      // The scene's colours are premultiplied.
      attachment.isBlendingEnabled = true
      attachment.sourceRGBBlendFactor = .one
      attachment.sourceAlphaBlendFactor = .one
      attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
      attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
      let state = MTLDepthStencilDescriptor()
      state.depthCompareFunction = .always
      state.isDepthWriteEnabled = false
      depthStencil = device.makeDepthStencilState(descriptor: state)
    } catch {
      pipeline = nil
      guard !reportedError else { return }
      reportedError = true
      onError("MapLibre: could not draw the models inside the map: \(error.localizedDescription)")
    }
  }

  /// One triangle over the whole screen, and the texture's own pixels.
  private static let shader = """
  #include <metal_stdlib>
  using namespace metal;
  vertex float4 munim_models_vertex(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
  }
  fragment float4 munim_models_fragment(float4 at [[position]], texture2d<float> models [[texture(0)]]) {
    return models.read(uint2(at.xy));
  }
  """
}
#endif
