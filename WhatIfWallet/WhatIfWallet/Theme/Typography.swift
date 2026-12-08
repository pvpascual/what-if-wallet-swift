import SwiftUI

/// Type tokens. All built on system text styles so Dynamic Type works (TRD Section 9.2).
enum AppFont {
    /// Count-up hero value on the Result screen.
    static let heroValue = Font.system(.largeTitle, design: .rounded).weight(.bold)
    static let cardTitle = Font.headline
    static let cardValue = Font.system(.title2, design: .rounded).weight(.semibold)
    static let price = Font.system(.title, design: .rounded).weight(.semibold)
    static let caption = Font.caption
    static let monoNumber = Font.body.monospacedDigit()
}
