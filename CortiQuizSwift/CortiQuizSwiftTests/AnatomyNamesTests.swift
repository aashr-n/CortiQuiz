import Testing
import Foundation
@testable import CortiQuizSwift

// MARK: - Anatomy names

/// The atlas's coded names ("V-l", "VIIA crusI-l1", "FaGE nuclei") are replaced by
/// anatomical ones in `AtlasLoader` (see `AnatomyNames`).
@MainActor
struct AnatomyNamesTests {
    let brain = BrainSceneLoader.brainOnly(AtlasLoader.load())

    /// Atlas structure names and group ids exactly as the JSON has them, before renaming.
    private static func atlasKeys() -> (structureNames: Set<String>, groupIDs: Set<String>) {
        guard let url = Bundle.main.url(forResource: "atlasStructure", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([AtlasEntry].self, from: data)
        else { return ([], []) }
        var names: Set<String> = []
        var groups: Set<String> = []
        for e in entries {
            if e.type == "Structure" {
                names.insert(e.annotation?.name ?? e.id.replacingOccurrences(of: "#", with: ""))
            }
            if e.type == "Group" { groups.insert(e.id) }
        }
        return (names, groups)
    }

    /// Catches typos: a key that matches nothing silently renames nothing.
    @Test func everyRenameKeyMatchesTheAtlas() throws {
        let atlas = Self.atlasKeys()
        try #require(!atlas.structureNames.isEmpty && !atlas.groupIDs.isEmpty)
        for name in AnatomyNames.structures.keys {
            #expect(atlas.structureNames.contains(name), "no atlas structure named \"\(name)\"")
        }
        var groupIDs = Array(AnatomyNames.groups.keys)
        groupIDs += AnatomyNames.mergedGroups.keys
        groupIDs += AnatomyNames.mergedGroups.values
        groupIDs += AnatomyNames.movedGroups.keys
        groupIDs += AnatomyNames.movedGroups.values
        for id in groupIDs {
            #expect(atlas.groupIDs.contains(id), "no atlas group \(id)")
        }
        for target in AnatomyNames.mergedGroups.values {
            #expect(AnatomyNames.mergedGroups[target] == nil, "\(target) is merged away but is also a merge target")
        }
    }

    @Test func noNameIsAnAtlasCode() {
        // Lobule codes ("V-l", "IX-m", "I II-v", "VIIA crusI-l1"), "FaGE", "Dentate-nucleus",
        // and the atlas's zone groups.
        let code = #"[IVX]+[AB]?-[a-z]|crus[IVX]|FaGE|Dentate|hemispheric zone"#
        // Capitals only in Larsell numbers: "VI", "VIIA", "I–II", "IV–V".
        let larsell = #"^[IVX]+[AB]?(–[IVX]+[AB]?)?$"#
        for s in brain {
            for name in [s.name] + s.hierarchyPath where name != "Brain" {
                #expect(name.range(of: code, options: .regularExpression) == nil, "coded name \"\(name)\"")
                let words = name.components(separatedBy: CharacterSet(charactersIn: " (),"))
                for word in words where word.contains(where: \.isUppercase) {
                    #expect(word.range(of: larsell, options: .regularExpression) != nil, "\"\(word)\" in \"\(name)\"")
                }
            }
        }
    }

    @Test func cerebellarHemispherePiecesMergeIntoOneItemPerSide() {
        let byBase = Dictionary(grouping: brain, by: \.baseName)
        let lobules: [(baseName: String, pieces: Int)] = [
            ("anterior lobe of cerebellar hemisphere (III–V)", 8),
            ("simple lobule (VI)", 4),
            ("crus I (VIIA)", 6),
            ("crus II (VIIA)", 6),
            ("gracile lobule (VIIB)", 4),
            ("biventral lobule (VIII)", 8),
            ("cerebellar tonsil (IX)", 2),
            ("dentate nucleus", 2),
            ("fastigial, globose and emboliform nuclei", 2),
        ]
        for (base, pieces) in lobules {
            let members = byBase[base] ?? []
            #expect(members.count == pieces, "\(base): \(members.count) pieces")
            #expect(Set(members.map(\.name)) == ["left \(base)", "right \(base)"], "\(base)")
            for s in members {
                let side = s.name.hasPrefix("left") ? "left" : "right"
                #expect(Array(s.hierarchyPath.suffix(2)) == ["cerebellum", "\(side) cerebellar hemisphere"], "\(s.name): \(s.hierarchyPath)")
            }
        }
    }

    @Test func vermisLobulesAreMidlineItems() {
        let byBase = Dictionary(grouping: brain, by: \.baseName)
        let lobules: [(name: String, pieces: Int)] = [
            ("lingula (vermis I–II)", 2),
            ("central lobule (vermis III)", 2),
            ("culmen (vermis IV–V)", 4),
            ("declive (vermis VI)", 2),
            ("tuber (vermis VIIB)", 2),
            ("pyramis (vermis VIII)", 4),
            ("uvula (vermis IX)", 2),
            ("nodulus (vermis X)", 2),
        ]
        for (name, pieces) in lobules {
            let members = byBase[name] ?? []
            #expect(members.count == pieces, "\(name): \(members.count) pieces")
            // Both halves carry one name with no side, so they form one item.
            #expect(members.allSatisfy { $0.name == name }, "\(name)")
            for s in members {
                #expect(s.breadcrumb == "Rhombencephalon › Metencephalon › Cerebellum › Vermis", "\(s.id): \(s.breadcrumb)")
            }
        }
        // Both vermis halves are one group, so distractors come from the whole vermis.
        #expect(Set(brain.filter { $0.hierarchyPath.last == "vermis" }.map(\.parentID)).count == 1)
    }

    /// The "left"/"right" words in a name.
    private static func sides(of name: String) -> Set<String> {
        Set(name.split(whereSeparator: { !$0.isLetter }).map(String.init)).intersection(["left", "right"])
    }

    @Test func everySidedItemHasBothSides() {
        for (base, members) in Dictionary(grouping: brain, by: \.baseName) {
            var sides: Set<String> = []
            for s in members { sides.formUnion(Self.sides(of: s.name)) }
            #expect(sides.isEmpty || sides == ["left", "right"], "\(base): \(sides)")
        }
    }

    /// A "left …" structure never sits in a "right …" group, and a midline one in neither.
    @Test func sidesAgreeWithTheHierarchy() {
        for s in brain {
            let nameSides = Self.sides(of: s.name)
            for group in s.hierarchyPath {
                #expect(Self.sides(of: group).isSubset(of: nameSides), "\(s.name) is under \(group)")
            }
        }
    }

    @Test func itemIDsCoverEveryPieceOfAStructure() throws {
        let crus = try #require(brain.first { $0.name == "left crus I (VIIA)" })
        let ids = brain.itemIDs(of: crus)
        #expect(ids.count == 3)
        let names = Set(brain.filter { ids.contains($0.id) }.map(\.name))
        #expect(names == ["left crus I (VIIA)"])

        let culmen = try #require(brain.first { $0.name == "culmen (vermis IV–V)" })
        #expect(brain.itemIDs(of: culmen).count == 4)

        let putamen = try #require(brain.first { $0.name == "left putamen" })
        #expect(brain.itemIDs(of: putamen) == [putamen.id])
    }

    @Test func legacyBaseNamesMapOldProgressKeysToCurrentItems() {
        let legacy = AnatomyNames.legacyBaseNames
        #expect(legacy["VIIA crusI-l1"] == "crus I (VIIA)")
        #expect(legacy["VIIA crusI-m"] == "crus I (VIIA)")
        #expect(legacy["IV-v"] == "culmen (vermis IV–V)")
        #expect(legacy["V-v"] == "culmen (vermis IV–V)")
        #expect(legacy["FaGE nuclei"] == "fastigial, globose and emboliform nuclei")
        #expect(legacy["aqueduct"] == "cerebral aqueduct")
        #expect(legacy["putamen"] == nil)

        let current = Set(brain.map(\.baseName))
        for (oldBase, newBase) in legacy {
            #expect(current.contains(newBase), "\(oldBase) → \(newBase), which is not a current item")
            #expect(!current.contains(oldBase), "\(oldBase) is still a current item")
        }
    }

    /// 133 distinct names before renaming: the cerebellum's 32 coded names are now 18 items.
    @Test func itemCount() {
        #expect(brain.count == 255)
        #expect(Set(brain.map(\.baseName)).count == 119)
    }
}
