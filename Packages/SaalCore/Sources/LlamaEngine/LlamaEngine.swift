import Foundation
internal import llama

public enum LlamaEngineError: Error, LocalizedError {
    case modelNotFound(URL)
    case couldNotLoadModel(URL)
    case couldNotCreateContext
    case tokenizationFailed
    case promptTooLong(tokens: Int, limit: Int)
    case chatTemplateFailed
    case inferenceFailed(code: Int32)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .modelNotFound(let url): "Cleanup model not found at \(url.path). Run scripts/fetch-models.sh."
        case .couldNotLoadModel(let url): "Could not load the cleanup model at \(url.path)."
        case .couldNotCreateContext: "Could not create an inference context for the cleanup model."
        case .tokenizationFailed: "Could not tokenize the text for the cleanup model."
        case .promptTooLong(let tokens, let limit): "The text is too long to clean up (\(tokens) tokens, limit \(limit))."
        case .chatTemplateFailed: "Could not format the prompt for the cleanup model."
        case .inferenceFailed(let code): "The cleanup model failed (code \(code))."
        case .timedOut: "The cleanup model took too long."
        }
    }
}

public struct ChatMessage: Sendable, Equatable {
    public enum Role: String, Sendable { case system, user, assistant }
    public var role: Role
    public var content: String
    public init(_ role: Role, _ content: String) {
        self.role = role
        self.content = content
    }
}

/// One completion, with the numbers SaalBench reports.
public struct Completion: Sendable, Equatable {
    public var text: String
    public var promptTokens: Int
    /// Prompt tokens whose KV cache was kept from the previous call (not recomputed).
    public var reusedPromptTokens: Int
    public var generatedTokens: Int
    public var prefillMs: Double
    public var generateMs: Double
}

/// Owns one llama.cpp model + context. Like whisper, a llama context must only be
/// used by one caller at a time, hence an actor.
///
/// Generation is greedy (always the most likely next token), so the same input
/// always gives the same output, which keeps evals reproducible.
public actor LlamaEngine {
    private let handles: LlamaHandles
    public let contextLength: Int

    /// Tokens currently held in the KV cache (sequence 0), in order. The next
    /// prompt usually starts with the same system prompt and examples, so only
    /// the part after the shared prefix is recomputed.
    private var cachedTokens: [Int32] = []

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

    /// Formats `messages` with the model's own chat template, then generates the
    /// assistant's reply.
    ///
    /// - Parameters:
    ///   - maxNewTokens: hard cap on generated tokens.
    ///   - timeout: wall-clock budget for the whole call; exceeding it throws `.timedOut`.
    public func complete(_ messages: [ChatMessage], maxNewTokens: Int, timeout: Duration) throws -> Completion {
        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start.advanced(by: timeout)

        let prompt = try format(messages)
        let tokens = try tokenize(prompt, addSpecial: true)
        guard tokens.count + maxNewTokens <= contextLength else {
            throw LlamaEngineError.promptTooLong(tokens: tokens.count + maxNewTokens, limit: contextLength)
        }

        // 1. Prefill: run the prompt through the model, reusing the cached prefix.
        let reused = reuseCachedPrefix(for: tokens)
        try process(Array(tokens[reused...]), startingAt: reused, logitsForLast: true)
        cachedTokens = tokens
        let prefillEnd = clock.now

        // 2. Generate one token at a time until end-of-turn, the cap, or the deadline.
        let vocab = llama_model_get_vocab(handles.model)
        let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        defer { llama_sampler_free(sampler) }

        var bytes: [UInt8] = []
        var generated = 0
        while generated < maxNewTokens {
            let token = llama_sampler_sample(sampler, handles.context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            bytes.append(contentsOf: piece(token, vocab: vocab))
            generated += 1

            if clock.now >= deadline { throw LlamaEngineError.timedOut }
            try Task.checkCancellation()
            try process([token], startingAt: cachedTokens.count, logitsForLast: true)
            cachedTokens.append(token)
        }

        return Completion(
            text: String(decoding: bytes, as: UTF8.self),
            promptTokens: tokens.count,
            reusedPromptTokens: reused,
            generatedTokens: generated,
            prefillMs: start.duration(to: prefillEnd).ms,
            generateMs: prefillEnd.duration(to: clock.now).ms
        )
    }

    /// Keeps the longest prefix shared with the cached tokens and drops the rest
    /// from the KV cache. Returns how many tokens are kept.
    private func reuseCachedPrefix(for tokens: [Int32]) -> Int {
        var shared = 0
        let limit = min(tokens.count - 1, cachedTokens.count)   // always recompute the last token for fresh logits
        while shared < limit, tokens[shared] == cachedTokens[shared] { shared += 1 }

        let memory = llama_get_memory(handles.context)
        if !llama_memory_seq_rm(memory, 0, Int32(shared), -1) {
            llama_memory_clear(memory, true)
            shared = 0
        }
        cachedTokens = Array(cachedTokens.prefix(shared))
        return shared
    }

    /// Feeds tokens to the model in batches; positions continue from `startingAt`.
    private func process(_ tokens: [Int32], startingAt firstPosition: Int, logitsForLast: Bool) throws {
        guard !tokens.isEmpty else { return }
        let batchSize = Int(llama_n_batch(handles.context))
        guard let batch = llama_batch_ext_init(handles.context) else { throw LlamaEngineError.couldNotCreateContext }
        defer { llama_batch_ext_free(batch) }

        var offset = 0
        while offset < tokens.count {
            llama_batch_ext_clear(batch)
            let end = min(offset + batchSize, tokens.count)
            for index in offset..<end {
                let slot = llama_batch_ext_add_token(batch, 0, tokens[index])
                guard slot >= 0 else { throw LlamaEngineError.inferenceFailed(code: slot) }
                var position = Int32(firstPosition + index)
                _ = llama_batch_ext_set_pos(batch, slot, &position)
                if logitsForLast, index == tokens.count - 1 {
                    _ = llama_batch_ext_set_output_logits(batch, slot, true)
                }
            }
            let status = llama_process(handles.context, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard status == 0 else {
                // The cache may now be partly written; start clean next time.
                llama_memory_clear(llama_get_memory(handles.context), true)
                cachedTokens = []
                throw LlamaEngineError.inferenceFailed(code: status)
            }
            offset = end
        }
    }

    private func piece(_ token: Int32, vocab: OpaquePointer?) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if count < 0 {
            buffer = [CChar](repeating: 0, count: Int(-count))
            count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        return buffer.prefix(max(0, Int(count))).map { UInt8(bitPattern: $0) }
    }

    /// Applies the chat template stored in the GGUF file (ChatML for Qwen2.5).
    private func format(_ messages: [ChatMessage]) throws -> String {
        let template = llama_model_chat_template(handles.model, nil)
        let roles = messages.map { strdup($0.role.rawValue) }
        let contents = messages.map { strdup($0.content) }
        defer { (roles + contents).forEach { free($0) } }
        let chat = zip(roles, contents).map { llama_chat_message(role: $0, content: $1) }

        let estimate = messages.reduce(0) { $0 + $1.content.utf8.count } * 2 + 512
        var buffer = [CChar](repeating: 0, count: estimate)
        var length = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        if length > Int32(buffer.count) {
            buffer = [CChar](repeating: 0, count: Int(length) + 1)
            length = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        }
        guard length > 0 else { throw LlamaEngineError.chatTemplateFailed }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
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

extension Duration {
    var ms: Double {
        let parts = components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}
