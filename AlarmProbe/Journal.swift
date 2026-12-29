import Foundation
import os

/// Everything the probe learns goes to one text file: it survives a restart, and the file can be shared or copied.
enum Journal {
    static let file = URL.documentsDirectory.appending(path: "journal.txt")
    private static let lock = OSAllocatedUnfairLock()
    private static let log = Logger(subsystem: "probe", category: "journal")

    static func note(_ text: String) {
        let format = DateFormatter()
        format.dateFormat = "dd.MM HH:mm:ss.SSS"
        // The uptime tells a moved clock and a restart from a real pause.
        let up = Int(ProcessInfo.processInfo.systemUptime)
        let line = "\(format.string(from: Date()))  up \(up)  pid \(ProcessInfo.processInfo.processIdentifier)  \(text)\n"
        log.info("\(text, privacy: .public)")
        lock.withLock {
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: file)
            }
        }
    }

    static func read() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

    static func clear() { try? FileManager.default.removeItem(at: file) }
}
