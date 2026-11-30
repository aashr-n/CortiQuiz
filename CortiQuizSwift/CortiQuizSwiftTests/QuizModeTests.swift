import Testing
@testable import CortiQuizSwift

struct QuizModeTests {
    @Test func formatsRoundTripThroughTheirRawValue() {
        for format in QuizFormat.allCases {
            #expect(QuizFormat(rawValue: format.rawValue) == format)
        }
        #expect(QuizFormat.allCases == [.name, .find])
        #expect(QuizFormat.name.title == "Name it")
        #expect(QuizFormat.find.title == "Find it")
    }

    @Test func formatAndScopeAreStoredUnderDifferentKeys() {
        #expect(QuizFormat.storageKey != StudyScope.storageKey)
    }
}
