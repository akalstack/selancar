import Foundation

/// The file this is called in, as it lies on this Mac. For tests and for a build without its app, which read what lies
/// beside the code. An app has everything inside and never needs it.
///
/// Never use `#filePath` for that. scripts/swift.sh calls the folder of the checkout "/^src" while it compiles, so all
/// checkouts can share what was compiled.
public func sourceFile(_ path: String = #filePath) -> URL {
    let folder = "/^src/"
    guard path.hasPrefix(folder) else { return URL(filePath: path) }
    let checkout = ProcessInfo.processInfo.environment["SELANCAR_SOURCES"] ?? FileManager.default.currentDirectoryPath
    return URL(filePath: checkout).appending(path: path.dropFirst(folder.count))
}
