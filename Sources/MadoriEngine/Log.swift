import Foundation
import os

/// ファイルに1行ずつ書く（SPEC 5.3: 復元できない原因を後から調べるため）。
/// 書く場所は使う側のアプリが決める。`configure` を呼ぶまでは、どこにも書かない
public enum Log {
    public private(set) static var url: URL?
    /// ウィンドウのタイトルを書くか
    private(set) static var includesTitles = false
    private static var logger: Logger?

    /// 起動した時に、最初に1回だけ呼ぶ
    public static func configure(file: URL, subsystem: String, includesTitles: Bool) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        url = file
        logger = Logger(subsystem: subsystem, category: "madori")
        self.includesTitles = includesTitles
    }

    private static let queue = DispatchQueue(label: "madori.log")
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = .current
        return f
    }()

    package static func info(_ message: String) { write("INFO", message) }
    package static func warn(_ message: String) { write("WARN", message) }
    package static func error(_ message: String) { write("ERROR", message) }

    private static func write(_ level: String, _ message: String) {
        guard let url, let logger else { return }
        logger.log("\(level, privacy: .public) \(message, privacy: .public)")
        let line = "\(formatter.string(from: Date())) [\(level)] \(message)\n"
        queue.async {
            rotateIfNeeded(url)
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(line.data(using: .utf8)!)
                try? h.close()
            } else {
                try? line.data(using: .utf8)!.write(to: url)
            }
        }
    }

    /// 5MB を超えたら1世代だけ残して切り替える
    private static func rotateIfNeeded(_ url: URL) {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              size > 5_000_000 else { return }
        let old = url.deletingPathExtension().appendingPathExtension("1.log")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: url, to: old)
    }
}
