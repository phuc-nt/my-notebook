import SwiftUI

/// Shared empty-state pattern (redesign principle 2): every empty state carries its primary
/// action as a visible button — never a hint pointing at chrome the user must hunt for.
/// Optional button (nil = informational only, e.g. inside the onboarding wizard).
struct EmptyStateCTA: View {
    let title: String
    let systemImage: String
    let message: String
    var buttonTitle: String? = nil
    var buttonSystemImage: String = "plus"
    var buttonAction: (() -> Void)? = nil
    /// When the action exists but is currently unavailable, show it disabled WITH a reason.
    var disabledReason: String? = nil

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
            if let buttonTitle, let buttonAction {
                Button { buttonAction() } label: {
                    Label(buttonTitle, systemImage: buttonSystemImage)
                }
                .buttonStyle(.borderedProminent)
                .disabled(disabledReason != nil)
                if let disabledReason {
                    Text(disabledReason).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
