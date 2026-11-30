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
        
        // Build structures
        var structures: [BrainStructure] = []
        for e in entries where e.type == "Structure" || e.type == "Group" {
            let isGroup = e.type == "Group"
            let name = e.annotation?.name ?? e.id.replacingOccurrences(of: "#", with: "")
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
                memberIDs: e.member ?? []
            ))
        }
        
        // Build hierarchy paths
        let structByID = Dictionary(structures.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var parentMap: [String: String] = [:]
        for s in structures where s.isGroup {
            for m in s.memberIDs { parentMap[m] = s.id }
        }
        
        for i in structures.indices {
            structures[i].parentID = parentMap[structures[i].id]
            var path: [String] = []
            var current = structures[i].id
            while let pid = parentMap[current], let parent = structByID[pid] {
                path.insert(parent.name, at: 0)
                current = pid
            }
            structures[i].hierarchyPath = path
        }
        
        return structures
    }
}
