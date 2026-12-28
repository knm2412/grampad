import Foundation

/// A folder with one small text file for each thing weighed, named by the user.
public struct Logbook {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    /// A name that is safe as a file name, or nil if nothing is left of it.
    public static func clean(_ name: String) -> String? {
        let bad = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        var s = name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        s = String(s.prefix(60)).trimmingCharacters(in: .whitespaces); return s.contains { $0.isLetter || $0.isNumber || $0.unicodeScalars.contains { $0.properties.isEmoji } } ? s : nil
    }
    /// Writes the file and returns where. A name used before gets a number, so nothing is ever overwritten.
    public func save(_ name: String, grams: Double, tries: [Double], date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let day = DateFormatter(); day.dateStyle = .long; day.timeStyle = .short
        let text = "\(name)\n\nAverage: \(Unit.g.text(grams)) g (\(Unit.oz.text(grams)) oz)\nTries: \(tries.map { Unit.g.text($0) + " g" }.joined(separator: ", "))\nWeighed: \(day.string(from: date))\n"
        for n in 1...999 {
            let file = folder.appendingPathComponent(n == 1 ? "\(name).txt" : "\(name) \(n).txt")
            do { try Data(text.utf8).write(to: file, options: .withoutOverwriting); return file } catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    /// One logged item, read back from its file.
    public struct Entry { public let file: URL, name: String, g: String, oz: String, tries: Int, weighed: String
        public init(file: URL, name: String, g: String, oz: String, tries: Int, weighed: String) { self.file = file; self.name = name; self.g = g; self.oz = oz; self.tries = tries; self.weighed = weighed } }
    /// Everything in the folder, newest first. The user may have changed or added files, so nothing in them is taken for granted.
    public func entries() -> [Entry] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        func made(_ f: URL) -> Date { (try? f.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast }
        return all.filter { $0.pathExtension == "txt" }.map { ($0, made($0)) }.sorted { ($0.1, $1.0.path) > ($1.1, $0.0.path) }.map { f, _ in
            let lines = ((try? String(contentsOf: f, encoding: .utf8)) ?? "").components(separatedBy: .newlines); func value(_ k: String) -> String { lines.first { $0.hasPrefix(k + ": ") }.map { String($0.dropFirst(k.count + 2)) } ?? "" }
            let average = value("Average").components(separatedBy: " ("), tries = value("Tries")
            return Entry(file: f, name: f.deletingPathExtension().lastPathComponent, g: average[0], oz: average.count > 1 ? average[1].replacingOccurrences(of: ")", with: "") : average[0], tries: tries.isEmpty ? 0 : tries.components(separatedBy: ", ").count, weighed: value("Weighed"))
        }
    }
    /// Moves the file to the Trash, so a slip can be undone.
    public func delete(_ e: Entry) throws { try FileManager.default.trashItem(at: e.file, resultingItemURL: nil) }
}
