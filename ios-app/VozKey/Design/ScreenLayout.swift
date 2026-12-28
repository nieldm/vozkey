import CoreGraphics

/// How the screens use the space they get. Decided by size, never by device: an iPad window can be
/// as narrow as an iPhone, and the iPhone Duo changes size when it folds.
enum ScreenLayout {
    /// Text and controls stop growing here, so a line stays readable on an iPad.
    static let readableWidth: CGFloat = 640
    /// The controls around the mic stay within reach of each other.
    static let controlsWidth: CGFloat = 460

    /// The main screen with the panel beside it. `width` is without the safe area: 867 on an open
    /// iPhone Duo held sideways, 820 or more on an 11" iPad.
    static func showsPanel(width: CGFloat) -> Bool { width >= 800 }

    /// The dictation column when the panel is beside it: about an iPhone's width.
    static func dictationWidth(in width: CGFloat) -> CGFloat { min(max(width * 0.45, 390), 540) }

    /// The Mando is wider than tall. It is turned sideways only where it does not fit upright.
    static func turnsMando(_ size: CGSize) -> Bool { size.width < 640 && size.height > size.width }

    /// The Llamada puts its controls beside the conversation.
    static func splitsCall(_ size: CGSize) -> Bool { size.width >= 700 && size.width > size.height }

    /// «Llamadas» shows the chat beside the list; narrower, the chat pushes over it. 669 on an open
    /// iPhone Duo upright. It takes the whole width: the panel steps aside meanwhile.
    static func splitsChats(width: CGFloat) -> Bool { width >= 660 }

    /// The list of «Llamadas» beside the chat.
    static func chatListWidth(in width: CGFloat) -> CGFloat { min(max(width * 0.4, 280), 380) }
}
