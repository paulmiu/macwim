import Foundation

struct Storage {
  let directory: URL
  var settings: URL { directory.appending(path: "settings.json") }
  var parking: URL { directory.appending(path: "parking.json") }

  init(directory: URL = URL.applicationSupportDirectory.appending(path: "io.github.paulmiu.macwim"))
  {
    self.directory = directory
  }

  func load<Value: Decodable>(_ type: Value.Type, from url: URL) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: url))
  }

  func write<Value: Encodable>(_ value: Value, to url: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(value).write(to: url, options: .atomic)
  }
}
