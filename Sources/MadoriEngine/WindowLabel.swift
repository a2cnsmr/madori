import Foundation

/// ウィンドウの呼び名。画面にはタイトルも出すが、ログに書くかは使う側のアプリが決める
public struct WindowLabel: Equatable, Sendable, CustomStringConvertible {
    let app: String
    let title: String?

    public var description: String {
        if let title, !title.isEmpty { return "\(app)「\(title)」" }
        return app
    }

    var forLog: String { Log.includesTitles ? description : app }
}
