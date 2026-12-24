#if MUNIM_MAPS_MAPLIBRE_WEB
import CryptoKit
import Foundation

/// Where the GL JS renderer's offline packs live: the files its page
/// (js/offline.js) asked to keep, by URL, and the pack records. In
/// Application Support, so iOS does not clear them as it may a cache, and
/// out of iCloud backups. A file several packs need is kept once and goes
/// with the last of them. The Android twin is MapLibreWebOffline.kt.
///
/// The page's commands, at `offline/<command>?…` of its origin:
/// - `list`: the pack records, `put?id&json`: writes one,
/// - `store?url&pack`: downloads a file into a pack unless it is there;
///   answers `{ bytes }` (0 for one the server does not have),
/// - `get?url`: a kept file, or else the network's answer (not kept),
/// - `delete?id`: a pack and the files no other pack needs, `reset`: everything.
final class MapLibreWebOffline {
  struct Reply {
    var status = 200
    var data = Data()
    var mime = "application/json"
  }

  static let shared = MapLibreWebOffline(
    directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("munim-maps-maplibre-offline", isDirectory: true))

  private let directory: URL
  private var packs: URL { directory.appendingPathComponent("packs", isDirectory: true) }
  private var files: URL { directory.appendingPathComponent("files", isDirectory: true) }
  /// Files and records change here only.
  private let queue = DispatchQueue(label: "munim-maps.maplibre-web.offline", qos: .utility)
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.default
    configuration.urlCache = nil
    configuration.httpMaximumConnectionsPerHost = 6
    return URLSession(configuration: configuration)
  }()

  init(directory: URL) {
    self.directory = directory
  }

  /// Runs one of the page's commands; answers on any queue.
  func run(_ command: String, query: [String: String], headers: [String: String], reply: @escaping (Reply) -> Void) {
    queue.async {
      switch command {
      case "list":
        reply(Reply(data: self.list()))
      case "put":
        guard let id = Self.name(query["id"]), let json = query["json"] else { return reply(Reply(status: 400)) }
        reply(self.write(Data(json.utf8), to: self.packs.appendingPathComponent("\(id).json")) ? Self.null : Reply(status: 507))
      case "delete":
        guard let id = Self.name(query["id"]) else { return reply(Reply(status: 400)) }
        self.delete(id)
        reply(Self.null)
      case "reset":
        try? FileManager.default.removeItem(at: self.directory)
        reply(Self.null)
      case "get":
        guard let url = query["url"].flatMap(URL.init(string:)) else { return reply(Reply(status: 400)) }
        if let kept = self.read(url) { return reply(kept) }
        self.load(url, headers: headers, reply: reply)
      case "store":
        guard let url = query["url"].flatMap(URL.init(string:)), let id = Self.name(query["pack"]) else { return reply(Reply(status: 400)) }
        if let kept = self.read(url) {
          self.add(url, to: id)
          return reply(Self.stored(kept.data.count))
        }
        self.load(url, headers: headers) { answer in
          self.queue.async {
            // A tile that does not exist (the sea, an empty glyph range) is not a failure.
            if answer.status == 404 || answer.status == 410 || answer.status == 204 { return reply(Self.stored(0)) }
            guard answer.status == 200 else { return reply(answer) }
            guard self.keep(answer, for: url) else { return reply(Reply(status: 507)) }
            self.add(url, to: id)
            reply(Self.stored(answer.data.count))
          }
        }
      default:
        reply(Reply(status: 404))
      }
    }
  }

  private static let null = Reply(data: Data("null".utf8))
  private static func stored(_ bytes: Int) -> Reply { Reply(data: Data("{\"bytes\":\(bytes)}".utf8)) }

  /// A pack id as a file name: the page's own ids only.
  private static func name(_ id: String?) -> String? {
    guard let id, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
    return id
  }

  private func load(_ url: URL, headers: [String: String], reply: @escaping (Reply) -> Void) {
    guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return reply(Reply(status: 400)) }
    var request = URLRequest(url: url)
    // The map's own (`maplibre.httpHeaders`), not the web view's.
    for (name, value) in headers where !["accept", "origin", "referer", "user-agent", "range"].contains(name.lowercased()) {
      request.setValue(value, forHTTPHeaderField: name)
    }
    request.setValue(MapLibreWebSchemeHandler.userAgent, forHTTPHeaderField: "User-Agent")
    session.dataTask(with: request) { data, response, _ in
      guard let http = response as? HTTPURLResponse else { return reply(Reply(status: 504)) }
      reply(Reply(status: http.statusCode, data: data ?? Data(), mime: http.mimeType ?? "application/octet-stream"))
    }.resume()
  }

  // MARK: Files: the MIME type on the first line, then the body

  private static func hash(_ url: URL) -> String {
    SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private func file(_ hash: String) -> URL {
    files.appendingPathComponent(String(hash.prefix(2)), isDirectory: true).appendingPathComponent(hash)
  }

  private func read(_ url: URL) -> Reply? {
    guard let data = try? Data(contentsOf: file(Self.hash(url))), let end = data.firstIndex(of: 10) else { return nil }
    return Reply(data: Data(data[(end + 1)...]), mime: String(decoding: data[..<end], as: UTF8.self))
  }

  private func keep(_ reply: Reply, for url: URL) -> Bool {
    write(Data("\(reply.mime)\n".utf8) + reply.data, to: file(Self.hash(url)))
  }

  private func write(_ data: Data, to file: URL) -> Bool {
    do {
      if !FileManager.default.fileExists(atPath: directory.path) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
      }
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: file, options: .atomic)
      return true
    } catch {
      return false
    }
  }

  // MARK: Packs: `<id>.json`, the page's record, and `<id>.files`, a hash per line

  private func list() -> Data {
    let records = (try? FileManager.default.contentsOfDirectory(at: packs, includingPropertiesForKeys: nil)) ?? []
    let packs = records.filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
      .compactMap { try? JSONSerialization.jsonObject(with: Data(contentsOf: $0)) }
    return (try? JSONSerialization.data(withJSONObject: packs)) ?? Data("[]".utf8)
  }

  private func add(_ url: URL, to id: String) {
    let list = packs.appendingPathComponent("\(id).files")
    let line = Data("\(Self.hash(url))\n".utf8)
    if let handle = try? FileHandle(forWritingTo: list) {
      handle.seekToEndOfFile()
      handle.write(line)
      handle.closeFile()
    } else {
      _ = write(line, to: list)
    }
  }

  private func hashes(_ list: URL) -> Set<Substring> {
    Set((try? String(contentsOf: list, encoding: .utf8))?.split(separator: "\n") ?? [])
  }

  private func delete(_ id: String) {
    let own = packs.appendingPathComponent("\(id).files")
    var unused = hashes(own)
    let lists = (try? FileManager.default.contentsOfDirectory(at: packs, includingPropertiesForKeys: nil)) ?? []
    for list in lists where list.pathExtension == "files" && list.lastPathComponent != own.lastPathComponent && !unused.isEmpty {
      unused.subtract(hashes(list))
    }
    for hash in unused { try? FileManager.default.removeItem(at: file(String(hash))) }
    try? FileManager.default.removeItem(at: own)
    try? FileManager.default.removeItem(at: packs.appendingPathComponent("\(id).json"))
  }
}
#endif
