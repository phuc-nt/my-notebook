# MyNotebook System Architecture

> Last updated: 2026-07-08  
> Scope: Layers, data models, integration points, and decision trade-offs  
> Audience: Developers, architects, future contributors

## Layered Architecture

```
┌───────────────────────────────────────────────────────┐
│ UI Layer (SwiftUI)                                    │
│  NotebookWorkspaceView (3-zone workspace)             │
│  ├─ SourceListView (left zone)                        │
│  ├─ ChatView (center zone)                            │
│  └─ ArtifactsView / NotesListSection (right zone)     │
├───────────────────────────────────────────────────────┤
│ ViewModel Layer (@Observable)                         │
│  ├─ ChatViewModel (chat state + turns)                │
│  ├─ ArtifactsViewModel (artifact generation/list)     │
│  └─ ModelStatusChip (engine state UI binding)         │
├───────────────────────────────────────────────────────┤
│ Coordination Layer (App-level state owners)           │
│  ├─ EngineHost (model lifecycle, RAM guard)           │
│  ├─ EnrichmentCoordinator (background indexing)       │
│  └─ NotebookStore (SwiftData modelContext)            │
├───────────────────────────────────────────────────────┤
│ Business Logic Packages (SPM)                         │
│  ├─ ChatPipeline (orchestrate retrieval → LLM stream) │
│  ├─ RetrievalService (hybrid BM25 + dense search)     │
│  ├─ SourceIngestor (extract + chunk documents)        │
│  ├─ Enrichment (contextual prefix, embedding)         │
│  ├─ ArtifactGenerators (structured generation)        │
│  └─ AnswerPromptBuilder (citation-grounded prompts)   │
├───────────────────────────────────────────────────────┤
│ Model Layer (NotebookCore + SwiftData)                │
│  ├─ Notebook, Source, Chunk, ChatSession, ChatMessage │
│  ├─ Artifact, Citation, Note, SectionSummary          │
│  └─ Schema versioning (V1, V2, migration plan)        │
├───────────────────────────────────────────────────────┤
│ Infrastructure Layer                                  │
│  ├─ LLMKit (MLX inference engine + embeddings)        │
│  ├─ IngestKit (document extraction + chunking)        │
│  ├─ RetrievalKit (hybrid indexing + search)           │
│  ├─ ArtifactKit (structured output generation)        │
│  └─ Storage (SwiftData with file protection)          │
├───────────────────────────────────────────────────────┤
│ External Integrations                                 │
│  ├─ MLX-Swift-LM (inference via Metal GPU)            │
│  ├─ HuggingFace Hub (model downloads via swift-hf)    │
│  ├─ Apple Vision (OCR for scanned PDFs)               │
│  ├─ Foundation Models (optional zero-download LLM)    │
│  └─ URLSession (web content fetching)                 │
└───────────────────────────────────────────────────────┘
```

---

## Core Data Models & Relationships

```
Notebook (per user session)
  ├─ sources: [Source]
  ├─ sessions: [ChatSession]
  ├─ artifacts: [Artifact]
  ├─ sectionSummaries: [SectionSummary]
  └─ notes: [Note]

Source (ingested document)
  ├─ fullText: String (extraction anchor for char offsets)
  ├─ chunks: [Chunk]
  ├─ sectionSummaries: [SectionSummary]
  ├─ kind: SourceKind (pdf, docx, web, text, image, slides, sheet)
  ├─ ingestState: IngestState (extracted → indexed)
  └─ metadata: author, publisher, publishedDate

Chunk (retrievable segment)
  ├─ text: String
  ├─ charStart, charEnd: Int (offsets into Source.fullText)
  ├─ embedding: [Float]? (dense vector for retrieval)
  ├─ embedderID: String? (tags vector source)
  ├─ contextPrefix: String? (Anthropic Contextual Retrieval)
  └─ embeddedWithPrefix: Bool (tracks prefix staleness)

ChatSession (conversation within notebook)
  ├─ id: UUID (stable app-owned identity)
  ├─ messages: [ChatMessage]
  ├─ title: String
  ├─ createdAt, updatedAt: Date (updatedAt added V2+)
  └─ lastActivity: Date (computed from updatedAt ?? createdAt)

ChatMessage (single turn)
  ├─ role: ChatRole (.user, .assistant)
  ├─ text: String (contains [N] markers for citations)
  ├─ citations: [Citation] (resolved [N] → targets)
  └─ createdAt: Date

Citation (link [N] marker to chunk/section)
  ├─ number: Int (the N in [N])
  ├─ targetID: String (UUID of Chunk or SectionSummary)
  └─ targetKind: CitationTargetKind (.chunk, .section)

Artifact (generated study material)
  ├─ kind: ArtifactKind (.summary, .quiz, .mindmap, .infographic, .flashcards)
  ├─ payloadJSON: String (schema-validated, version-tagged)
  ├─ generationInstruction: String? (user's extra guidance for regeneration)
  └─ schemaVersion: Int (for future payload evolution)

SectionSummary (auto-generated topic overview)
  ├─ sectionTitle: String
  ├─ payloadJSON: String (summary text + structure)
  └─ citedChunks: [Chunk]? (sources for summary)

Note (user-saved answer, V2+)
  ├─ title: String
  ├─ content: String
  ├─ sourceConverted: Bool (has been turned into a Source)
  └─ createdAt: Date
```

