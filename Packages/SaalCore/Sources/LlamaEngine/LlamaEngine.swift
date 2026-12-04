import Foundation
internal import llama

public enum LlamaEngineError: Error, LocalizedError {
    case modelNotFound(URL)
    case couldNotLoadModel(URL)
    case couldNotCreateContext
    case tokenizationFailed

    public var errorDescription: String? {
        switch self {
        case .modelNotFound(let url): "Cleanup model not found at \(url.path). Run scripts/fetch-models.sh."
        case .couldNotLoadModel(let url): "Could not load the cleanup model at \(url.path)."
        case .couldNotCreateContext: "Could not create an inference context for the cleanup model."
        case .tokenizationFailed: "Could not tokenize the text for the cleanup model."
        }
    }
}

/// Owns one llama.cpp model + context. Like whisper, a llama context must only be
/// used by one caller at a time, hence an actor.
///
/// Current scope: load the model and tokenize, which proves llama.cpp and whisper.cpp
/// (each with its own ggml) coexist in one process. Generation lands with the cleanup step.
public actor LlamaEngine {
    private let handles: LlamaHandles
    public let contextLength: Int

    public init(modelURL: URL, contextLength: Int = 4096, useGPU: Bool = true) throws {
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw LlamaEngineError.modelNotFound(modelURL)
        }
        LlamaBackend.initializeOnce()

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = useGPU ? -1 : 0   // -1 = offload every layer to Metal

        guard let model = llama_model_load_from_file(modelURL.path, modelParams) else {
            throw LlamaEngineError.couldNotLoadModel(modelURL)
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(contextLength)
        contextParams.n_batch = UInt32(contextLength)

        guard let context = llama_init_from_model(model, contextParams) else {
            llama_model_free(model)
            throw LlamaEngineError.couldNotCreateContext
        }

        handles = LlamaHandles(model: model, context: context)
        self.contextLength = contextLength
    }

    /// Number of tokens `text` encodes to with this model's tokenizer.
    public func tokenCount(_ text: String) throws -> Int {
        try tokenize(text, addSpecial: false).count
    }

    func tokenize(_ text: String, addSpecial: Bool) throws -> [Int32] {
        let vocab = llama_model_get_vocab(handles.model)
        let utf8Count = Int32(text.utf8.count)
        var tokens = [Int32](repeating: 0, count: Int(utf8Count) + 8)
        var written = llama_tokenize(vocab, text, utf8Count, &tokens, Int32(tokens.count), addSpecial, true)
        if written < 0, written != Int32.min {
            // Negative = the buffer was too small; the magnitude is the size needed.
            tokens = [Int32](repeating: 0, count: Int(-written))
            written = llama_tokenize(vocab, text, utf8Count, &tokens, Int32(tokens.count), addSpecial, true)
        }
        guard written >= 0 else { throw LlamaEngineError.tokenizationFailed }
        return Array(tokens.prefix(Int(written)))
    }
}

/// Frees the context before the model, exactly once.
private final class LlamaHandles: @unchecked Sendable {
    let model: OpaquePointer
    let context: OpaquePointer
    init(model: OpaquePointer, context: OpaquePointer) {
        self.model = model
        self.context = context
    }
    deinit {
        llama_free(context)
        llama_model_free(model)
    }
}

enum LlamaBackend {
    /// llama_backend_init must run once per process. A `static let` initializer
    /// is lazy and thread-safe in Swift, which gives us "once" for free.
    private static let initialized: Bool = {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
        return true
    }()

    static func initializeOnce() { _ = initialized }
}
