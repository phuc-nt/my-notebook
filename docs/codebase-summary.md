# MyNotebook Codebase Summary

> Last updated: 2026-07-07  
> Scope: macOS 26+ / iOS 26+ Swift 6.2 / SwiftUI / SwiftData  
> Status: Shipped beta; multi-session notebook with offline LLM inference

## High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│ MyNotebook App (SwiftUI, single-source-of-truth state model)   │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  NotebookWorkspaceView  (3-zone workspace: Nguồn | Trò chuyện | Tài liệu)
│         ↓                      ↓                      ↓          │
│    SourceListView         ChatView              ArtifactsView   │
│                                                                 │
├─────────────────────────────────────────────────────────────────┤
│ Packages (SPM):                                                 │
│  • NotebookCore   → Models (Notebook, Source, Chat*, Artifact) │
│  • IngestKit      → Extraction & chunking pipeline             │
│  • RetrievalKit   → Hybrid search (BM25 + dense)               │
│  • LLMKit         → MLX inference lifecycle & embeddings       │
│  • ArtifactKit    → Structured artifact generation             │
├─────────────────────────────────────────────────────────────────┤
│ Storage: SwiftData (local-only, CloudKit OFF)                  │
│ LLM: MLX (Gemma/Qwen family via HuggingFace)                   │
└─────────────────────────────────────────────────────────────────┘
```

## Package Breakdown

### NotebookCore
**Models**: Single, versioned schema with lightweight migration (V1 → V2).

| Entity | Purpose | Key Fields |
|---|---|---|
| **Notebook** | Top-level container (mirrors NotebookLM concept) | id (UUID), title, createdAt, updatedAt; cascades sources, sessions, artifacts, notes |
| **Source** | Ingested document (extracted text + metadata) | id, kind (pdf/docx/web/text/etc), fullText, ingestState (enum), author, publisher, publishedDate |
| **Chunk** | Retrievable text segment with offsets & embeddings | id, text, charStart/charEnd (into Source.fullText), embedding, embedderID, contextPrefix |
| **ChatSession** | Conversation within a notebook | id, title, createdAt, updatedAt (V2+, for recency ordering) |
| **ChatMessage** | Single message (user or assistant, with citations) | id, role, text, createdAt; citations list |
| **Citation** | Maps [N] marker → target (chunk or section summary) | id, number, targetID (chunk/section UUID), targetKind |
| **Artifact** | Generated study material (summary/quiz/mindmap/etc) | id, kind, title, payloadJSON, schemaVersion, generationInstruction |
| **SectionSummary** | Auto-generated topic summaries from sources | id, sectionTitle, payloadJSON (summary text), citedChunks |
| **Note** | User-saved answer (V2+) — editable, convertible to source | id, title, content, sourceConverted flag |

**Schema Migration**:
- V1: Base schema (Notebook → Source → Chunk → ChatSession → ChatMessage → Citation → Artifact → SectionSummary).
- V2 (current): Adds ChatSession.updatedAt (optional, for recency), and Note model.
- Strategy: Additive-only changes use lightweight (inferred) migration; explicit stages only for destructive changes.

**Storage**: SwiftData with file protection keys (macOS/iOS security best-practice).

### IngestKit
Transforms documents (any format) → full text extraction → chunks with metadata.

| Extractor | Formats | Notes |
|---|---|---|
| **PDFTextExtractor** | .pdf | Per-page OCR (Vision API) for scanned PDFs; text PDFs use native PDFKit |
| **VisionOCRExtractor** | images (.png, .jpg, .heic) | Apple Vision framework; outputs text + confidence |
| **DocxExtractor** | .docx | Unzips OOXML, parses document.xml + styles |
| **PptxExtractor** | .pptx | Unzips, extracts text from slides |
| **XlsxExtractor** | .xlsx | Unzips, reads cell values (CSV-style per row) |
| **CSVTextExtractor** | .csv/.tsv | Parses delimited rows; handles Unicode BOM |
| **RTFTextExtractor** | .rtf | RTF-to-string parser (RTF is text-based) |
| **PlainTextExtractor** | .txt/.md | Direct UTF-8 read; handles TCVN3 (old Vietnamese) via NFD normalization |
| **HTMLTextExtractor** | .html | HTML-to-text (strips tags, preserves structure markers) |
| **WebContentFetcher** | URLs (http/https) | On-demand fetch + HTML extraction; requires user confirmation (WebURLGuard) |

**Flow**:
1. SourceIngestor.ingest() → picks extractor by file extension/UTType.
2. Extractor outputs ExtractedDocument (full text + optional metadata: author, publisher, publishedDate).
3. TextChunker segments by heuristic (words, sentences, overlap) — produces initial chunks with char offsets.
4. Enrichment stage (async, in-background):
   - Re-chunk if model loaded (real tokenizer sizing vs. char-approx).
   - Generate contextual prefixes (Contextual Retrieval, Anthropic).
   - Compute embeddings (BM25 automatic; dense via MLX embedder if available).

**State Machine**: extracted → approxChunked → chunked → prefixed → embedded → indexed (or failed).

### RetrievalKit
Hybrid dense + BM25 retrieval pipeline for answering questions within the small-context MLX window.

**Components**:
- **HybridMemoryIndex** — In-memory hybrid search; stores BM25 index + all chunk embeddings.
- **BM25** — Sparse retrieval (TF-IDF); works offline, no model needed.
- **EmbeddingProvider** — Dense vectors abstraction; wired to MLX embedder at query time.
- **RetrievalService** — Query orchestration (classify → rewrite+HyDE → embed → hybrid search → optional rerank).
- **QueryRouter** — Query classification (LLM decides: overview path vs. chunk retrieval).
- **RankFusion** — Reciprocal rank fusion (RRF) to merge BM25 + dense results.

**Query Pipeline** (RetrievalService.retrieve):
1. Classify — LLM decides: use existing summaries (overview path) or chunk retrieval?
2. Rewrite + HyDE — LLM generates rewritten query + hypothetical document snippet for embedding.
3. Embed — Query + hypothetical → dense vector (or skip if no embedder).
4. Hybrid Search — BM25 + dense (RRF merge) → ranked candidates (top 10 by default).
5. Optional Rerank — LLM ranks candidates again by relevance (expensive; configurable).
6. Cap & Return — Top N chunks (default 3) as RetrievalResult.targets.

**Constraints by Design**:
- Never loads whole corpus (small-context MLX, max 128k tokens).
- Deterministic degradation on LLM failures (fallback to raw question, BM25-only, etc.).
- All operations async/cancellable.

### LLMKit
Manages the on-device inference engine lifecycle: model downloads, RAM budgeting, engine selection.

**Model Lifecycle** (EngineHost):
- Detects device capabilities (RAM in GB, Apple Silicon check).
- Enforces combined RAM budget for chat model + embedder (default 60% of physical RAM).
- Downloads via HuggingFace on first run (caches in app-support).
- Tracks loading/ready/failed states (observable, main-actor).

**Engines**:
- **MLXTextEngine** — mlx-swift-lm backend; Gemma/Qwen quantized; Metal GPU, Apple Silicon only; streaming + tool-use.
- **AppleFMTextEngine** (optional) — Foundation Models (iOS 18.1+); zero-download fallback; private-on-device API; no local caching, no tool-use yet.

**Embedders**:
- **MLXEmbeddingProvider** — Vietnamese-optimized (bge-m3-multilingual via MLX).
- Falls back to CPU if MLX GPU unavailable.

**Model Catalog**:
- Curated list: Qwen3 1.7B (small), Gemma 4 E2B (balanced), Qwen3 4B, Qwen3 8B.
- Device tier defaults (6GB RAM → 1.7B; 8GB → 4B; 16GB → 8B).
- Model.id, displayName, sizeGB, minRAMGB, quantization (4-bit, etc).

### ArtifactKit
Generates structured study materials (summary, quiz, mindmap, infographic, flashcards).

**Artifacts**:
- **summary** — String (plain text); "Tóm tắt ngắn gọn, 1–2 đoạn".
- **quiz** — QuizPayload (questions + multi-choice answers); "Tạo 5 câu trắc nghiệm, 4 đáp án mỗi câu".
- **mindmap** — MindmapNode (hierarchical tree); "Lập sơ đồ tư duy".
- **infographic** — InfographicPayload (title, sections, stats); "Thiết kế infographic".
- **flashcards** — FlashcardsPayload (front/back pairs); "Tạo thẻ ghi nhớ".

**Generation Flow**:
1. User selects artifact kind + optional instruction.
2. ArtifactGenerators picks LLM prompt template + @Generable schema.
3. LLM streams structured JSON (Foundation Models' structured output).
4. ArtifactKit.validate() ensures schema + parses to Swift model.
5. Persisted as Artifact.payloadJSON (schema-versioned for future evolution).

**Regeneration**: User can re-run with same/different sources + custom instruction (persisted for replay).

---

## Data Flow: Ingest → Retrieve → Chat → Artifacts

```
User adds source (URL, file, paste)
       ↓
    IngestKit extracts text
       ↓
    TextChunker approx-segments
       ↓
    Source saved with fullText + ingestState=extracted
       ↓
