import Foundation

/// 構成が落ち着いたときに、自動復元するかどうか・待機リストを作り直すかどうかを決める（SPEC 5.5、5.7）
public enum AutoRestoreDecision {
    /// モニターの「個体と配置」まで含めた指紋。
    /// 構成キー（内蔵／外部＋解像度）が同じでも、別のモニターへの差し替えや並べ方の変更で変わる
    public static func signature(_ displays: [DisplaySnapshot]) -> String {
        ConfigurationKey.ordered(displays).map { d in
            let b = d.bounds
            return "\(d.uuid)@\(Int(b.x)),\(Int(b.y)),\(Int(b.width))x\(Int(b.height))"
        }.joined(separator: "|")
    }

    public struct Outcome: Equatable, Sendable {
        /// 構成が変わった（待機リストは作り直す）
        public var configurationChanged: Bool
        /// 自動復元を行う
        public var restore: Bool
        public var trigger: Trigger?
    }

    public enum Trigger: String, Sendable {
        case display
        case wake
    }

    /// - Parameters:
    ///   - previous: 前回落ち着いたときの指紋
    ///   - current: 今の指紋
    ///   - woke: 前回からの間にスリープ復帰があったか
    public static func decide(previous: String, current: String, woke: Bool,
                              autoOnDisplayChange: Bool, autoOnWake: Bool) -> Outcome {
        let changed = previous != current
        // 同じ構成のままの通知の重なり（復帰でもない）なら何もしない。待機リストも残す
        guard changed || woke else { return Outcome(configurationChanged: false, restore: false, trigger: nil) }
        // 復帰と構成の変化が重なったら「復帰」として扱い、どちらかの設定がオンなら復元する
        let trigger: Trigger = woke ? .wake : .display
        let enabled = (woke && autoOnWake) || (changed && autoOnDisplayChange)
        return Outcome(configurationChanged: changed, restore: enabled, trigger: trigger)
    }
}
