import Testing
@testable import CortiQuizSwift

/// Study regions against the bundled atlas: every quizzable item lands in exactly one
/// region, both hemispheres together.
struct RegionTests {
    let brain = BrainSceneLoader.brainOnly(AtlasLoader.load())

    private func items(in region: StudyRegion) -> Set<String> {
        Set(brain.filter { region.contains($0) }.map(\.baseName))
    }

    @Test func everyQuizzableStructureIsInExactlyOneRegion() {
        #expect(!brain.isEmpty)
        for s in brain {
            let regions = StudyRegion.anatomical.filter { $0.contains(s) }
            #expect(regions.count == 1, "\(s.name) is in \(regions)")
            #expect(StudyRegion.region(of: s) != .all)
            #expect(StudyRegion.all.contains(s))
        }
    }

    @Test func bothHemispheresOfAnItemShareARegion() {
        for (baseName, members) in Dictionary(grouping: brain, by: \.baseName) {
            let regions = Set(members.compactMap { StudyRegion.region(of: $0) })
            #expect(regions.count == 1, "\(baseName) is in \(regions)")
        }
    }

    @Test func theRegionsPartitionTheItems() {
        let all = items(in: .all)
        var union: Set<String> = []
        var total = 0
        for region in StudyRegion.anatomical {
            let regionItems = items(in: region)
            // The MRI quiz needs 4 per region; every region has plenty more.
            #expect(regionItems.count >= 4, "\(region) has \(regionItems.count)")
            total += regionItems.count
            union.formUnion(regionItems)
        }
        #expect(union == all)
        #expect(total == all.count)
    }

    @Test func itemsLandWhereStudentsLookForThem() {
        let expected: [(String, StudyRegion)] = [
            ("superior frontal gyrus", .cortex),
            ("entorhinal cortex", .cortex),
            ("central sulcus", .cortex),
            ("insula", .cortex),
            ("putamen", .subcortical),
            ("nucleus accumbens", .subcortical),
            ("hippocampus", .subcortical),
            ("amygdala", .subcortical),
            ("claustrum", .subcortical),
            ("pulvinar", .diencephalon),
            ("subthalamic nucleus", .diencephalon),
            ("pineal gland", .diencephalon),
            ("adenohypophysis", .diencephalon),
            ("substantia nigra", .brainstem),
            ("pons", .brainstem),
            ("medulla oblongata", .brainstem),
            ("dentate nucleus", .cerebellum),
            ("culmen (vermis IV–V)", .cerebellum),
            ("cerebellar white matter", .cerebellum),
            ("lateral ventricle", .ventriclesAndWhiteMatter),
            ("fourth ventricle", .ventriclesAndWhiteMatter),
            ("cerebral aqueduct", .ventriclesAndWhiteMatter),
            ("corpus callosum", .ventriclesAndWhiteMatter),
            ("fornix", .ventriclesAndWhiteMatter),
            ("optic tract", .ventriclesAndWhiteMatter),
            ("cerebral white matter", .ventriclesAndWhiteMatter),
        ]
        for (baseName, region) in expected {
            let members = brain.filter { $0.baseName == baseName }
            #expect(!members.isEmpty, "no \(baseName) in the atlas")
            for s in members {
                #expect(StudyRegion.region(of: s) == region, "\(s.name)")
            }
        }
    }

    @Test func scopesRoundTripThroughTheirRawValue() {
        for scope in StudyScope.quizScopes {
            #expect(StudyScope(rawValue: scope.rawValue) == scope)
        }
        #expect(StudyScope.quizScopes.count == StudyRegion.allCases.count + 1)
        #expect(StudyScope(rawValue: "cortex") == .region(.cortex))
        #expect(StudyScope(rawValue: "due") == .due)
        #expect(StudyScope(rawValue: "nonsense") == nil)
        #expect(StudyScope.due.region == nil)
        #expect(StudyScope.region(.brainstem).title == "Brainstem")
    }
}
