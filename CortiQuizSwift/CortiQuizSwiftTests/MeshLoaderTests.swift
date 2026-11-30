import Foundation
import Testing
import SceneKit
@testable import CortiQuizSwift

/// A `.cqmesh` file decoded byte by byte, independently of `MeshFile`, so the tests check
/// the loader against the format (see `tools/build_meshes.py`) rather than against itself.
private struct ParsedMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    init?(_ bytes: [UInt8]) {
        func u16(_ o: Int) -> UInt32 { UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> UInt32 { u16(o) | u16(o + 2) << 16 }
        func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }

        guard bytes.count >= 16, Array(bytes[0..<4]) == Array("CQMS".utf8), u16(4) == 1 else { return nil }
        let vertexCount = Int(u32(8))
        let indexCount = Int(u32(12))
        let width = u16(6) & 1 == 1 ? 2 : 4
        guard bytes.count == 16 + 24 * vertexCount + width * indexCount else { return nil }

        for i in 0..<vertexCount {
            let p = 16 + 12 * i
            let n = 16 + 12 * vertexCount + 12 * i
            positions.append(SIMD3(f32(p), f32(p + 4), f32(p + 8)))
            normals.append(SIMD3(f32(n), f32(n + 4), f32(n + 8)))
        }
        let start = 16 + 24 * vertexCount
        for i in 0..<indexCount {
            indices.append(width == 2 ? u16(start + 2 * i) : u32(start + 4 * i))
        }
    }
}

private let hippocampus = "Model_17_left_hippocampus"

private func bundledMeshData(_ name: String) throws -> Data {
    let url = try #require(Bundle.main.url(forResource: name, withExtension: MeshFile.fileExtension), "missing \(name)")
    return try Data(contentsOf: url)
}

private func parsedMesh(_ name: String) throws -> ParsedMesh {
    let bytes = try [UInt8](bundledMeshData(name))
    return try #require(ParsedMesh(bytes), "malformed \(name)")
}

@MainActor
struct MeshLoaderTests {

    @Test func theBundleHoldsExactlyTheBrainMeshes() throws {
        let names = Set(BrainSceneLoader.brainOnly(AtlasLoader.load()).compactMap(\.modelFileName))
        let bundled = Bundle.main.urls(forResourcesWithExtension: MeshFile.fileExtension, subdirectory: nil) ?? []
        #expect(Set(bundled.map(\.lastPathComponent)) == names)
        #expect((Bundle.main.urls(forResourcesWithExtension: "obj", subdirectory: nil) ?? []).isEmpty)
        for name in names {
            let data = try bundledMeshData(name.replacingOccurrences(of: "." + MeshFile.fileExtension, with: ""))
            #expect(MeshFile.layout(of: data) != nil, "malformed \(name)")
        }
    }

