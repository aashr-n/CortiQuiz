import SwiftUI
import SceneKit

// MARK: - Atlas Loader

nonisolated enum AtlasLoader {

    /// Parsed once per app session; Swift initializes static lets lazily and thread-safely.
    private static let cached = parse()

    static func load() -> [BrainStructure] { cached }

    private static func parse() -> [BrainStructure] {
        guard let url = Bundle.main.url(forResource: "atlasStructure", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([AtlasEntry].self, from: data)
        else {
            print("Failed to load atlasStructure.json")
            return []
        }
        
        // Map DataSource IDs to model file names
        var dsToFile: [String: String] = [:]
        for e in entries where e.type == "DataSource" {
            if let src = e.source {
                let objName = src.replacingOccurrences(of: "models/", with: "")
                    .replacingOccurrences(of: ".vtk", with: "." + MeshFile.fileExtension)
                dsToFile[e.id] = objName
            }
        }
        
        // Parent of every structure and group, after AnatomyNames' regrouping: a merged
        // group's members join the group it merges into, and moved groups change parent.
        var parentMap: [String: String] = [:]
        for e in entries where e.type == "Group" {
            let group = AnatomyNames.mergedGroups[e.id] ?? e.id
            for m in e.member ?? [] { parentMap[m] = group }
        }
        for (group, parent) in AnatomyNames.movedGroups { parentMap[group] = parent }

        // Merged groups leave the hierarchy; each kept group lists its members after regrouping.
        let kept = entries.filter {
            ($0.type == "Structure" || $0.type == "Group") && AnatomyNames.mergedGroups[$0.id] == nil
        }
        var membersByGroup: [String: [String]] = [:]
        for e in kept {
            if let parent = parentMap[e.id] { membersByGroup[parent, default: []].append(e.id) }
        }

        // Build structures. Names are standardized here, so baseName, breadcrumbs and quiz
        // answers all use anatomical names (see AnatomyNames).
        var structures: [BrainStructure] = []
        for e in kept {
            let isGroup = e.type == "Group"
            let atlasName = e.annotation?.name ?? e.id.replacingOccurrences(of: "#", with: "")
            let name = AnatomyNames.name(id: e.id, atlasName: atlasName, isGroup: isGroup)
            let color = Color.fromRGB(e.renderOption?.color)
            
            var modelFile: String? = nil
            if let selectors = e.sourceSelector {
                for sel in selectors {
                    if sel.type.isGeometry, let ds = sel.dataSource {
                        modelFile = dsToFile[ds]
                        break
                    }
                }
            }
            
            structures.append(BrainStructure(
                id: e.id,
                name: name,
                color: color,
                modelFileName: modelFile,
                hierarchyPath: [],
                isGroup: isGroup,
                memberIDs: membersByGroup[e.id] ?? [],
                parentID: parentMap[e.id]
            ))
        }
        
        // Build hierarchy paths
        let structByID = Dictionary(structures.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in structures.indices {
            var path: [String] = []
            var current = structures[i].id
            // The depth cap stops a cycle a bad regrouping entry could create.
            while path.count < 32, let pid = parentMap[current], let parent = structByID[pid] {
                path.insert(parent.name, at: 0)
                current = pid
            }
            structures[i].hierarchyPath = path
        }
        
        return structures
    }
}
