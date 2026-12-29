import SwiftUI

struct SectionHeaderView: View {
    @EnvironmentObject private var settings: SettingsStore

    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Theme.foreground)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(settings.accentColor)
            }
        }
    }
}
