import SwiftUI

// MARK: - Quiz Format

/// How the 3D quiz asks: name the highlighted structure, or find the named one.
nonisolated enum QuizFormat: String, CaseIterable, Identifiable, Sendable {
    /// Four options for the structure highlighted in the brain (`QuizView`).
    case name
    /// Tap the named structure in the brain (`FindQuizView`).
    case find

    /// UserDefaults key of the format last used. The menu's "Review N due" sets `.name`,
    /// the format that can quiz just the due structures.
    static let storageKey = "quizFormat"

    var id: Self { self }

    var title: String {
        switch self {
        case .name: return "Name it"
        case .find: return "Find it"
        }
    }

    /// SF Symbol for the format picker.
    var symbol: String {
        switch self {
        case .name: return "list.bullet.rectangle"
        case .find: return "hand.tap"
        }
    }
}

// MARK: - 3D Quiz

/// The 3D quiz in either format, picked from the toolbar and remembered. Both formats read
/// the shared study scope (`StudyScope.storageKey`); switching starts a new session.
struct QuizModeView: View {
    @AppStorage(QuizFormat.storageKey) private var format: QuizFormat = .name

    var body: some View {
        Group {
            switch format {
            case .name: QuizView()
            case .find: FindQuizView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Quiz format", selection: $format) {
                        ForEach(QuizFormat.allCases) { option in
                            Label(option.title, systemImage: option.symbol)
                                .tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Quiz format", systemImage: format.symbol)
                }
                .accessibilityLabel("Quiz format")
                .accessibilityValue(format.title)
                .accessibilityIdentifier("quizFormat")
            }
        }
    }
}
