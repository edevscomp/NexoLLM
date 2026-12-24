import Accelerate
import Foundation
import llama

/// Monotonic request counter. Bumping it cancels any in-flight generation.
final class Generation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    @discardableResult func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    var current: Int { lock.lock(); defer { lock.unlock() }; return value }
}

/// Local llama.cpp engine (Metal). All llama calls run on one serial queue.
/// Keeps the KV cache between requests so only the newly typed tokens are evaluated.
final class LLMEngine: @unchecked Sendable {
    /// `unloaded`: model freed to save memory; reloads on demand. `noModel`: nothing installed or chosen yet
    /// (a fresh install before the first download) — a normal state, not an error.
    enum State: Equatable { case idle, loading, noModel, ready(String), unloaded(String), failed(String) }

    /// Cancels normal requests (bumped on every keystroke).
    let generation = Generation()
    /// Cancels speculative look-ahead requests independently, so accepting a word doesn't kill them.
    let specGeneration = Generation()
    /// Cancels explicit user tasks (writing tools) only. Typing, focus or app switches bump `generation`,
    /// never this: closing the lookup bar must not kill the answer being written.
    let taskGeneration = Generation()
    /// Dedicated lane for Web Lookup summaries so synonyms or rewrites never cancel an active lookup.
    let lookupGeneration = Generation()
    /// Dedicated lane for synonyms so rewrites or lookups never cancel them.
    let synonymGeneration = Generation()
    var onStateChange: ((State) -> Void)?

    private let stateLock = NSLock()
    private var _state: State = .idle
    private var _modelPath = ""

