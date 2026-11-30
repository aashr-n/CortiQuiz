import SwiftUI

// MARK: - Scope Menu

/// The toolbar menu that picks what a session studies: a region of the brain, or (quizzes)
/// the structures due for review. Each option shows how many structures it holds; options
/// with too few can't be picked. The button shows the scope's symbol; VoiceOver reads
/// "Study scope" and the scope.
struct ScopeMenu: View {
    @Binding var scope: StudyScope
    /// Items (distinct names) in each scope this mode can study.
    let counts: [StudyScope: Int]
    /// Offer "Due now" above the regions.
    var includesDue = false
    /// Regions with fewer items are disabled (the MRI quiz wants at least 4). "Due now" only
    /// needs one.
    var minimumCount = 1
    /// The line under an option; its item count when nil or when this returns nil.
    var detail: ((StudyScope) -> String?)? = nil

    var body: some View {
        Menu {
            if includesDue {
                Section {
                    option(.due)
                }
            }
            Section("Region") {
                ForEach(StudyRegion.allCases) { region in
                    option(.region(region))
                }
            }
        } label: {
            Label("Study scope", systemImage: scope.symbol)
        }
        .accessibilityLabel("Study scope")
        .accessibilityValue(scope.title)
        .accessibilityIdentifier("studyScope")
    }

    /// A checkmarked option: its title, then its count (or `detail`).
    private func option(_ choice: StudyScope) -> some View {
        let count = counts[choice] ?? 0
        let needed = choice == .due ? 1 : minimumCount
        let subtitle = detail?(choice) ?? Self.countText(count)
        return Toggle(isOn: Binding(
            get: { scope == choice },
            set: { isOn in if isOn { scope = choice } }
        )) {
            Label(choice.title, systemImage: choice.symbol)
            Text(subtitle)
        }
        .disabled(count < needed && scope != choice)
        .accessibilityHint(choice.detail)
    }

    static func countText(_ count: Int) -> String {
        count == 1 ? "1 structure" : "\(count) structures"
    }
}
