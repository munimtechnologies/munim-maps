package com.munimmaps.engines.maplibreweb

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Where the GL JS renderer's offline packs live: the files its page
 * (js/offline.js) asked to keep, by URL, and the pack records. In the app's
 * files, which Android does not clear as it may the cache, and out of its
 * backups. A file several packs need is kept once and goes with the last of
 * them. The Android twin of MapLibreWebOffline.swift.
 *
 * The page's commands, at `offline/<command>?…` of its origin:
 * - `list`: the pack records, `put?id&json`: writes one,
 * - `store?url&pack`: downloads a file into a pack unless it is there;
 *   answers `{ bytes }` (0 for one the server does not have),
 * - `get?url`: a kept file, or else the network's answer (not kept),
 * - `delete?id`: a pack and the files no other pack needs, `reset`: everything.
 */
internal class MapLibreWebOffline private constructor(context: Context) {
  class Reply(val status: Int, val data: ByteArray = ByteArray(0), val mime: String = "application/json")

  companion object {
    private var instance: MapLibreWebOffline? = null

    /** One for the app: every map shares the packs. */
    @Synchronized
    fun get(context: Context): MapLibreWebOffline =
      instance ?: MapLibreWebOffline(context.applicationContext).also { instance = it }

    private val NULL get() = Reply(200, "null".toByteArray())
    private fun stored(bytes: Int) = Reply(200, "{\"bytes\":$bytes}".toByteArray())
    /** The web view's own headers; the rest are the map's (`maplibre.httpHeaders`). */
    private val WEB_VIEW_HEADERS = setOf("accept", "origin", "referer", "user-agent", "range", "x-requested-with")
  }

  private val directory = File(context.noBackupFilesDir, "munim-maps-maplibre-offline")
  private val packs = File(directory, "packs")
  private val files = File(directory, "files")
  private val userAgent = "munim-maps-maplibre/1.0 (${context.packageName}; +https://github.com/munimtechnologies/munim-maps)"

  /** Runs one of the page's commands, on the WebView's request thread (it may take as long as the network). */
  fun run(command: String, query: Map<String, String>, headers: Map<String, String>): Reply {
    val url = query["url"].orEmpty()
    return when (command) {
      "list" -> Reply(200, list().toByteArray())
      "put" -> {
        val id = name(query["id"]) ?: return Reply(400)
        val json = query["json"] ?: return Reply(400)
        synchronized(this) { if (write(File(packs, "$id.json"), json.toByteArray())) NULL else Reply(507) }
      }
      "delete" -> {
        val id = name(query["id"]) ?: return Reply(400)
        synchronized(this) { delete(id) }
        NULL
      }
      "reset" -> {
        synchronized(this) { directory.deleteRecursively() }
        NULL
      }
      "get" -> read(url) ?: load(url, headers)
      "store" -> {
        val id = name(query["pack"]) ?: return Reply(400)
        read(url)?.let { kept ->
          synchronized(this) { add(url, id) }
          return stored(kept.data.size)
        }
        val answer = load(url, headers)
        when (answer.status) {
          // A tile that does not exist (the sea, an empty glyph range) is not a failure.
          404, 410, 204 -> stored(0)
          200 -> synchronized(this) {
            if (write(file(hash(url)), "${answer.mime}\n".toByteArray() + answer.data)) {
              add(url, id)
              stored(answer.data.size)
            } else Reply(507)
          }
          else -> answer
        }
      }
      else -> Reply(404)
    }
  }

  /** A pack id as a file name: the page's own ids only. */
  private fun name(id: String?): String? =
    id?.takeIf { it.isNotEmpty() && it.all { c -> c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' } }

  private fun load(url: String, headers: Map<String, String>): Reply {
    if (!url.startsWith("https://", ignoreCase = true) && !url.startsWith("http://", ignoreCase = true)) return Reply(400)
    return try {
      val connection = URL(url).openConnection() as HttpURLConnection
      connection.connectTimeout = 15_000
      connection.readTimeout = 60_000
      headers.forEach { (name, value) -> if (name.lowercase() !in WEB_VIEW_HEADERS) connection.setRequestProperty(name, value) }
      connection.setRequestProperty("User-Agent", userAgent)
      try {
        val status = connection.responseCode
        if (status != 200) return Reply(status)
        val mime = connection.contentType?.substringBefore(';')?.trim()?.ifEmpty { null } ?: "application/octet-stream"
        Reply(200, connection.inputStream.use { it.readBytes() }, mime)
      } finally {
        connection.disconnect()
      }
    } catch (_: IOException) {
      Reply(504)
    }
  }

  // Files: the MIME type on the first line, then the body

  private fun hash(url: String): String =
    MessageDigest.getInstance("SHA-256").digest(url.toByteArray()).joinToString("") { "%02x".format(it) }

  private fun file(hash: String) = File(File(files, hash.take(2)), hash)

  private fun read(url: String): Reply? {
    val file = file(hash(url))
    if (!file.isFile) return null
    val bytes = runCatching { file.readBytes() }.getOrNull() ?: return null
    val end = bytes.indexOf('\n'.code.toByte())
    if (end < 0) return null
    return Reply(200, bytes.copyOfRange(end + 1, bytes.size), String(bytes, 0, end))
  }

  private fun write(file: File, data: ByteArray): Boolean = runCatching {
    file.parentFile?.mkdirs()
    val part = File(file.path + ".part")
    part.writeBytes(data)
    part.renameTo(file)
  }.getOrDefault(false)

  // Packs: `<id>.json`, the page's record, and `<id>.files`, a hash per line

  private fun list(): String {
    val records = synchronized(this) { packs.listFiles { f -> f.extension == "json" }.orEmpty().sortedBy { it.name }.map { it.readText() } }
    return JSONArray(records.mapNotNull { runCatching { JSONObject(it) }.getOrNull() }).toString()
  }

  private fun add(url: String, id: String) {
    packs.mkdirs()
    File(packs, "$id.files").appendText("${hash(url)}\n")
  }

  private fun hashes(list: File): Set<String> = if (list.isFile) list.readLines().filter { it.isNotEmpty() }.toSet() else emptySet()

  private fun delete(id: String) {
    val own = File(packs, "$id.files")
    val unused = hashes(own).toMutableSet()
    for (list in packs.listFiles { f -> f.extension == "files" && f != own }.orEmpty()) unused -= hashes(list)
    unused.forEach { file(it).delete() }
    own.delete()
    File(packs, "$id.json").delete()
  }
}