---

## Ingest Pipeline: Two-Lane Embed-First

**Trigger**: User adds source (file, URL, pasted text).

**Step 1: Extraction**
- Dispatcher picks extractor by MIME type / file extension.
- Extractor outputs: `ExtractedDocument(fullText: String, metadata: [String: String]?)`
- Metadata: author, publisher, publishedDate (harvested from PDF info, og:*, dc:* tags, etc).

**Step 2: Initial Chunking (Char-Approx)**
- `TextChunker` segments fullText by heuristic (approx 500 words per chunk, 50-word overlap).
- Creates Chunk records with charStart/charEnd offsets into fullText.
- Chunks marked `ingestState=approxChunked` (token sizing not yet available).
- Source saved with `ingestState=extracted` → `approxChunked`.

**Step 3: Two-Lane Background Enrichment (EnrichmentCoordinator)**

**FAST LANE** (embed-raw, immediate, parallel):
- Raw embedding runs on embedder-only (no LLM).
- Fire immediately in separate Task — does NOT queue behind other sources.
- Source becomes searchable in seconds (~Chunk.embedding populated).
- Marked with `ingestState=embedded` (usable for retrieval immediately).
- Worker actor is reentrant; fast lane interleaves with slow lane.

**SLOW LANE** (LLM quality upgrade, serial queue, yields to chat):
- Runs AFTER raw embedding completes.
- Pauses entirely if chat is active (interactiveTurns > 0).
- **Repair pass** (if needed): Strips any <think> blocks stored in old prefixes/summaries from earlier builds.
- **Re-chunking** (if model installed): Uses real tokenizer to size chunks (~512 tokens, 50-token overlap).
  - Updates Chunk.text and offsets; state → `chunked`.
- **Contextual Prefixes** (if model installed): Adds Chunk.contextPrefix (Anthropic technique: summarizes preceding chunks to provide context for embedding/retrieval).
  - Disables reasoning in the enrichment LLM using /no_think soft switch + always strips <think> output.
  - State → `prefixed`.
- **Re-embedding** (if prefixes changed): Recomputes dense vectors with prefix-enriched text.
  - Tags with embedderID, embedderDims, embeddedWithPrefix=true.
  - State → `embedded`.
- **Indexing**: Inserts chunk into HybridMemoryIndex (BM25 + dense vectors).
  - State → `indexed` (success) or `failed` (terminal, surfaced to user).

**UI Labels**:
- `.embedded` / `.prefixed` states show as "Đã sẵn sàng · đang nâng cao chất lượng" (Ready · improving quality).

**Idempotency & Stale Prefix Recovery**:
- If embedder changes, chunks with embedderID != current embedder are marked for re-embedding.
- If prefix generator changes, chunks with contextPrefix set are re-embedded without re-prefixing (embeddedWithPrefix flag tracks this).
- Repair pass heals old data with <think> blocks stored in prefixes (strips reasoning before re-embedding).
- State machine: never downgrades (indexed → extracted is not allowed); only forward progression or failure.

---

## Retrieval Pipeline

**Trigger**: User types a question.

**Flow** (RetrievalService.retrieve):

1. **Classify Query** (LLM call)
   - Prompt: "Does this question ask for a summary/overview of what we know, or does it need specific passages?"
   - Output: JSON with `usesOverviewPath: Bool`.
   - Fallback (if LLM fails): `usesOverviewPath = false` (assume chunk retrieval).

2. **Overview Path** (if classification says yes)
   - Fetch all SectionSummary records (pre-generated overviews).
   - Return up to maxChunks (default 3) as RetrievedTarget instances.
   - Short-circuit to answer generation (no further retrieval).

