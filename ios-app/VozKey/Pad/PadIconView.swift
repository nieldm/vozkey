import SwiftUI
import UIKit

/// A pad button's icon: an SF Symbol when the text names one, otherwise the text itself,
/// so an emoji or a couple of letters work too.
struct PadIcon: View {
    enum Content: Equatable {
        case symbol(String), text(String), none

        init(_ icon: String) {
            let icon = icon.trimmingCharacters(in: .whitespaces)
            if icon.isEmpty {
                self = .none
            } else if UIImage(systemName: icon) != nil {
                self = .symbol(icon)
            } else {
                self = .text(icon)
            }
        }
    }

    let content: Content

    init(_ icon: String) { content = Content(icon) }

    var body: some View {
        switch content {
        case .symbol(let name): Image(systemName: name)
        case .text(let text): Text(text).lineLimit(1).minimumScaleFactor(0.4)
        case .none: EmptyView()
        }
    }
}
