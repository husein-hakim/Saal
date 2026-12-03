import Foundation

/// One entry of models.json.
public struct ModelSpec: Codable, Sendable, Identifiable, Equatable {
    public enum Role: String, Codable, Sendable { case stt, cleanup }

    public var id: String
    public var role: Role
    public var `default`: Bool
    public var file: String
    public var url: URL
    public var sha256: String
    public var bytes: Int64
    public var license: String
}

public struct ModelManifest: Codable, Sendable {
    public var schema: Int
    public var models: [ModelSpec]

    public init(data: Data) throws {
        self = try JSONDecoder().decode(ModelManifest.self, from: data)
    }

    /// The manifest shipped inside SaalCore (Resources/models.json).
    public static func bundled() throws -> ModelManifest {
        guard let url = Bundle.module.url(forResource: "models", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try ModelManifest(data: Data(contentsOf: url))
    }

    public func defaultModel(for role: ModelSpec.Role) -> ModelSpec? {
        models.first { $0.role == role && $0.default }
    }

    public func model(id: String) -> ModelSpec? {
        models.first { $0.id == id }
    }
}

/// Where model files live. The same folder is used by scripts/fetch-models.sh and the
/// app, so a model fetched once from a clone is found by every build.
public struct ModelStore: Sendable {
    public let directory: URL
    public let manifest: ModelManifest

    public init(manifest: ModelManifest, directory: URL = ModelStore.defaultDirectory()) {
        self.manifest = manifest
        self.directory = directory
    }

    /// ~/Library/Application Support/Saal/Models, or $SAAL_MODELS_DIR when set.
    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let override = environment["SAAL_MODELS_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Saal/Models", isDirectory: true)
    }

    public func url(for model: ModelSpec) -> URL {
        directory.appendingPathComponent(model.file)
    }

    /// Cheap check used at launch: present and the right size. The full SHA-256
    /// check happens when a model is downloaded.
    public func isInstalled(_ model: ModelSpec) -> Bool {
        let path = url(for: model).path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? NSNumber else { return false }
        return size.int64Value == model.bytes
    }

    public func missingDefaultModels() -> [ModelSpec] {
        manifest.models.filter { $0.default && !isInstalled($0) }
    }
}
