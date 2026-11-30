import Foundation
import SceneKit

// MARK: - Mesh File (.cqmesh)

/// Where each block of a validated `.cqmesh` file sits.
nonisolated struct MeshLayout {
    static let headerSize = 16

    let vertexCount: Int
    let indexCount: Int
    /// 2 (UInt16) or 4 (UInt32).
    let bytesPerIndex: Int

    var positionsOffset: Int { Self.headerSize }
    var normalsOffset: Int { positionsOffset + vertexCount * 12 }
    var indicesOffset: Int { normalsOffset + vertexCount * 12 }
    var byteCount: Int { indicesOffset + indexCount * bytesPerIndex }
}

/// The app's binary brain meshes, built from the atlas VTK models by
/// `tools/build_meshes.py`. Little-endian:
///
///     offset    size        field
///     0         4           magic "CQMS"
///     4         2           version (1)
///     6         2           flags: bit 0 set = 16-bit indices, clear = 32-bit
///     8         4           vertex count V
///     12        4           index count I (3 per triangle)
///     16        12·V        positions, float32 x y z (atlas millimetres = world space)
///     16+12·V   12·V        smooth unit vertex normals, float32 x y z
///     16+24·V   2·I or 4·I  triangle vertex indices, counter-clockwise front faces
nonisolated enum MeshFile {
    static let fileExtension = "cqmesh"

    /// "CQMS" read as a little-endian UInt32.
    private static let magic: UInt32 = 0x534D_5143
    private static let version: UInt16 = 1
    private static let uint16IndicesFlag: UInt16 = 1

    /// The layout of `data`, or nil if it isn't a well-formed mesh: wrong magic, version or
    /// flags, no triangles, a size that doesn't match the header, or an index past the
    /// last vertex.
    static func layout(of data: Data) -> MeshLayout? {
        guard data.count >= MeshLayout.headerSize else { return nil }
        return data.withUnsafeBytes { raw -> MeshLayout? in
            let magic = UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
            let version = UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt16.self))
            let flags = UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: 6, as: UInt16.self))
            let vertexCount = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
            let indexCount = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self)))
            guard magic == Self.magic, version == Self.version, flags & ~Self.uint16IndicesFlag == 0,
                  vertexCount > 0, indexCount > 0, indexCount % 3 == 0
            else { return nil }

            let small = flags & Self.uint16IndicesFlag != 0
            let layout = MeshLayout(vertexCount: vertexCount, indexCount: indexCount, bytesPerIndex: small ? 2 : 4)
            guard raw.count == layout.byteCount else { return nil }

            // An index past the end would make the GPU read outside the vertex buffers.
            let start = layout.indicesOffset
            var maxIndex = 0
            if small {
                for i in 0..<indexCount {
                    maxIndex = max(maxIndex, Int(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: start + i * 2, as: UInt16.self))))
                }
            } else {
                for i in 0..<indexCount {
                    maxIndex = max(maxIndex, Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: start + i * 4, as: UInt32.self))))
                }
            }
            return maxIndex < vertexCount ? layout : nil
        }
    }

    /// SceneKit geometry for a mesh file: positions and normals read in place from `data`
    /// (memory-mapped by `ModelCache`, so they stay clean, evictable pages), one triangle
    /// element, and one material for the style helpers to restyle. Nil if `data` is malformed.
    static func geometry(from data: Data) -> SCNGeometry? {
        guard let layout = layout(of: data) else { return nil }
        let floatSize = MemoryLayout<Float>.size
        let positions = SCNGeometrySource(
            data: data,
            semantic: .vertex,
            vectorCount: layout.vertexCount,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: floatSize,
            dataOffset: layout.positionsOffset,
            dataStride: 3 * floatSize
        )
        let normals = SCNGeometrySource(
            data: data,
            semantic: .normal,
            vectorCount: layout.vertexCount,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: floatSize,
            dataOffset: layout.normalsOffset,
            dataStride: 3 * floatSize
        )
        let triangles = SCNGeometryElement(
            data: data.subdata(in: (data.startIndex + layout.indicesOffset)..<(data.startIndex + layout.byteCount)),
            primitiveType: .triangles,
            primitiveCount: layout.indexCount / 3,
            bytesPerIndex: layout.bytesPerIndex
        )
        let geometry = SCNGeometry(sources: [positions, normals], elements: [triangles])
        // Every style helper (`applyStyle`, `applyGlow`, `installCutShader`, …) works through
        // `geometry.materials`, so there must be one: SceneKit's default (white, Blinn).
        geometry.materials = [SCNMaterial()]
        return geometry
    }
}

// MARK: - Model Cache

/// Loads each bundled mesh once per app session and hands out deep clones, so every mode
/// can restyle its own copy.
nonisolated final class ModelCache: @unchecked Sendable {
    static let shared = ModelCache()
    private var cache: [String: SCNNode] = [:]
    private let queue = DispatchQueue(label: "modelcache")

    /// A deep clone of the bundled mesh `fileName` (a `BrainStructure.modelFileName`; its
    /// extension is ignored), with the geometry on the node itself, in world space. Nil if
    /// the file is missing or malformed. Loading and cloning both happen on the serial
    /// queue, so two modes loading at once never read the same file twice or clone a
    /// template from two threads.
    func node(for fileName: String) -> SCNNode? {
        queue.sync {
            if let cached = cache[fileName] { return Self.deepClone(cached) }
            guard let node = Self.load(fileName) else { return nil }
            cache[fileName] = node
            return Self.deepClone(node)
        }
    }

    private static func load(_ fileName: String) -> SCNNode? {
        let name = (fileName as NSString).deletingPathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: MeshFile.fileExtension),
              let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let geometry = MeshFile.geometry(from: data)
        else { return nil }
        let node = SCNNode(geometry: geometry)
        node.name = fileName
        return node
    }

    /// Deep clone: copies geometry + materials so mutations don't bleed across modes
    static func deepClone(_ node: SCNNode) -> SCNNode {
        let clone = node.clone()
        if let geom = clone.geometry {
            clone.geometry = geom.copy() as? SCNGeometry
            clone.geometry?.materials = geom.materials.map { $0.copy() as! SCNMaterial }
        }
        for child in clone.childNodes {
            let deepChild = deepClone(child)
            clone.replaceChildNode(child, with: deepChild)
        }
        return clone
    }
}
