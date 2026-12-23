import SwiftUI

/// Lists what each Olivia version added, newest first.
struct OliviaVersionNotesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppState.self) private var appState

    var body: some View {
        List(OliviaVersion.releases) { release in
            Section {
                ForEach(release.features) { feature in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: feature.title)
                                .font(.headline)
                            Text(verbatim: feature.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: feature.icon)
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(verbatim: "Olivia \(release.version)")
            } footer: {
                Text(verbatim: "\(release.date), built on Trio \(release.trioVersion)")
            }.listRowBackground(Color.chart)
        }
        .scrollContentBackground(.hidden)
        .background(appState.trioBackgroundColor(for: colorScheme))
        .navigationTitle("Release Notes")
        .navigationBarTitleDisplayMode(.inline)
    }
}