3. **Rewrite + HyDE** (LLM call, if not overview path)
   - Rewrite query for better retrieval (e.g., "What is the capital of France?" → "France capital city").
   - Generate hypothetical document (HyDE): "If the answer were X, what would a relevant document say?"
   - Output: JSON with `searchQuery, hypothetical`.
   - Fallback: use original question, no hypothetical.

4. **Embed Query** (if embedder available)
   - Embed the search query + hypothetical (concatenated if available).
   - Dense vector ready for hybrid search.
   - Fallback: nil embedding (BM25-only retrieval).

5. **Hybrid Search** (HybridMemoryIndex)
   - BM25 retrieval: keyword-based ranking (TF-IDF).
   - Dense retrieval: cosine similarity to embedded query.
   - Rank fusion: Reciprocal Rank Fusion (RRF) merges two ranked lists.
   - Return top `candidatePool` (default 10) as ranked candidates.

6. **Optional Reranking** (LLM call, if enabled)
   - Prompt: "Rank these 10 passages by relevance to the question."
   - Reorder candidates by LLM score.
   - Fallback: keep original RRF order.

7. **Cap & Return**
   - Take top `maxChunks` (default 3) candidates.
   - Resolve each to RetrievedTarget (chunk text, source, citation count).
   - Return RetrievalResult { classification, targets }.

---

## Chat Turn Orchestration

**Trigger**: User submits question in ChatView.

**Flow** (ChatViewModel.run + ChatPipeline.run):

1. **UI Shows Progress**: "Đang hiểu câu hỏi…"

2. **Retrieval** (ChatPipeline.run)
   - Calls RetrievalService.retrieve(question, history).
   - Updates UI: "Đang tìm trong nguồn…" → "Đang đọc tài liệu…"
   - Receives RetrievalResult with top-3 targets (or refusal if no hits).

3. **Prompt Building** (AnswerPromptBuilder)
   - Constructs a system prompt + few-shot examples (VN-first).
   - Embeds the user question + conversation history.
   - **Nonce fence**: Per-turn UUID delimiter wraps source content to prevent injection.
   - Final prompt: system + few-shots + context (sources) + [NONCE] + sources + [/NONCE] + question.

4. **LLM Generation** (ChatPipeline.run / ChatViewModel.run)
   - MLXTextEngine.stream(prompt) → yields chunks incrementally.
   - UI: "Đang viết câu trả lời…"
   - Accumulates full answer text in memory.
   - **Live engine binding**: ChatViewModel (and ArtifactsViewModel) read the engine LIVE from EngineHost, never a snapshot, so installing/swapping a model updates chat immediately AND the old model can be freed on a swap.
   - User can tap "Stop" to cancel (CancellationToken checked per chunk).

5. **Reasoning-Model Handling** (ReasoningSplitter, Qwen3-class models)
   - Models like Qwen3 emit `<think>…</think>` reasoning blocks before the answer.
   - ReasoningSplitter extracts + hides reasoning (shown collapsed in UI, excluded from citation parsing).
   - Never stored into answer text or source citations (prevents pollution).

6. **Citation Parsing** (CitationParser)
   - Regex: finds all `[1]`, `[2]`, `[3]` markers in the answer body (after reasoning stripped).
   - Maps each marker number to a source target (chunk or section).
   - Detects invalid markers (e.g., `[4]` when only 3 sources were provided).
   - Deduplicates by marker number (summary of unique sources used).

7. **Persistence** (ChatMessage creation)
   - Create ChatMessage(role=.assistant, text=answer, citations=[...]).
   - Save to SwiftData.
   - Update ChatSession.updatedAt for recency ordering.

8. **UI Rendering** (AnswerTextRenderer)
   - Renders answer text with Markdown → HTML.
   - KaTeX-renders LaTeX math.
   - Each [N] marker becomes a tappable citation link (reveals chunk text on tap).
   - If reasoning present: shows collapsible "Lý luận" block (hidden by default).
   - SourceReaderView shows full chunk + source metadata.

---

## Model Lifecycle & RAM Budgeting

**Architecture**: EngineHost (main-actor, observable) owns the loaded engines + enforces RAM guard.

**States**:
- `.idle` — nothing loaded.
- `.loading(String)` — unpacking model to disk.
- `.downloading(String, Double)` — downloading from HuggingFace (0.0–1.0 progress).
- `.ready(modelID)` — chat engine + embedder both loaded.
- `.failed(String)` — error; user can retry.

