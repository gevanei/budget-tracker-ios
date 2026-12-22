import Foundation

/// Reading and writing the one file everything is kept in. A file that is there but cannot be read is never
/// treated as an empty budget, because the next save would then write over it.
struct SavedFile {
    enum Loaded {
        case nothing             // no file yet: a new phone
        case state(SavedState)
        case locked              // it is there, but the phone will not hand it over right now
        case damaged             // it was read, and it does not make sense
    }

    let url: URL
    /// How the budget was before the last session that changed it.
    var previous: URL { url.deletingPathExtension().appendingPathExtension("previous.json") }
    /// A file that could not be understood, put aside.
    var broken: URL { url.deletingPathExtension().appendingPathExtension("damaged.json") }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    func load() -> Loaded {
        if !FileManager.default.fileExists(atPath: url.path) { return .nothing }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        guard let state = Self.read(data) else { return .damaged }
        return .state(state)
    }

    static func read(_ data: Data) -> SavedState? { try? decoder.decode(SavedState.self, from: data) }

    /// Puts a damaged file aside and hands back the copy from before, when there is a good one.
    func recover() -> SavedState? {
        if let data = try? Data(contentsOf: url) { try? put(data, at: broken) }
        guard let data = try? Data(contentsOf: previous) else { return nil }
        return Self.read(data)
    }

    /// Moves the file out of the way without reading it.
    func putAside() {
        try? FileManager.default.removeItem(at: broken)
        try? FileManager.default.moveItem(at: url, to: broken)
    }

    /// Keeps the file as it is now, before the first change of a session.
    func keepCopy() {
        if let data = try? Data(contentsOf: url), Self.read(data) != nil { try? put(data, at: previous) }
    }

    func write(_ state: SavedState) throws { try put(Self.encoder.encode(state), at: url) }

    private func put(_ data: Data, at place: URL) throws {
        #if os(iOS)
        try data.write(to: place, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: place, options: [.atomic])
        #endif
    }
}