[Background: EnrichmentCoordinator, paused during active chat]
       ↓
    Re-chunk (real tokenizer) → state=chunked
       ↓
    Generate contextual prefixes (Contextual Retrieval) → state=prefixed
       ↓
    Embed chunks (MLX embedder) → state=embedded
       ↓
    Index into HybridMemoryIndex (BM25 + vectors) → state=indexed
       ↓
═════════════════════════════════════════════════════
       ↓
User asks question
       ↓
    RetrievalService.retrieve():
      1. Classify (LLM)
      2. Rewrite + HyDE (LLM)
      3. Embed query (embedder)
      4. Hybrid search (BM25 + dense RRF)
      5. Optional rerank (LLM)
      → Returns top 3 chunks + metadata
       ↓
    AnswerPromptBuilder constructs:
      - Question + history context
      - Top 3 chunks (with nonce fence)
      - Few-shot examples (VN-first)
       ↓
    MLXTextEngine streams answer
       ↓
    CitationParser extracts [1], [2], [3] markers
       ↓
    ChatMessage persisted with citations list
       ↓
    UI renders answer + tappable citations
       ↓
═════════════════════════════════════════════════════
       ↓
User saves answer as Note OR generates artifact
       ↓
   If Note: can edit + convert back to Source (loop)
   If Artifact: LLM generates, renders, saved