**Loading Flow** (EngineHost.load):
1. **Lifecycle Check**: Verify Apple Silicon + RAM budget (chat model + embedder combined, default 60% of physical RAM).
2. **Disk Space Precheck**: Ensure free space >= model size × 1.2.
3. **Download**: MLXTextEngine(entry) → downloads from HuggingFace, caches in Library/Caches/huggingface/hub/, unpacks to disk.
4. **Embedder Load**: MLXEmbeddingProvider.loadDefaultVietnamese() → Vietnamese-optimized multilingual-e5-small (bge-m3) or system default.
5. **Transition to Ready**: state = .ready(modelID).
6. **Memory Drain**: before loading a new model, MLXRuntime.drainAfterRelease() polls MLX.GPU.activeMemory (clearing the cache each iteration) until the old model's live weights actually leave RAM — prevents two models co-residing → jetsam on RAM-limited iOS.

**RAM Guard**:
- Device capabilities detected once at app start: RAM (GB), isAppleSilicon (arch check).
- **RAM detection rounds to NEAREST GB**: iOS under-reports physical RAM (~7.7GB on 8GB iPad), so flooring wrongly demoted devices. Nearest-rounding restores true tier.
- EngineLifecycle.admit(chatModel, alongside: embedder) → returns Admission enum:
  - `.admit` — safe to load.
  - `.rejectNotAppleSilicon` — MLX requires Apple Silicon.
  - `.rejectInsufficientRAM(needed, budget)` — model is too large; UI shows reason.
- **+1GB tolerance** in RAM check: entry.minRAMGB <= detectedRAM + 1 (accounts for under-reporting).
- ModelManagerView greys out oversized models with explanation.

**Model Swapping** (jetsam-safe by construction — see code-standards "On-Device Model Swap"):
- Before load(), if engine != nil, beforeReload() awaits EnrichmentCoordinator.cancelAll() so no background enrichment task holds the old engine.
- Drops the old engine/embedder refs, then MLXRuntime.drainAfterRelease() waits (poll, up to 12s) for MLX.GPU.activeMemory to fall below an embedder-sized floor before loading the next model. A fixed sleep is insufficient: ARC frees the actor asynchronously.
- **No engine holder snapshots the engine.** ChatViewModel + ArtifactsViewModel read it LIVE from the host; a stored ref would pin the old model's ModelContainer across a swap.
- **MLXTextEngine.stream() captures self WEAKLY**, so an orphaned stream task (e.g. after a chat turn) cannot keep the old model resident — it finishes empty instead. This was the root cause of the after-chat swap crash on the 8GB iPad.
- ModelManagerView disables "Đổi sang" while a chat turn streams (interactiveTurns > 0) so a mid-stream swap can't co-reside models.

**Model Catalog** (curated, iPad/Mac-tested):
- Qwen3 1.7B (1.0 GB disk, min 6GB RAM, iPhone tier) — small, fast.
- Gemma 4 E2B (1.6 GB disk, min 6GB RAM, iPhone tier) — balanced.
- Qwen3 4B (2.3 GB disk, min 8GB RAM, iPad tier) — high quality; runs on 8GB iPad Pro M4 (~4.7GB peak).
- Qwen3 8B (4.5 GB disk, min 16GB RAM, Mac tier) — most capable.

**Device Tier Defaults**:
- 6 GB RAM → Qwen3 1.7B (leaves ~3.6GB for embedder + headroom).
- 8 GB RAM → Qwen3 4B (leaves ~4.8GB).
- 16 GB RAM → Qwen3 8B (leaves ~9.6GB).

---

## Artifact Generation

**Trigger**: User clicks "Generate" → selects kind (summary, quiz, mindmap, etc) → clicks Generate.

**Flow** (ArtifactsViewModel.generate):

1. **Source Selection**: User picks which sources to include (or "all").
2. **Kind Selection**: Picks artifact kind + optional extra instruction.
3. **Build Prompt**:
   - Fetch top-N chunks from selected sources.
   - Build LLM prompt with template (kind-specific).
   - Include user instruction if provided.
4. **Generate**:
   - MLXTextEngine.stream(prompt, outputSchema: @Generable(ArtifactPayload)) → streams structured JSON.
   - ArtifactKit.validate() checks JSON against schema.
   - Parse to Swift model (QuizPayload, MindmapNode, etc).
5. **Persist**:
   - Create Artifact(kind, title, payloadJSON, schemaVersion).
   - Save to SwiftData.
   - ArtifactKit.ArtifactRenderers pick UI based on kind.
