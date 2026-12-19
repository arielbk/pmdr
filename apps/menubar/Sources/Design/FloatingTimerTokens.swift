import SwiftUI

enum FloatingTimerLayout {
    static let puck = CGSize(width: 96, height: 96)
    static let pill = CGSize(width: 288, height: 96)
    static let extensionWidth = pill.width - puck.width
    static let expansion = Animation.smooth(duration: 0.26)
}

extension PmdrColor {
    static let floatingSecondary = Color(hex: 0x7C7E85)
    static let floatingPause = Color(hex: 0x8A8C93)
    static let floatingControl = Color(hex: 0x22242A)
    static let floatingControlBorder = Color(hex: 0x2C2E34)
    static let floatingBorder = Color(hex: 0x51535A)
}
