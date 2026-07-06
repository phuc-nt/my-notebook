import Foundation

/// Target output language for artifacts (all visible strings in this language regardless of source).
public enum ArtifactLanguage: String, Sendable { case vi, en
    var name: String { self == .vi ? "Vietnamese" : "English" }
}

/// Summary — markdown prose, length presets (tone presets CUT per plan).
public struct SummaryGenerator: Sendable {
    public enum Length: String, Sendable { case concise, standard, detailed }
    private let llm: any ArtifactLLM
    public init(llm: any ArtifactLLM) { self.llm = llm }

    public func generate(content: String, length: Length = .standard, language: ArtifactLanguage = .vi,
                         extraInstruction: String? = nil) async throws -> String {
        let lengthRule: String
        switch length {
        case .concise: lengthRule = "Provide a very brief summary in 2-3 sentences."
        case .standard: lengthRule = "Provide a moderate-length summary covering the main points."
        case .detailed: lengthRule = "Provide a detailed, comprehensive summary preserving all key information."
        }
        let system = """
        You write summaries of study materials in \(language.name). Use Markdown. Preserve key terms
        verbatim. \(lengthRule)\(extraInstruction.map { " Additional instruction: \($0)" } ?? "")
        Write everything in \(language.name) regardless of the source language.
        """
        let out = try await llm.complete(system: system, user: "Summarise the following:\n\n\(content)")
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Quiz — strict JSON via StructuredGenerator (§7).
public struct QuizGenerator: Sendable {
    private let gen: StructuredGenerator
    public init(llm: any ArtifactLLM) { self.gen = StructuredGenerator(llm: llm) }

    public func generate(content: String, count: Int = 5, difficulty: QuizDifficulty = .medium,
                         language: ArtifactLanguage = .vi, extraInstruction: String? = nil) async throws -> QuizPayload {
        let diff: String
        switch difficulty {
        case .easy: diff = "Easy: test recall of directly-stated facts; distractors clearly wrong."
        case .medium: diff = "Medium: require understanding; distractors plausible, related concepts."
        case .hard: diff = "Hard: test synthesis/application; distractors subtle near-misses."
        }
        let system = """
        You are a quiz generator. Output ONLY a JSON object: {"title": string, "questions": [
        {"prompt": string, "options": [4 strings], "correctIndex": 0-3, "explanation": string}]}.
        Write EVERY prompt, option, and explanation in \(language.name) regardless of source language.
        Generate exactly \(count) questions, each answerable from the source, one correct option +
        three plausible distractors. No "all/none of the above". \(diff)
        \(extraInstruction.map { "Additional: \($0)" } ?? "")
        """
        return try await gen.generate(
            system: system,
            user: "Content:\n\(content)",
            parse: { raw in JSONExtractor.object(raw).flatMap { try? JSONDecoder().decode(QuizPayload.self, from: $0) } },
            validate: QuizValidator.validate
        )
    }
}

/// Flashcards — strict JSON.
public struct FlashcardsGenerator: Sendable {
    private let gen: StructuredGenerator
    public init(llm: any ArtifactLLM) { self.gen = StructuredGenerator(llm: llm) }

    public func generate(content: String, count: Int = 10, language: ArtifactLanguage = .vi,
                         extraInstruction: String? = nil) async throws -> FlashcardsPayload {
        let system = """
        You generate study flashcards. Output ONLY JSON: {"cards": [{"question": string, "answer": string}]}.
        Write every question and answer in \(language.name) regardless of source language. Produce up to
        \(count) cards, each a self-contained Q/A from the source. \(extraInstruction.map { "Additional: \($0)" } ?? "")
        """
        return try await gen.generate(
            system: system,
            user: "Content:\n\(content)",
            parse: { raw in JSONExtractor.object(raw).flatMap { try? JSONDecoder().decode(FlashcardsPayload.self, from: $0) } },
            validate: FlashcardsValidator.validate
        )
    }
}

/// Mindmap — markdown outline parsed to a tree (§9).
public struct MindmapGenerator: Sendable {
    private let llm: any ArtifactLLM
    public init(llm: any ArtifactLLM) { self.llm = llm }

    public func generate(content: String, language: ArtifactLanguage = .vi,
                         extraInstruction: String? = nil) async throws -> MindmapNode {
        let system = """
        You are a mindmap generator. Output ONLY: first line "# Root Topic" (1-6 words), then a nested
        bullet list using "- " with 2 spaces of indentation per level. 4-7 top-level branches, 2-5
        sub-branches each, max depth 3. Each label 1-6 words, no trailing punctuation, no emoji/numbering.
        Write EVERY label in \(language.name) regardless of source language. No prose, no code fences.
        \(extraInstruction.map { "Additional: \($0)" } ?? "")
        """
        let gen = StructuredGenerator(llm: llm)
        return try await gen.generate(
            system: system,
            user: "Content:\n\(content)",
            parse: MindmapParser.parse,
            validate: MindmapValidator.validate
        )
    }
}

/// Infographic — multi-section JSON (§8), tolerant decode + structural validation.
public struct InfographicGenerator: Sendable {
    private let gen: StructuredGenerator
    public init(llm: any ArtifactLLM) { self.gen = StructuredGenerator(llm: llm) }

    public func generate(content: String, language: ArtifactLanguage = .vi,
                         extraInstruction: String? = nil) async throws -> InfographicPayload {
        let system = """
        You are a study-infographic generator. Output ONLY a JSON object {"title": string, "sections": [...]}.
        First section MUST be {"type":"hero","title":...}. Allowed section types: hero, stats, keypoints,
        steps, timeline, comparison, proscons, definitions, flashcards, callout, chart. Produce 3-5 sections,
        mixing at least 3 types. If the source has tables/numeric data, include a chart section (pie for ≤6
        percentage points, bar for categorical, line for temporal). comparison needs 2-6 columns and each
        row's values must match the column count. Write EVERY visible string in \(language.name).
        \(extraInstruction.map { "Additional: \($0)" } ?? "")
        """
        return try await gen.generate(
            system: system,
            user: "Content:\n\(content)",
            parse: { raw in JSONExtractor.object(raw).flatMap { try? InfographicPayload.decodeTolerant(from: $0) } },
            validate: InfographicValidator.validate
        )
    }
}