```

---

## App Layer: NotebookWorkspaceView (3-Zone Workspace)

**Layout**:
- **Regular width** (iPad landscape, Mac): three zones side-by-side.
  - Zone 0 (left): SourceListView — sources, ingest status, search/filter.
  - Zone 1 (center): ChatView — messages, input, session bar.
  - Zone 2 (right): ArtifactsView + NotesListSection (Studio) — togglable.
- **Compact width** (iPhone): same zones as tabs (swipeable).

**State Owner**: NotebookWorkspaceView (hoisted, survives size-class flips).
- selectedSession — current ChatSession (nullable; ensures one session per turn).
- chatModel — ChatViewModel (holds active turn state, streaming progress).
- artifactsModel — ArtifactsViewModel (artifact list + regeneration state).
- showAddSource, showModelManager, showSessionBrowser — sheet triggers.

**ChatViewModel**:
- Holds selectedSession, messages query.
- run(question) → orchestrates ChatPipeline + UI callbacks (progress, chunks, citations).
- Cancellation support (user taps "Stop").
- Manages interactiveTurns counter (prevents background enrichment during active chat).

---

## Security & Privacy

| Aspect | Implementation | Notes |
|---|---|---|
| **Data at rest** | SwiftData with FileVault (macOS) / encrypted storage (iOS) | Local-only; no CloudKit |
| **Network** | WebURLGuard (user confirms before fetch) | Only for URL-sourced content; HTTPS + certificate pinning not yet implemented |
| **Prompt injection** | Nonce-fenced source content in prompts | Per-turn UUID delimiter prevents source text from forging answer boundaries |
| **Model weights** | Downloaded once, cached in app-support | No auto-update; user controls when to re-download via Model Manager |
| **Backup/Restore** | Manual export (staged restore in app; swipe-to-backup on home screen) | Deterministic ID fields (UUID) enable safe merge after restore |

---

## Key Architectural Decisions

1. **Hybrid Retrieval** — BM25 + dense vectors (not pure embedding search) because (a) BM25 handles rare terms, (b) dense alone too slow for small-context MLX, (c) RRF is interpretable.
2. **In-Memory Index** — No on-device vector DB dependency (VectorDB would bloat dependency chain); HybridMemoryIndex holds everything in RAM (acceptable for typical 1000–5000 chunks).
3. **Lightweight Schema Versioning** — V1→V2 purely additive, so SwiftData infers migration automatically (no explicit stage needed).
4. **Nonce-Fenced Prompts** — Prevents adversarial source text from breaking the answer parser (treats [citation] markers inside the source as literal text).
5. **Contextual Retrieval Prefix** — Chunk prefix stored at embed time, applied at retrieval; reduces false negatives for small chunks (Anthropic technique).
6. **RAM-Guarded Model Swapping** — Before loading a new model, cancel all background enrichment via EnrichmentCoordinator.cancelAll() to ensure old + new weights never coexist (RAM safety).

---

## Known Limitations & TODOs

| Item | Status | Notes |
|---|---|---|
| **Offline model delivery** | Deferred | Currently download-on-first-run; bundled models for air-gapped deployment TBD |
| **USB local model import** | Deferred | Users can't yet import model files from external drives |
| **KV caching** | Deferred | MLX-Swift-LM version doesn't expose KV cache; future upgrade may enable |
| **Overnight gates** | Deferred | No off-hours model optimization; runs at full inference speed always |
| **Reranker in-prompt** | Partial | LLM reranker is optional (configurable); heuristic-only currently is faster for most cases |
| **Apple Intelligence fallback** | Beta | AppleFMTextEngine exists but not exposed in UI; test only |

---

## Test Coverage

| Test Suite | Location | Scope |
|---|---|---|
| NotebookCoreTests | NotebookCore/Tests | Model init, schema validation, citations |
| IngestKitTests | IngestKit/Tests | Extractor correctness (PDF, docx, etc); chunking heuristics |
| RetrievalKitTests | RetrievalKit/Tests | BM25, cosine similarity, RRF rank fusion |
| LLMKitTests | LLMKit/Tests | ModelCatalog defaults, EngineLifecycle RAM guard |
| App Tests | MyNotebook/App/Tests | ChatPipeline E2E, citation parser, artifact schema, web security, onboarding hygiene |

---

## Development Notes

**Build**:
- Xcode 16+ (Swift 6.2 concurrency).
- swift build type-checks packages but MLX Metal shaders only compile under xcodebuild (app target).
- Test: swift test in package; xcodebuild test from app root.

**Code Style**:
- Kebab-case file names (e.g., chat-pipeline.swift); encourages clarity for LLM tools.
- Descriptive variable names; prefer self. in closures for clarity.
- SwiftUI previews for rapid iteration.

**Dependencies**:
- mlx-swift-lm (3.31.3+) — inference engine.
- mlx-swift (0.31.0+) — linear algebra.
- swift-transformers (1.3.0+) — tokenizers.
- swift-huggingface (0.9.0+) — model discovery.
- FoundationModels (iOS 18.1+, optional) — system LLM fallback.

---

End of codebase summary. For system architecture (layers, integration), see system-architecture.md.
