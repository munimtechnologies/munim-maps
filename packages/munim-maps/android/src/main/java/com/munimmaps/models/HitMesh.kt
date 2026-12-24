package com.munimmaps.models

import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * A model's triangles, kept on the CPU so a tap can be tested against what
 * is really drawn: Filament keeps vertices on the GPU only. [positions] are
 * x, y, z per vertex, in the model's own space.
 */
internal class HitMesh(private val positions: FloatArray, private val indices: IntArray) {
  /**
   * How far along a ray its nearest triangle is, in lengths of [direction],
   * or null when it misses. Both sides of a triangle count.
   */
  fun intersect(origin: DoubleArray, direction: DoubleArray): Double? {
    var best = Double.MAX_VALUE
    val (ox, oy, oz) = origin
    val (dx, dy, dz) = direction
    var i = 0
    while (i + 2 < indices.size) {
      val a = indices[i] * 3
      val b = indices[i + 1] * 3
      val c = indices[i + 2] * 3
      i += 3
      // Möller and Trumbore's test.
      val ax = positions[a].toDouble()
      val ay = positions[a + 1].toDouble()
      val az = positions[a + 2].toDouble()
      val e1x = positions[b] - ax
      val e1y = positions[b + 1] - ay
      val e1z = positions[b + 2] - az
      val e2x = positions[c] - ax
      val e2y = positions[c + 1] - ay
      val e2z = positions[c + 2] - az
      val px = dy * e2z - dz * e2y
      val py = dz * e2x - dx * e2z
      val pz = dx * e2y - dy * e2x
      val det = e1x * px + e1y * py + e1z * pz
      if (abs(det) < 1e-14) continue
      val tx = ox - ax
      val ty = oy - ay
      val tz = oz - az
      val u = (tx * px + ty * py + tz * pz) / det
      if (u < 0 || u > 1) continue
      val qx = ty * e1z - tz * e1y
      val qy = tz * e1x - tx * e1z
      val qz = tx * e1y - ty * e1x
      val v = (dx * qx + dy * qy + dz * qz) / det
      if (v < 0 || u + v > 1) continue
      val t = (e2x * qx + e2y * qy + e2z * qz) / det
      if (t > 0 && t < best) best = t
    }
    return best.takeIf { it < Double.MAX_VALUE }
  }

