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
}
