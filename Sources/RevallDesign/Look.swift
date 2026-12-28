import SwiftUI

/// 画面どうしで揃える余白。ここに無い値を、画面ごとに書かない
public enum Space {
    /// 記号と文字の間
    public static let xs: CGFloat = 4
    /// 行の中の部品どうし
    public static let s: CGFloat = 8
    /// 帯の左右、まとまりの間
    public static let m: CGFloat = 12
    /// ポップオーバーとシートの内側
    public static let l: CGFloat = 20
}

/// 標準の部品が持たない色。ほかはシステムの色を名前で使う
public enum Look {
    /// レポートに書き込む赤ペン。書き出した PDF でも同じ色になるように値を固定する。紙面だけで使う
    public static let redPen = Color(.sRGB, red: 215 / 255, green: 15 / 255, blue: 39 / 255)
    /// 検索に一致した文字の背景
    public static let hit = Color(nsColor: .systemYellow).opacity(0.4)
    /// 紙面。ダークモードでも白のまま
    public static let paper = Color.white
    /// 見本の紙面の文字
    public static let paperInk = Color.black.opacity(0.88)
}
