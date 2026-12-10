import Foundation

/// Privacy-preserving reduction of a hardware key event.
/// Tew never inspects, logs, stores, or transmits character values.
public enum KeyCategory: String, Sendable, CaseIterable {
    case leftHand
    case rightHand
    case delete
    case shortcut

    /// Maps a hardware US-ANSI keyCode + modifier flags to a coarse hand/action category.
    public static func classify(keyCode: Int64, hasCommandOrControl: Bool) -> KeyCategory {
        if keyCode == 51 || keyCode == 117 {
            return .delete
        }
        if hasCommandOrControl {
            return .shortcut
        }
        // Left side of keyboard + Tab, CapsLock, Esc, Grave
        switch keyCode {
        case 0, 1, 2, 3, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 23, 48, 50, 53, 57:
            return .leftHand
        default:
            return .rightHand
        }
    }
}

public struct ReducedKeyEvent: Sendable, Equatable {
    public let timestamp: TimeInterval
    public let category: KeyCategory

    public init(timestamp: TimeInterval, category: KeyCategory) {
        self.timestamp = timestamp
        self.category = category
    }
}
