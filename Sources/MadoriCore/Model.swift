import Foundation
import CoreGraphics

// MARK: - Geometry

public struct Rect: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public init(_ r: CGRect) {
        self.init(x: r.minX, y: r.minY, width: r.width, height: r.height)
    }

    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// 各辺の差が tolerance 以内なら同じとみなす
    public func isClose(to other: Rect, tolerance: Double = 2) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    public func offsetBy(dx: Double, dy: Double) -> Rect {
        Rect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

public struct Size: Codable, Equatable, Hashable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

// MARK: - Layout file (SPEC 8章)

public enum DisplayKind: String, Codable, Sendable {
    case builtin
    case external
}

public struct DisplayReference: Codable, Equatable, Sendable {
    public var name: String
    public var uuid: String
    public var pixelSize: Size
    public var scale: Double
    public init(name: String, uuid: String, pixelSize: Size, scale: Double) {
        self.name = name; self.uuid = uuid; self.pixelSize = pixelSize; self.scale = scale
    }
}

public struct StoredDisplay: Codable, Equatable, Sendable {
    public var index: Int
    public var kind: DisplayKind
    /// 論理解像度（ポイント）
    public var size: Size
    /// 通常の Space（フルスクリーン用を除く）の数
    public var spaceCount: Int
    /// 照合には使わない参考情報
    public var reference: DisplayReference
    public init(index: Int, kind: DisplayKind, size: Size, spaceCount: Int, reference: DisplayReference) {
        self.index = index; self.kind = kind; self.size = size; self.spaceCount = spaceCount; self.reference = reference
    }
}

public struct StoredSpace: Codable, Equatable, Hashable, Sendable {
    /// そのモニターの通常の Space の中で何番目か（1始まり）。uuid が見つからないときの予備
    public var index: Int
    /// 主に照合に使う。スリープ復帰でも変わらない
    public var uuid: String
    public init(index: Int, uuid: String) { self.index = index; self.uuid = uuid }
}

public struct StoredWindow: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var bundleID: String
    public var appName: String
    public var title: String?
    /// 同じアプリのウィンドウの中での順番（0始まり）
    public var orderInApp: Int
    /// 間取りの displays[].index
    public var display: Int
    /// nil = Space を記録しない（すべてのデスクトップに割り当てたアプリ、Spaces 非対応時など）
    public var space: StoredSpace?
    /// そのモニターの左上を原点とした座標（ポイント）
    public var frame: Rect
    /// 保存時の CGWindowID。同じログインセッション中の照合の手がかり（アプリを再起動すると無効）
    public var windowNumber: UInt32?

    public init(id: UUID = UUID(), bundleID: String, appName: String, title: String?, orderInApp: Int,
                display: Int, space: StoredSpace?, frame: Rect, windowNumber: UInt32?) {
        self.id = id; self.bundleID = bundleID; self.appName = appName; self.title = title
        self.orderInApp = orderInApp; self.display = display; self.space = space
        self.frame = frame; self.windowNumber = windowNumber
    }
}

public struct Layout: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String?
    public var configurationKey: String
    public var displays: [StoredDisplay]
    public var windows: [StoredWindow]
    public var storedAt: Date

    public init(id: UUID = UUID(), name: String? = nil, configurationKey: String,
                displays: [StoredDisplay], windows: [StoredWindow], storedAt: Date = Date()) {
        self.id = id; self.name = name; self.configurationKey = configurationKey
        self.displays = displays; self.windows = windows; self.storedAt = storedAt
    }

    /// 表示用の名前（名前がなければ構成の説明）
    public var displayName: String {
        if let name, !name.isEmpty { return name }
        return ConfigurationKey.describe(configurationKey)
    }
}

public struct LayoutFile: Codable, Equatable, Sendable {
    public static let currentVersion = 2
    public var version: Int
    public var layouts: [Layout]

    public init(version: Int = LayoutFile.currentVersion, layouts: [Layout] = []) {
        self.version = version; self.layouts = layouts
    }

    public static func decode(_ data: Data) throws -> LayoutFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(LayoutFile.self, from: data)
    }

    public func encode() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    /// 1つの構成に間取りは1つ（SPEC 5.2、Q4）
    public func layout(forKey key: String) -> Layout? {
        layouts.first { $0.configurationKey == key }
    }

    public mutating func upsert(_ layout: Layout) {
        if let i = layouts.firstIndex(where: { $0.configurationKey == layout.configurationKey }) {
            layouts[i] = layout
        } else {
            layouts.append(layout)
        }
    }
}