    var state: State {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _state }
        set {
            stateLock.lock(); _state = newValue; stateLock.unlock()
            DispatchQueue.main.async { self.onStateChange?(newValue) }
        }
    }
    /// Path of the model currently loaded (or last loaded before being unloaded).
    var modelPath: String {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _modelPath }
        set { stateLock.lock(); _modelPath = newValue; stateLock.unlock() }
    }

    private let queue = DispatchQueue(label: "nexollm.llm", qos: .userInitiated)
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private var nVocab = 0
    private var cached: [llama_token] = []
    /// Prompts are ≤ ~1000 tokens (1500 chars of text + context header), so 2048 is plenty
    /// and keeps the KV cache a third smaller than 3072.
    private let nCtx = 2048
    /// Smaller micro-batch = smaller Metal compute buffer. Prompts are mostly reused from the KV cache.
    private let nBatch = 256
    /// Context parameters of the loaded model, kept to recreate the context after an idle release.
    private var contextParams = llama_context_default_params()
    /// Which counter cancels the job currently running on `queue`.
    private var activeGen: Generation?
    private static var backendReady = false

    /// Per-token flags computed once per model, so sampling never re-decodes token text.
    private struct Flag {
        static let wordStart: UInt8 = 1    // " word": leading space + a visible character, no newline/closing punct
        static let badStart: UInt8 = 2     // empty, control/unused, or contains a line break
        static let content: UInt8 = 4      // ≥ 3 Unicode letters, no punctuation (gets the repetition penalty)
        static let eog: UInt8 = 8
        static let digit: UInt8 = 16       // digits (and spaces) only: facts like dates may repeat freely
    }
    private var flags: [UInt8] = []
    /// Text of every token, flattened (`pieceOffsets[i]..<pieceOffsets[i+1]` in `pieceData`), for token healing & decoding.
    private var pieceData: [UInt8] = []
    private var pieceOffsets: [Int32] = []
    /// Token length of the last context header (memoized: the header is stable while typing in a field).
    private var headerMemo: (text: String, tokens: Int) = ("", 0)
    /// Penalties only look at tokens from here on: the draft. The context header holds facts the model *should* copy.
    private var penaltyFrom = 0
    /// A word whose first token has a probability below this is not suggested (the suggestion ends before it).
    private let uncertainWord: Float = 0.06

    // MARK: Loading

    func load(path: String, completion: (() -> Void)? = nil) {
        state = .loading
        modelPath = path
        generation.next(); specGeneration.next(); taskGeneration.next(); lookupGeneration.next(); synonymGeneration.next()
        queue.async { [self] in
            defer { if let completion { DispatchQueue.main.async(execute: completion) } }
            unloadLocked()
            if !Self.backendReady {
                // Disable ggml-metal's 200 Hz residency-set keep-alive loop (~1% idle CPU + ~100 wakeups/s).
                setenv("GGML_METAL_NO_RESIDENCY", "1", 0)
                llama_log_set({ level, text, _ in
                    guard level == GGML_LOG_LEVEL_ERROR, let text else { return }
                    fputs(String(cString: text), stderr)
                }, nil)
                llama_backend_init()
                Self.backendReady = true
            }
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
                if !path.isEmpty { Log.info("engine: model file missing: \((path as NSString).lastPathComponent)") }
                state = .noModel; return
            }
            var mp = llama_model_default_params()
            mp.n_gpu_layers = 999
            guard let m = llama_model_load_from_file(path, mp) else {
                state = .failed("Could not load model (unsupported or corrupted GGUF)"); return
            }
            var cp = llama_context_default_params()
            cp.n_ctx = UInt32(nCtx)
            cp.n_batch = UInt32(nBatch)
            cp.n_ubatch = UInt32(nBatch)
            cp.n_seq_max = 1
            cp.swa_full = true          // needed to roll the cache back to an arbitrary prefix
            cp.no_perf = true
            let cores = ProcessInfo.processInfo.activeProcessorCount
            cp.n_threads = Int32(max(1, min(2, cores - 2)))
            cp.n_threads_batch = Int32(max(1, min(4, cores - 2)))
            // Flash attention + 8-bit KV cache: half the KV memory and bandwidth (less heat).
            cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED
            cp.type_k = GGML_TYPE_Q8_0
            cp.type_v = GGML_TYPE_Q8_0
            var c = llama_init_from_model(m, cp)
            if c == nil {   // fallback for models/backends without FA support
                cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
                cp.type_k = GGML_TYPE_F16
                cp.type_v = GGML_TYPE_F16
                c = llama_init_from_model(m, cp)
            }
            guard let c else {
                llama_model_free(m)
                state = .failed("Could not create inference context"); return
            }
            model = m
            ctx = c
            contextParams = cp
            vocab = llama_model_get_vocab(m)
            nVocab = Int(llama_vocab_n_tokens(vocab))
            buildFlagsLocked()
            cached = []
            _ = generateLocked(prompt: "Hello", maxTokens: 1, id: nil)
            state = .ready((path as NSString).lastPathComponent)
        }
    }

    private func buildFlagsLocked() {
        guard let vocab else { return }
        var out = [UInt8](repeating: 0, count: nVocab)
        var buf = [CChar](repeating: 0, count: 128)
        var data: [UInt8] = []
        data.reserveCapacity(nVocab * 7)
        var offsets = [Int32](repeating: 0, count: nVocab + 1)
        let closingScalars: Set<Unicode.Scalar> = [",", ".", ";", ":", "!", "?", ")", "…", "—", "–", "»", "”", "]"]
        defer { pieceData = data; pieceOffsets = offsets }
        for i in 0..<nVocab {
            defer { offsets[i + 1] = Int32(data.count) }
            let t = llama_token(i)
            if llama_vocab_is_eog(vocab, t) || llama_vocab_is_control(vocab, t) { out[i] = Flag.eog | Flag.badStart; continue }
            var n = Int(llama_token_to_piece(vocab, t, &buf, Int32(buf.count), 0, false))
            if n < 0 {
                var big = [CChar](repeating: 0, count: -n)
                n = Int(llama_token_to_piece(vocab, t, &big, Int32(big.count), 0, false))
                if n > 0 { for j in 0..<n { data.append(UInt8(bitPattern: big[j])) } }
            } else if n > 0 {
                for j in 0..<n { data.append(UInt8(bitPattern: buf[j])) }
            }
            guard n > 0 else { out[i] = Flag.badStart; continue }
            let slice = data[(data.count - n)..<data.count]
            var f: UInt8 = 0
            let newline = slice.contains(10) || slice.contains(13)
            let visible = slice.contains { $0 > 32 }
            if newline { f |= Flag.badStart }
            let str = String(decoding: slice, as: UTF8.self)
            var letters = 0, punct = false, digits = 0, other = 0
            var firstVisibleScalar: Unicode.Scalar?
            for sc in str.unicodeScalars {
                if sc.value != 32 && firstVisibleScalar == nil { firstVisibleScalar = sc }
                if sc.properties.isAlphabetic { letters += 1; other += 1 }
                else if sc.value >= 48 && sc.value <= 57 { digits += 1 }
                else if sc.value != 32 {
                    other += 1
                    if closingScalars.contains(sc) || sc.properties.generalCategory == .otherPunctuation { punct = true }
                }
            }
            let closing = firstVisibleScalar.map { closingScalars.contains($0) } ?? false
            if slice.first == 32, visible, !newline, !closing { f |= Flag.wordStart }
            if letters >= 3, !punct, !newline { f |= Flag.content }
            if digits > 0, other == 0 { f |= Flag.digit }
            out[i] = f
        }
        flags = out
    }

    /// Frees the model's memory (weights + KV cache) while keeping the path for a quick reload.
    func unload() {
        guard case .ready(let name) = state else { return }
        generation.next(); specGeneration.next(); taskGeneration.next(); lookupGeneration.next(); synonymGeneration.next()
        queue.async { [self] in
            guard case .ready = state else { return }
            unloadLocked()
            state = .unloaded(name)
        }
    }

    /// Frees the model synchronously. Call before the process exits, or ggml-metal asserts.
    func shutdown() {
        generation.next(); specGeneration.next(); taskGeneration.next(); lookupGeneration.next(); synonymGeneration.next()
        queue.sync { unloadLocked() }
    }

    // MARK: Idle context release

    /// Idle: frees the KV cache and the Metal compute buffers but keeps the memory-mapped weights.
    func releaseContext() {
        queue.async { [self] in
            guard let c = ctx else { return }
            llama_free(c)
            ctx = nil
            cached = []
            Log.write("engine: context released (idle)")
        }
    }

    /// Recreates the context ahead of the first request after idle (overlaps the debounce delay).
    func wakeContext() {
        queue.async { [self] in _ = ensureContextLocked() }
    }

    private func ensureContextLocked() -> Bool {
        if ctx != nil { return true }
        guard let model else { return false }
        let started = Date()
        guard let c = llama_init_from_model(model, contextParams) else {
            failureLock.lock(); failureCount += 1; let fc = failureCount; failureLock.unlock()
            Log.info("engine: could not recreate context (\(fc) in a row)")
            return false
        }
        ctx = c
        cached = []
        Log.write(String(format: "engine: context recreated in %.0fms", Date().timeIntervalSince(started) * 1000))
        return true
    }

    private func unloadLocked() {
        failureLock.lock(); failureCount = 0; failureLock.unlock()
        if let ctx { llama_free(ctx) }
        if let model { llama_model_free(model) }
        ctx = nil; model = nil; vocab = nil; cached = []; flags = []; nVocab = 0; headerMemo = ("", 0)
        pieceData = []; pieceOffsets = []
    }

    // MARK: Completion

    struct Completion {
        let text: String
        /// Generation stopped because it hit `maxTokens` (last word may be cut).
        let truncated: Bool
    }

    func complete(prompt: String, header: String = "", mustStartWithSpace: Bool = false, heal: String = "",
                  maxTokens: Int, id: Int, speculative: Bool = false, instruction: Bool = false,
                  gen: Generation? = nil, completion: @escaping (Completion?) -> Void) {
        queue.async { [self] in
            activeGen = gen ?? (speculative ? specGeneration : (instruction ? taskGeneration : generation))
            let result = generateLocked(prompt: prompt, header: header, mustStartWithSpace: mustStartWithSpace,
                                        heal: Array(heal.utf8), maxTokens: maxTokens, id: id, instruction: instruction)
            activeGen = nil
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func cancelled(_ id: Int?) -> Bool {
        guard let id else { return false }
        return (activeGen ?? generation).current != id
    }

    private func generateLocked(prompt: String, header: String = "", mustStartWithSpace: Bool = false, heal: [UInt8] = [],
                                maxTokens: Int, id: Int?, instruction: Bool = false) -> Completion? {
        let reserve = maxTokens + (heal.isEmpty ? 0 : 8)
        guard !cancelled(id), let n = prefillLocked(prompt: prompt, reserve: reserve, id: id, header: header) else { return nil }
        if instruction { penaltyFrom = n }
        return greedyLocked(first: nil, mustStartWithSpace: mustStartWithSpace, heal: heal, maxTokens: maxTokens, id: id,
                            instruction: instruction)
    }

    // MARK: Token healing

    private func compatible(_ i: Int, _ need: ArraySlice<UInt8>) -> Bool {
        let a = Int(pieceOffsets[i]), b = Int(pieceOffsets[i + 1])
        let len = b - a
        guard len > 0, let first = need.first, pieceData[a] == first else { return false }
        let n = min(len, need.count)
        var k = 1
        var j = need.startIndex + 1
        while k < n { if pieceData[a + k] != need[j] { return false }; k += 1; j += 1 }
        return true
    }

    private func healCandidatesLocked(_ logits: UnsafeMutablePointer<Float>, need: ArraySlice<UInt8>, limit: Int) -> [llama_token] {
        guard pieceOffsets.count == nVocab + 1 else { return [] }
        var top: [(Float, Int)] = []
        for i in 0..<nVocab where flags[i] & (Flag.eog | Flag.badStart) == 0 {
            let l = logits[i]
            if top.count == limit, l <= top[limit - 1].0 { continue }
            guard compatible(i, need) else { continue }
            top.append((l, i)); top.sort { $0.0 > $1.0 }
            if top.count > limit { top.removeLast() }
        }
        return top.map { llama_token($0.1) }
    }

    private func headerTokensLocked(_ header: String) -> Int {
        guard !header.isEmpty else { return 0 }
        if headerMemo.text == header { return headerMemo.tokens }
        let n = max(0, tokenize(header).count - 1)
        headerMemo = (header, n)
        return n
    }

    func warm(prompt: String, reserve: Int, id: Int) {
        queue.async { [self] in
            activeGen = generation
            let started = Date()
            if let n = prefillLocked(prompt: prompt, reserve: reserve, id: id, chunk: 64) {
                Log.write(String(format: "engine: warmed %d tokens in %.0fms", n, Date().timeIntervalSince(started) * 1000))
            }
            activeGen = nil
        }
    }

    private func prefillLocked(prompt: String, reserve: Int, id: Int?, chunk chunkSize: Int? = nil, header: String = "") -> Int? {
        guard ensureContextLocked(), let ctx else { return nil }
        var tokens = tokenize(prompt)
        guard !tokens.isEmpty else { return nil }
        var protected = headerTokensLocked(header)
        let budget = max(16, nCtx - min(reserve, nCtx - 24) - 8)
        if tokens.count > budget {
            protected = max(0, protected - (tokens.count - budget))
            tokens = [tokens[0]] + tokens.suffix(budget - 1)   // keep BOS
        }
        penaltyFrom = min(protected, tokens.count)
        var n = zip(cached, tokens).prefix(while: { $0 == $1 }).count
        if n == tokens.count { n -= 1 }   // must evaluate at least one token to get logits
        let mem = llama_get_memory(ctx)
        if !llama_memory_seq_rm(mem, 0, Int32(n), -1) {
            llama_memory_clear(mem, true)
            n = 0
        }
        cached = Array(tokens[0..<n])
        var pending = Array(tokens[n...])
        while !pending.isEmpty {
            if cancelled(id) { return nil }
            let chunk = Array(pending.prefix(min(nBatch, chunkSize ?? nBatch)))
            pending.removeFirst(chunk.count)
            guard decode(chunk, ctx: ctx) else {
                llama_memory_clear(mem, true); cached = []; return nil
            }
            cached += chunk
        }
        return tokens.count
    }

    private func applyPenaltiesLocked(logits: UnsafeMutablePointer<Float>) {
        let n = cached.count
        guard n > 1, flags.count == nVocab else { return }
        let floor = min(penaltyFrom, n - 1)
        var counts: [llama_token: Int] = [:]
        counts.reserveCapacity(48)
        for i in max(floor, n - 64)..<n {
            let tok = cached[i]
            if Int(tok) < nVocab, flags[Int(tok)] & Flag.content != 0 { counts[tok, default: 0] += 1 }
        }
        for (tok, c) in counts {
            let idx = Int(tok)
            let v = logits[idx]
            logits[idx] = (v > 0 ? v / 1.16 : v * 1.16) - Float(c) * 0.10 - 0.06
        }
        let dryStart = max(floor, n - 160)
        guard dryStart < n - 1 else { return }
        let lastTok = cached[n - 1]
        for i in dryStart..<(n - 1) where cached[i] == lastTok {
            let idx = Int(cached[i + 1])
            guard idx >= 0, idx < nVocab, flags[idx] & Flag.digit == 0 else { continue }
            var matchLen = 1
            while matchLen < 8, i - matchLen >= dryStart, cached[i - matchLen] == cached[n - 1 - matchLen] {
                matchLen += 1
            }
            if matchLen >= 3 { logits[idx] -= 50 } else if matchLen == 2 { logits[idx] -= 5 }
        }
    }

    private func argmax(_ logits: UnsafeMutablePointer<Float>) -> Int {
        var value: Float = 0
        var index: vDSP_Length = 0
        vDSP_maxvi(logits, 1, &value, &index, vDSP_Length(nVocab))
        return Int(index)
    }

    private func sampleTokenLocked(step: Int, mustStartWithSpace: Bool, stopIfUncertain: Bool = false,
                                   continuePastEnd: Bool = false) -> llama_token? {
        guard let ctx, nVocab > 0, flags.count == nVocab, let logits = llama_get_logits_ith(ctx, -1) else { return nil }
        applyPenaltiesLocked(logits: logits)
        let top = argmax(logits)
        let needsWord = step > 0 || mustStartWithSpace
        if step > 0 {
            let ends = flags[top] & (Flag.badStart | Flag.eog) != 0
            if ends && continuePastEnd {
                // If the model strongly believes the message/thought is complete (>65%), stop cleanly instead of hallucinating.
                if topProbability(logits, target: top, maxLogit: logits[top]) > 0.65 {
                    return nil
                }
            } else {
                if stopIfUncertain, flags[top] & Flag.wordStart != 0,
                   topProbability(logits, target: top, maxLogit: logits[top]) < uncertainWord {
                    return nil
                }
                return llama_token(top)
            }
        }

        func allowed(_ i: Int) -> Bool {
            let f = flags[i]
            return f & (Flag.badStart | Flag.eog) == 0 && (!needsWord || f & Flag.wordStart != 0)
        }
        if allowed(top) { return llama_token(top) }
        var best = -1
        var bestLogit = -Float.infinity
        for i in 0..<nVocab where logits[i] > bestLogit && allowed(i) {
            bestLogit = logits[i]; best = i
        }
        guard best >= 0 else { return nil }
        if step > 0, continuePastEnd, topProbability(logits, target: best, maxLogit: logits[top]) < uncertainWord {
            return nil
        }
        return llama_token(best)
    }

    private func afterPunctuation(_ bytes: [UInt8]) -> Bool {
        guard let last = bytes.last(where: { $0 != 32 }) else { return false }
        return [46, 44, 59, 58, 33, 63].contains(last)   // . , ; : ! ?
    }

    private func afterSentenceEnd(_ bytes: [UInt8]) -> Bool {
        guard let last = bytes.last(where: { $0 != 32 }) else { return false }
        return last == 46 || last == 33 || last == 63
    }

    /// Zero-allocation softmax probability of `target` given `maxLogit` (only logits within 14 nats matter: e^-14 < 1e-6).
    private func topProbability(_ logits: UnsafeMutablePointer<Float>, target: Int, maxLogit: Float) -> Float {
        let targetShift = logits[target] - maxLogit
        if targetShift < -14 { return 0 }
        let floor = maxLogit - 14
        var sum: Float = 0
        for i in 0..<nVocab {
            let l = logits[i]
            if l >= floor { sum += expf(l - maxLogit) }
        }
        return sum > 0 ? expf(targetShift) / sum : 1
    }

    /// Greedy decoding from the current logits (healing steps do not consume `maxTokens`).
    private func greedyLocked(first: llama_token?, mustStartWithSpace: Bool = false, heal: [UInt8] = [],
                              maxTokens: Int, id: Int?, instruction: Bool = false) -> Completion? {
        guard let ctx, let vocab else { return nil }
        var bytes: [UInt8] = []
        var truncated = true
        var forced = first
        var hasWord = false
        var healSteps = 0
        var genSteps = 0
        while genSteps < maxTokens && healSteps <= 8 {
            if cancelled(id) { return nil }
            let t: llama_token
            let owed = bytes.count < heal.count
            if let f = forced {
                t = f; forced = nil
            } else if owed {
                guard let logits = llama_get_logits_ith(ctx, -1) else { return nil }
                applyPenaltiesLocked(logits: logits)
                guard let best = healCandidatesLocked(logits, need: heal[bytes.count...], limit: 1).first else { return nil }
                t = best
            } else if let sampled = sampleTokenLocked(step: heal.isEmpty ? genSteps : max(1, genSteps),
                                                      mustStartWithSpace: heal.isEmpty && mustStartWithSpace,
                                                      stopIfUncertain: !instruction && hasWord && !afterPunctuation(bytes),
                                                      continuePastEnd: !instruction && afterSentenceEnd(bytes)) {
                t = sampled
            } else {
                truncated = false; break
            }
            if llama_vocab_is_eog(vocab, t) || llama_vocab_is_control(vocab, t) { truncated = false; break }
            let piece = pieceBytes(t)
            if let nl = piece.firstIndex(of: 10) {
                bytes += piece[..<nl]; truncated = false; break
            }
            bytes += piece
            if owed {
                healSteps += 1
            } else {
                genSteps += 1
                if !hasWord { hasWord = piece.contains { ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 >= 128 } }
            }
            guard decode([t], ctx: ctx) else {
                llama_memory_clear(llama_get_memory(ctx), true); cached = []; truncated = false; break
            }
            cached.append(t)
        }
        if !heal.isEmpty {
            guard bytes.count >= heal.count, Array(bytes.prefix(heal.count)) == heal else { return nil }
            bytes.removeFirst(heal.count)
        }
        var text = String(decoding: bytes, as: UTF8.self)
        while text.hasSuffix("\u{FFFD}") { text.removeLast() }
        return Completion(text: text, truncated: truncated)
    }

    func alternatives(prompt: String, header: String = "", mustStartWithSpace: Bool = false, heal: String = "",
                      count: Int, maxTokens: Int, id: Int, completion: @escaping ([Completion]) -> Void) {
        queue.async { [self] in
            activeGen = generation
            var results: [Completion] = []
            defer { activeGen = nil; let r = results; DispatchQueue.main.async { completion(r) } }
            let healBytes = Array(heal.utf8)
            let reserve = maxTokens + (healBytes.isEmpty ? 0 : 8)
            guard ensureContextLocked(), let ctx, flags.count == nVocab,
                  let promptLen = prefillLocked(prompt: prompt, reserve: reserve, id: id, header: header),
                  let logits = llama_get_logits_ith(ctx, -1) else { return }
            applyPenaltiesLocked(logits: logits)
            let limit = count * 5
            var top: [llama_token] = []
            if !healBytes.isEmpty {
                top = healCandidatesLocked(logits, need: healBytes[...], limit: limit)
            } else {
                var scored: [(Float, llama_token)] = []
                for i in 0..<nVocab {
                    let l = logits[i]
                    guard scored.count < limit || l > scored.last!.0 else { continue }
                    let f = flags[i]
                    if f & (Flag.badStart | Flag.eog) != 0 { continue }
                    if mustStartWithSpace, f & Flag.wordStart == 0 { continue }
                    scored.append((l, llama_token(i))); scored.sort { $0.0 > $1.0 }
                    if scored.count > limit { scored.removeLast() }
                }
                top = scored.map { $0.1 }
            }
            let mem = llama_get_memory(ctx)
            var seen = Set<[UInt8]>()
            for t in top where results.count < count {
                if cancelled(id) { return }
                let rawKey = Array(pieceBytes(t)).drop { $0 == 32 }
                guard !rawKey.isEmpty, seen.insert(Array(rawKey)).inserted else { continue }
                if llama_memory_seq_rm(mem, 0, Int32(promptLen), -1) {
                    cached = Array(cached.prefix(promptLen))
                } else {
                    llama_memory_clear(mem, true); cached = []
                    guard prefillLocked(prompt: prompt, reserve: reserve, id: id, header: header) != nil else { return }
                }
                if let c = greedyLocked(first: t, mustStartWithSpace: mustStartWithSpace, heal: healBytes, maxTokens: maxTokens, id: id),
                   !c.text.isEmpty || !healBytes.isEmpty {
                    results.append(c)
                }
            }
        }
    }

    private func decode(_ toks: [llama_token], ctx: OpaquePointer) -> Bool {
        var toks = toks
        let ok = toks.withUnsafeMutableBufferPointer { buf in
            llama_decode(ctx, llama_batch_get_one(buf.baseAddress, Int32(buf.count))) == 0
        }
        failureLock.lock()
        let fc: Int
        if ok { failureCount = 0; fc = 0 } else { failureCount += 1; fc = failureCount }
        failureLock.unlock()
        if !ok { Log.info("engine: decode failed (\(fc) in a row)") }
        return ok
    }

    private var failureCount = 0
    private let failureLock = NSLock()
    var consecutiveFailures: Int { failureLock.lock(); defer { failureLock.unlock() }; return failureCount }

    private func tokenize(_ text: String) -> [llama_token] {
        guard let vocab else { return [] }
        let utf8Count = text.utf8.count
        var out = [llama_token](repeating: 0, count: utf8Count + 8)
        var n = llama_tokenize(vocab, text, Int32(utf8Count), &out, Int32(out.count), true, false)
        if n < 0 {
            out = [llama_token](repeating: 0, count: Int(-n))
            n = llama_tokenize(vocab, text, Int32(utf8Count), &out, Int32(out.count), true, false)
        }
        var toks = n > 0 ? Array(out.prefix(Int(n))) : []
        let bos = llama_vocab_bos(vocab)
        if bos >= 0, toks.first != bos { toks.insert(bos, at: 0) }
        return toks
    }

    private func pieceBytes(_ t: llama_token) -> ArraySlice<UInt8> {
        let i = Int(t)
        if i >= 0, i + 1 < pieceOffsets.count {
            return pieceData[Int(pieceOffsets[i])..<Int(pieceOffsets[i + 1])]
        }
        var buf = [CChar](repeating: 0, count: 64)
        var n = llama_token_to_piece(vocab, t, &buf, Int32(buf.count), 0, false)
        if n < 0 {
            buf = [CChar](repeating: 0, count: Int(-n))
            n = llama_token_to_piece(vocab, t, &buf, Int32(buf.count), 0, false)
        }
        return n > 0 ? ArraySlice(buf.prefix(Int(n)).map { UInt8(bitPattern: $0) }) : []
    }
}