    /// The hippocampus has 16-bit indices; the white matter, past 65,536 vertices, 32-bit.
    @Test(arguments: [hippocampus, "Model_41_white_matter_of_right_cerebral_hemisphere"])
    func loadedGeometryMatchesTheFile(_ name: String) throws {
        let file = try parsedMesh(name)
        let node = try #require(ModelCache.shared.node(for: name + "." + MeshFile.fileExtension))
        let geometry = try #require(node.geometry)
        #expect(node.childNodes.isEmpty)
        #expect(geometry.materials.count == 1)
        #expect(geometry.elements.count == 1)
        let element = try #require(geometry.elements.first)
        #expect(element.primitiveType == .triangles)
        #expect(element.bytesPerIndex == (file.positions.count <= 65_536 ? 2 : 4))

        let mesh = TriangleMesh(node: node)
        let samePositions = mesh.vertices == file.positions
        let sameIndices = mesh.indices == file.indices
        #expect(samePositions)
        #expect(sameIndices)

        let normalSource = try #require(geometry.sources(for: .normal).first)
        #expect(normalSource.vectorCount == file.normals.count)
        #expect(normalSource.usesFloatComponents)
        #expect(normalSource.componentsPerVector == 3)
        #expect(normalSource.bytesPerComponent == 4)
        let normals: [SIMD3<Float>] = normalSource.data.withUnsafeBytes { raw in
            (0..<normalSource.vectorCount).map { i -> SIMD3<Float> in
                let p = normalSource.dataOffset + i * normalSource.dataStride
                return SIMD3(raw.loadUnaligned(fromByteOffset: p, as: Float.self),
                             raw.loadUnaligned(fromByteOffset: p + 4, as: Float.self),
                             raw.loadUnaligned(fromByteOffset: p + 8, as: Float.self))
            }
        }
        let sameNormals = normals == file.normals
        #expect(sameNormals)
        #expect(file.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-4 })

        // World-space vertices: the node's bounding box is the vertices' extent.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in file.positions {
            lo = pointwiseMin(lo, p)
            hi = pointwiseMax(hi, p)
        }
        let (bmin, bmax) = node.boundingBox
        #expect(simd_distance(SIMD3(bmin.x, bmin.y, bmin.z), lo) < 1e-3)
        #expect(simd_distance(SIMD3(bmax.x, bmax.y, bmax.z), hi) < 1e-3)
    }

    /// The MRI cut shader draws back faces as a structure's inside, so front faces
    /// (counter-clockwise) must face out, and the smooth normals with them.
    @Test func facesAndNormalsPointOutOfTheStructure() throws {
        let file = try parsedMesh(hippocampus)
        let v = file.positions
        var center = SIMD3<Float>(repeating: 0)
        for p in v { center += p }
        center /= Float(v.count)
        let outward = zip(v, file.normals).filter { simd_dot($0.0 - center, $0.1) > 0 }.count
        #expect(Double(outward) > 0.7 * Double(v.count))

        var agreeing = 0
        for t in stride(from: 0, to: file.indices.count, by: 3) {
            let a = Int(file.indices[t]), b = Int(file.indices[t + 1]), c = Int(file.indices[t + 2])
            let face = simd_cross(v[b] - v[a], v[c] - v[a])
            if simd_dot(face, file.normals[a] + file.normals[b] + file.normals[c]) > 0 { agreeing += 1 }
        }
        #expect(Double(agreeing) > 0.99 * Double(file.indices.count / 3))
    }

    @Test func malformedFilesAreRejected() throws {
        let good = try bundledMeshData(hippocampus)
        #expect(MeshFile.layout(of: good)?.bytesPerIndex == 2)

        var badMagic = good
        badMagic[0] = 0x58
        var badVersion = good
        badVersion[4] = 2
        var badFlags = good
        badFlags[6] = 3
        // The last index (16-bit) points past the last vertex.
        var badIndex = good
        badIndex[good.count - 2] = 0xFF
        badIndex[good.count - 1] = 0xFF
        // Claims one more vertex than the file holds.
        var badCount = good
        badCount[8] = badCount[8] &+ 1

        let cases: [Data] = [Data(), good.prefix(10), good.dropLast(), good + Data([0]),
                             badMagic, badVersion, badFlags, badIndex, badCount]
        for data in cases {
            #expect(MeshFile.layout(of: data) == nil)
            #expect(MeshFile.geometry(from: data) == nil)
        }
    }

    @Test func modelCacheIgnoresTheExtensionAndClonesDeeply() throws {
        #expect(ModelCache.shared.node(for: hippocampus + ".obj") != nil)
        #expect(ModelCache.shared.node(for: "Model_0_no_such_structure." + MeshFile.fileExtension) == nil)

        let a = try #require(ModelCache.shared.node(for: hippocampus + "." + MeshFile.fileExtension))
        let b = try #require(ModelCache.shared.node(for: hippocampus + "." + MeshFile.fileExtension))

        let distinctNodes = a !== b
        let distinctGeometry = a.geometry !== b.geometry
        let distinctMaterials = a.geometry?.materials.first !== b.geometry?.materials.first
        #expect(distinctNodes)
        #expect(distinctGeometry)
        #expect(distinctMaterials)
    }
}
