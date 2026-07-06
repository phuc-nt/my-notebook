import Foundation

/// The LLM operation ArtifactKit needs, abstracted so the package stays MLX-free and testable.
/// The app adapts a TextEngine to this. `complete` returns the full model output for a prompt.
public protocol ArtifactLLM: Sendable {
    func complete(system: String, user: String) async throws -> String
    /// Approximate token count for the compressor's budget math.
    func countTokens(_ text: String) async -> Int
    var contextWindow: Int { get }
}

/// Errors surfaced by generators (mapped to VN messages by the app).
public enum ArtifactError: Error, Sendable {
    case generationFailed(reason: String)
    case validationFailed(errors: [String])
    case emptyInput
}

/// Extracts the first balanced JSON object/array from possibly-fenced model output.
public enum JSONExtractor {
    public static func object(_ raw: String) -> Data? {
        let s = stripFences(raw)
        guard let start = s.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let open = s[start]
        let close: Character = open == "{" ? "}" : "]"
        var depth = 0
        var idx = start
        while idx < s.endIndex {
            let ch = s[idx]
            if ch == open { depth += 1 }
            else if ch == close { depth -= 1; if depth == 0 { return String(s[start...idx]).data(using: .utf8) } }
            idx = s.index(after: idx)
        }
        return nil
    }

    static func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if let fence = t.range(of: "```", options: .backwards) { t = String(t[..<fence.lowerBound]) }
        }
        return t
    }
}

/// Generic generate → parse → validate → repair-once loop for structured artifacts.
/// `parse` turns raw model output into a payload (nil on parse failure); `validate` returns errors
/// (empty = ok). On parse/validate failure, one repair call appends the errors and retries.
public struct StructuredGenerator: Sendable {
    private let llm: any ArtifactLLM
    public init(llm: any ArtifactLLM) { self.llm = llm }

    public func generate<Payload>(
        system: String,
        user: String,
        parse: @Sendable (String) -> Payload?,
        validate: @Sendable (Payload) -> [String]
    ) async throws -> Payload {
        let raw = try await llm.complete(system: system, user: user)
        if let payload = parse(raw) {
            let errors = validate(payload)
            if errors.isEmpty { return payload }
            // Repair pass.
            let repaired = try await repair(system: system, user: user, raw: raw, errors: errors)
            if let p = parse(repaired) {
                let e = validate(p)
                if e.isEmpty { return p }
                throw ArtifactError.validationFailed(errors: e)
            }
            throw ArtifactError.validationFailed(errors: errors)
        }
        // Parse failure → repair once.
        let repaired = try await repair(system: system, user: user, raw: raw, errors: ["output was not valid JSON in the required schema"])
        guard let p = parse(repaired) else { throw ArtifactError.generationFailed(reason: "unparseable after repair") }
        let e = validate(p)
        if e.isEmpty { return p }
        throw ArtifactError.validationFailed(errors: e)
    }

    private func repair(system: String, user: String, raw: String, errors: [String]) async throws -> String {
        let repairUser = """
        Your previous output had these problems:
        \(errors.map { "- \($0)" }.joined(separator: "\n"))

        Previous output:
        \(raw)

        Produce a corrected version that fixes ALL the problems. Output ONLY the required JSON/format, no prose, no code fences.

        Original request:
        \(user)
        """
        return try await llm.complete(system: system, user: repairUser)
    }
}
