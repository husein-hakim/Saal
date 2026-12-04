import Foundation
import Testing
@testable import SaalCore

@Suite("Model manifest and store")
struct ModelStoreTests {
    static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()     // SaalCoreTests
        .deletingLastPathComponent()     // Tests
        .deletingLastPathComponent()     // SaalCore
        .deletingLastPathComponent()     // Packages
        .deletingLastPathComponent()     // repo root

    /// The real manifest in the source tree: the test fails if it stops decoding.
    static let manifestURL = repoRoot.appendingPathComponent("Packages/SaalCore/Sources/SaalCore/Resources/models.json")

    @Test func bundledManifestMatchesSourceFile() throws {
        let bundled = try ModelManifest.bundled()
        let source = try ModelManifest(data: Data(contentsOf: Self.manifestURL))
        #expect(bundled.models.map(\.id) == source.models.map(\.id))
    }

    @Test func repoManifestDecodes() throws {
        let manifest = try ModelManifest(data: Data(contentsOf: Self.manifestURL))
        #expect(manifest.schema == 1)
        #expect(manifest.defaultModel(for: .stt)?.id == "whisper-large-v3-turbo-q5_0")
        #expect(manifest.defaultModel(for: .cleanup)?.id == "qwen2.5-1.5b-instruct-q4_k_m")
        for model in manifest.models {
            #expect(model.sha256.count == 64)
            #expect(model.url.absoluteString.contains(model.file))
        }
    }

    @Test func exactlyOneDefaultPerRole() throws {
        let manifest = try ModelManifest(data: Data(contentsOf: Self.manifestURL))
        for role in [ModelSpec.Role.stt, .cleanup] {
            #expect(manifest.models.filter { $0.role == role && $0.default }.count == 1)
        }
    }

    @Test func environmentOverridesDirectory() {
        let url = ModelStore.defaultDirectory(environment: ["SAAL_MODELS_DIR": "/tmp/saal-models"])
        #expect(url.path == "/tmp/saal-models")
    }

    @Test func defaultDirectoryIsApplicationSupport() {
        #expect(ModelStore.defaultDirectory(environment: [:]).path.hasSuffix("Application Support/Saal/Models"))
    }

    @Test func wrongSizeCountsAsMissing() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manifest = try ModelManifest(data: Data(contentsOf: Self.manifestURL))
        let store = ModelStore(manifest: manifest, directory: directory)
        let whisper = try #require(manifest.defaultModel(for: .stt))
        try Data("truncated".utf8).write(to: store.url(for: whisper))

        #expect(store.isInstalled(whisper) == false)
        #expect(store.missingDefaultModels().map(\.id).contains(whisper.id))
    }
}
