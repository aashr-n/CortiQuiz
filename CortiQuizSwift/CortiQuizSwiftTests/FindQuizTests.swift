import Testing
import SwiftUI
@testable import CortiQuizSwift

struct FindQuizTests {
    @Test func firstInScopeSkipsGhostsNearestFirst() {
        let ids = ["ghostA", "inB", "inC"]
        #expect(FindQuizLogic.firstInScope(ids, inScope: ["inB", "inC"]) == "inB")
        #expect(FindQuizLogic.firstInScope(ids, inScope: ["inC"]) == "inC")
        #expect(FindQuizLogic.firstInScope(ids, inScope: []) == nil)
        #expect(FindQuizLogic.firstInScope([], inScope: ["inB"]) == nil)
    }

    @Test func eitherHemisphereCounts() {
        let left = BrainStructure(id: "1", name: "left putamen", color: .red, modelFileName: nil, hierarchyPath: [], isGroup: false, memberIDs: [])
        let right = BrainStructure(id: "2", name: "right putamen", color: .red, modelFileName: nil, hierarchyPath: [], isGroup: false, memberIDs: [])
        #expect(FindQuizLogic.isCorrect(tappedBaseName: left.baseName, target: "putamen"))
        #expect(FindQuizLogic.isCorrect(tappedBaseName: right.baseName, target: "putamen"))
        #expect(!FindQuizLogic.isCorrect(tappedBaseName: "caudate nucleus", target: "putamen"))
    }

    @Test func promptHasNoSide() {
        #expect(FindQuizLogic.prompt(for: "putamen") == "Find the putamen")
    }

    @Test func paintBeforeAndAfterAnswer() {
        #expect(FindQuizLogic.paint(inScope: false, isTarget: false, isTapped: false, answered: false) == .ghost)
        #expect(FindQuizLogic.paint(inScope: true, isTarget: true, isTapped: false, answered: false) == .atlas)
        #expect(FindQuizLogic.paint(inScope: true, isTarget: true, isTapped: false, answered: true) == .correct)
        #expect(FindQuizLogic.paint(inScope: true, isTarget: false, isTapped: true, answered: true) == .incorrect)
        #expect(FindQuizLogic.paint(inScope: true, isTarget: false, isTapped: false, answered: true) == .atlas)
        #expect(FindQuizLogic.paint(inScope: false, isTarget: false, isTapped: false, answered: true) == .ghost)
    }

    @Test func scopeMembership() {
        #expect(FindScope.all.contains("anything"))
        #expect(FindScope.all.isAll)
        let scope = FindScope(baseNames: ["putamen"])
        #expect(scope.contains("putamen"))
        #expect(!scope.contains("thalamus"))
    }
}