6. **Render**:
   - summary → Text view.
   - quiz → Interactive card flipper (tap question to reveal answer).
   - mindmap → SVG-like node graph (custom layout).
   - infographic → Visual sections with typography.
   - flashcards → Card stack (swipe to next).

**Regeneration**:
- User can re-run artifact generation with same/different sources + new instruction.
- generationInstruction persisted so user can "replay" the artifact.

---

## Security & Data Protection

**At-Rest Encryption**:
- SwiftData with file protection keys (iOS) / FileVault (macOS recommended).
- No explicit encryption in code; OS-level protection.
- CloudKit explicitly OFF (no syncing to Apple servers).

**Network Security**:
- WebURLGuard: User must confirm before fetching a URL.
- HTTPS enforced for web fetches (no HTTP fallback).
- Certificate pinning: NOT YET IMPLEMENTED (future: add for high-trust environments).

**Prompt Injection Defense**:
- **Nonce Fence**: Per-turn UUID delimiter wraps source content.
- If source contains [NONCE123] or [/NONCE123], the parser ignores it (exact UUID is unguessable).
- Prevents adversarial source text from breaking the citation parser.

**Model Security**:
- Models downloaded once, cached locally.
- No auto-update; user controls via Model Manager.
- Quantized models are smaller + less modifiable than float32 weights.

**Backup & Restore**:
- Manual export (user swipes to backup in home screen).
- Deterministic IDs (UUID fields) enable safe merge after restore (no silent data loss).
- Staged restore: user selects which notebooks to import + can preview before commit.

---

## Known Limitations & Architectural Tradeoffs

| Decision | Trade-off | Rationale |
|---|---|---|
| **In-memory HybridMemoryIndex** | RAM usage scales with corpus size | Avoids external DB dependency; acceptable for 1000–5000 chunks |
| **BM25 + Dense hybrid (not pure dense)** | More complex than pure embedding search | BM25 handles rare terms; dense search is slow for small MLX context |
| **Per-turn nonce fence** | Slight prompt overhead (~32 chars) | Prevents injection; UUID prefix is unguessable |
| **Lightweight schema (V1→V2 inferred)** | No explicit migration stages | SwiftData infers additive changes automatically; avoids "model references" crashes |
| **No KV caching** | Regenerates full cache per turn | MLX-Swift-LM doesn't expose KV cache yet; future upgrade may enable |
| **Contextual Retrieval prefix** | Extra embedding pass per source | Reduces false negatives for small chunks; cost paid once at ingest |
| **CharStart/CharEnd offsets** | Brittle if source text changes | Enables precise click-to-passage citations; acceptable since fullText is immutable |
| **Reasoning-model <think> collapsible** | Extra UI state + storage overhead | Qwen3 models reason extensively (200-500 tokens per prefix); hidden but browsable (user may click to inspect) |
| **Two-lane embed-first** | Slightly more complex scheduler | Raw embeddings available seconds after add, while LLM upgrade runs async (better user perception; sources searchable immediately) |
| **Model auto-load on launch** | Only loads if weights cached | No silent re-downloads; prevents network surprises, but requires prior installation |

---

## Integration Points

**External Packages**:
- `mlx-swift-lm` — Inference via Metal GPU.
- `swift-transformers` — Tokenizers for real chunk sizing.
- `swift-huggingface` — Model discovery + download.
- `AppleVision` — OCR for scanned PDFs.

**Internal Packages** (SPM):
- NotebookCore ← IngestKit, RetrievalKit, LLMKit, ArtifactKit.
- IngestKit ← NotebookCore.
- RetrievalKit ← NotebookCore.
- LLMKit ← NotebookCore.
- ArtifactKit ← NotebookCore.

**Dependency DAG**:
```
NotebookCore (core models, no dependencies)
  ↑
  ├─ IngestKit (extraction)
  ├─ RetrievalKit (search)
  ├─ LLMKit (inference)
  └─ ArtifactKit (generation)
  ↑
  └─ MyNotebook App (UI + coordination)
```

---

## Future Extensions

- **Section Summaries** (auto-generated overviews): Partially implemented; RAPTOR summarization TBD.
- **Offline Model Delivery**: Bundled models for air-gapped environments.
- **USB Local Model Import**: User-supplied model files.
- **KV Caching**: MLX-Swift-LM upgrade to expose cache between turns.
- **Agentic RAG**: Multi-turn retrieval (ask clarifying questions, refine search).
- **Apple Intelligence Fallback**: AppleFMTextEngine exposed in UI (currently test-only).

---

End of system architecture. For codebase details (packages, models, test coverage), see codebase-summary.md.