  companion object {
    private const val GLB_MAGIC = 0x46546C67
    private const val CHUNK_JSON = 0x4E4F534A
    private const val CHUNK_BIN = 0x004E4942
    private const val FLOAT = 5126
    private const val TRIANGLES = 4

    fun of(mesh: MeshData) =
      HitMesh(mesh.positions.copyOf(mesh.vertexCount * 3), mesh.indices.copyOf(mesh.indexCount))

    /** How far along a ray it enters a box, in lengths of [direction], or null when it misses. */
    fun intersectBox(lo: FloatArray, hi: FloatArray, origin: DoubleArray, direction: DoubleArray): Double? {
      var enter = 0.0
      var leave = Double.MAX_VALUE
      for (k in 0..2) {
        if (abs(direction[k]) < 1e-12) {
          if (origin[k] < lo[k] || origin[k] > hi[k]) return null
          continue
        }
        val a = (lo[k] - origin[k]) / direction[k]
        val b = (hi[k] - origin[k]) / direction[k]
        enter = max(enter, min(a, b))
        leave = min(leave, max(a, b))
      }
      return enter.takeIf { it <= leave }
    }

    /**
     * The triangles of a GLB's scene, or null for files this does not read
     * (`.gltf` text, compressed or quantised meshes, sparse accessors) or
     * that a skeleton bends: taps then use the model's bounding box.
     */
    fun parse(bytes: ByteArray): HitMesh? = runCatching { read(bytes) }.getOrNull()

    private fun read(bytes: ByteArray): HitMesh? {
      val file = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
      if (bytes.size < 20 || file.getInt(0) != GLB_MAGIC) return null
      var gltf: JSONObject? = null
      var bin = -1
      var at = 12
      while (at + 8 <= bytes.size) {
        val length = file.getInt(at)
        when (file.getInt(at + 4)) {
          CHUNK_JSON -> gltf = JSONObject(String(bytes, at + 8, length, Charsets.UTF_8))
          CHUNK_BIN -> if (bin < 0) bin = at + 8
        }
        at += 8 + length
      }
      if (gltf == null || bin < 0) return null
      return Reader(gltf, file, bin).mesh()
    }

    private class Reader(private val gltf: JSONObject, private val file: ByteBuffer, private val bin: Int) {
      private val nodes = gltf.optJSONArray("nodes") ?: JSONArray()
      private val meshes = gltf.optJSONArray("meshes") ?: JSONArray()
      private val accessors = gltf.optJSONArray("accessors") ?: JSONArray()
      private val views = gltf.optJSONArray("bufferViews") ?: JSONArray()
      private var positions = FloatArray(3 * 1024)
      private var vertexCount = 0
      private var indices = IntArray(3 * 1024)
      private var indexCount = 0

      class Unsupported : Exception()

      fun mesh(): HitMesh? {
        val scene = gltf.optJSONArray("scenes")?.optJSONObject(gltf.optInt("scene", 0))
        val roots = scene?.optJSONArray("nodes") ?: return null
        for (i in 0 until roots.length()) visit(roots.getInt(i), IDENTITY, 0)
        if (indexCount == 0) return null
        return HitMesh(positions.copyOf(vertexCount * 3), indices.copyOf(indexCount))
      }

      private fun visit(index: Int, parent: DoubleArray, depth: Int) {
        if (depth > 64) throw Unsupported()
        val node = nodes.getJSONObject(index)
        val matrix = multiply(parent, transform(node))
        if (node.has("mesh")) {
          if (node.has("skin")) throw Unsupported()
          val primitives = meshes.getJSONObject(node.getInt("mesh")).getJSONArray("primitives")
          for (i in 0 until primitives.length()) add(primitives.getJSONObject(i), matrix)
        }
        val children = node.optJSONArray("children") ?: return
        for (i in 0 until children.length()) visit(children.getInt(i), matrix, depth + 1)
      }

      private fun add(primitive: JSONObject, matrix: DoubleArray) {
        if (primitive.optInt("mode", TRIANGLES) != TRIANGLES) return
        if (primitive.optJSONObject("extensions")?.has("KHR_draco_mesh_compression") == true) throw Unsupported()
        val position = accessors.getJSONObject(primitive.getJSONObject("attributes").getInt("POSITION"))
        if (position.getInt("componentType") != FLOAT) throw Unsupported()
        val count = position.getInt("count")
        val (start, stride) = locate(position, 12)
        val base = vertexCount
        while (positions.size < (base + count) * 3) positions = positions.copyOf(positions.size * 2)
        for (i in 0 until count) {
          val p = start + i * stride
          val x = file.getFloat(p)
          val y = file.getFloat(p + 4)
          val z = file.getFloat(p + 8)
          for (row in 0..2) {
            positions[(base + i) * 3 + row] =
              (matrix[row] * x + matrix[4 + row] * y + matrix[8 + row] * z + matrix[12 + row]).toFloat()
          }
        }
        vertexCount += count
        if (!primitive.has("indices")) {
          for (i in 0 until count - count % 3) index(base + i)
          return
        }
        val accessor = accessors.getJSONObject(primitive.getInt("indices"))
        val type = accessor.getInt("componentType")
        val size = when (type) {
          5121 -> 1
          5123 -> 2
          5125 -> 4
          else -> throw Unsupported()
        }
        val (first, step) = locate(accessor, size)
        val total = accessor.getInt("count")
        for (i in 0 until total - total % 3) {
          val p = first + i * step
          val value = when (size) {
            1 -> file.get(p).toInt() and 0xFF
            2 -> file.getShort(p).toInt() and 0xFFFF
            else -> file.getInt(p)
          }
          if (value < 0 || value >= count) throw Unsupported()
          index(base + value)
        }
      }

      private fun index(value: Int) {
        if (indexCount == indices.size) indices = indices.copyOf(indices.size * 2)
        indices[indexCount++] = value
      }

      /** Where an accessor's data starts in the file, and the bytes from one element to the next. */
      private fun locate(accessor: JSONObject, elementSize: Int): Pair<Int, Int> {
        if (accessor.has("sparse") || !accessor.has("bufferView")) throw Unsupported()
        val view = views.getJSONObject(accessor.getInt("bufferView"))
        if (view.optInt("buffer", 0) != 0 || view.optJSONObject("extensions")?.has("EXT_meshopt_compression") == true) {
          throw Unsupported()
        }
        val start = bin + view.optInt("byteOffset", 0) + accessor.optInt("byteOffset", 0)
        return start to view.optInt("byteStride", elementSize)
      }

      private fun transform(node: JSONObject): DoubleArray {
        node.optJSONArray("matrix")?.let { m -> return DoubleArray(16) { m.getDouble(it) } }
        val t = node.optJSONArray("translation")
        val r = node.optJSONArray("rotation")
        val s = node.optJSONArray("scale")
        val x = r?.getDouble(0) ?: 0.0
        val y = r?.getDouble(1) ?: 0.0
        val z = r?.getDouble(2) ?: 0.0
        val w = r?.getDouble(3) ?: 1.0
        val sx = s?.getDouble(0) ?: 1.0
        val sy = s?.getDouble(1) ?: 1.0
        val sz = s?.getDouble(2) ?: 1.0
        return doubleArrayOf(
          (1 - 2 * (y * y + z * z)) * sx, 2 * (x * y + z * w) * sx, 2 * (x * z - y * w) * sx, 0.0,
          2 * (x * y - z * w) * sy, (1 - 2 * (x * x + z * z)) * sy, 2 * (y * z + x * w) * sy, 0.0,
          2 * (x * z + y * w) * sz, 2 * (y * z - x * w) * sz, (1 - 2 * (x * x + y * y)) * sz, 0.0,
          t?.getDouble(0) ?: 0.0, t?.getDouble(1) ?: 0.0, t?.getDouble(2) ?: 0.0, 1.0,
        )
      }

      private companion object {
        val IDENTITY = DoubleArray(16) { if (it % 5 == 0) 1.0 else 0.0 }

        /** Column-major a * b. */
        fun multiply(a: DoubleArray, b: DoubleArray) = DoubleArray(16) { i ->
          val col = i / 4
          val row = i % 4
          (0..3).sumOf { a[it * 4 + row] * b[col * 4 + it] }
        }
      }
    }
  }
}
