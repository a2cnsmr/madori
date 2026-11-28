import Foundation

/// 照合の対象になる、今開いているウィンドウ
public struct WindowCandidate: Equatable, Sendable {
    public var windowNumber: UInt32
    public var bundleID: String
    public var title: String?
    /// 同じアプリのウィンドウの中での順番（0始まり）
    public var orderInApp: Int
    public init(windowNumber: UInt32, bundleID: String, title: String?, orderInApp: Int) {
        self.windowNumber = windowNumber; self.bundleID = bundleID; self.title = title; self.orderInApp = orderInApp
    }
}

public enum MatchTier: String, Codable, Sendable, CaseIterable {
    case windowNumber   // 保存時と同じウィンドウ（同じセッション中）
    case exactTitle     // タイトル完全一致
    case partialTitle   // タイトル部分一致
    case order          // 同じアプリの中での順番

    public var label: String {
        switch self {
        case .windowNumber: "同じウィンドウ"
        case .exactTitle: "タイトル完全一致"
        case .partialTitle: "タイトル部分一致"
        case .order: "アプリ内の順番"
        }
    }
}

public struct Match: Equatable, Sendable {
    public var storedID: UUID
    public var windowNumber: UInt32
    public var tier: MatchTier
}

/// 段階式の同定（SPEC 3.4）: 番号 → タイトル完全一致 → 部分一致 → 順番。
/// 外れても諦めず次の手段を試す。1つのウィンドウは1つの保存情報にだけ対応する
public enum Matcher {
    public static func match(stored: [StoredWindow], live: [WindowCandidate]) -> [Match] {
        var result: [Match] = []
        var usedStored = Set<UUID>()
        var usedLive = Set<UInt32>()

        let bundles = Set(stored.map(\.bundleID))
        for bundle in bundles.sorted() {
            let s = stored.filter { $0.bundleID == bundle }.sorted { $0.orderInApp < $1.orderInApp }
            let l = live.filter { $0.bundleID == bundle }.sorted { $0.orderInApp < $1.orderInApp }

            func take(_ sw: StoredWindow, _ lw: WindowCandidate, _ tier: MatchTier) {
                result.append(Match(storedID: sw.id, windowNumber: lw.windowNumber, tier: tier))
                usedStored.insert(sw.id); usedLive.insert(lw.windowNumber)
            }
            func freeS() -> [StoredWindow] { s.filter { !usedStored.contains($0.id) } }
            func freeL() -> [WindowCandidate] { l.filter { !usedLive.contains($0.windowNumber) } }

            // 1. 同じウィンドウ番号
            for sw in freeS() {
                if let n = sw.windowNumber, let lw = freeL().first(where: { $0.windowNumber == n }) {
                    take(sw, lw, .windowNumber)
                }
            }
            // 2. タイトル完全一致（候補が1つに絞れるときだけ）
            for sw in freeS() {
                guard let t = normalized(sw.title) else { continue }
                let hits = freeL().filter { normalized($0.title) == t }
                if hits.count == 1 { take(sw, hits[0], .exactTitle) }
            }
            // 3. タイトル部分一致（どちらかがもう一方を含む。候補が1つに絞れるときだけ）
            for sw in freeS() {
                guard let t = normalized(sw.title), t.count >= 4 else { continue }
                let hits = freeL().filter { lw in
                    guard let u = normalized(lw.title), u.count >= 4 else { return false }
                    return u.contains(t) || t.contains(u)
                }
                if hits.count == 1 { take(sw, hits[0], .partialTitle) }
            }
            // 4. 残りを順番で対応付ける
            for (sw, lw) in zip(freeS(), freeL()) {
                take(sw, lw, .order)
            }
        }
        return result
    }

    static func normalized(_ title: String?) -> String? {
        guard let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// 同じアプリのウィンドウにウィンドウ番号の小さい順（作られた順）で順番を振る
    public static func assignOrder(_ items: [(bundleID: String, windowNumber: UInt32)]) -> [UInt32: Int] {
        var out: [UInt32: Int] = [:]
        for (_, group) in Dictionary(grouping: items, by: \.bundleID) {
            for (i, it) in group.sorted(by: { $0.windowNumber < $1.windowNumber }).enumerated() {
                out[it.windowNumber] = i
            }
        }
        return out
    }
}
