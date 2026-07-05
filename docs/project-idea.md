# my-notebook — Project Idea

## Vision

**A local-LLM NotebookLM clone, MLX-first** — a private, on-device study/knowledge
assistant for the Apple ecosystem, built for Vietnamese users.

## Core Requirements

- **Local LLM, no cloud.** All inference and data stay on-device. Target users:
  **cơ quan hành chính / văn phòng cần bảo mật cao** (administrative & office units with
  high confidentiality needs) that **cannot send information to the cloud**.
- **MLX-first.** Prioritize Apple's MLX for on-device inference on Apple Silicon.
- **Fit the small-context reality of local MLX (4k–128k tokens).** We do NOT have Gemini-scale
  long context, so the retrieval/answer design MUST work within a small window: retrieval-first
  (chunk + embed + rerank, cap 2–3 chunks), token-budget-aware, no "load whole corpus into
  context" shortcut. Optimal method still TBD — see
  [retrieval-beyond-rag-for-small-context-mlx.md](./references/retrieval-beyond-rag-for-small-context-mlx.md).
- **Preferred models:** latest **Gemma 4** and **Qwen** families (quantized MLX builds).
- **For Vietnamese users.** Vietnamese-first UI and content handling.
- **Easy for low-tech / non-tech users.** UI/UX must be simple and approachable; easy to
  install and set up.
- **Apple ecosystem first:** Mac, MacBook, iPad, iPhone (one SwiftUI codebase).

## Target Users

Common thread: **xử lý dữ liệu/thông tin nhạy cảm → KHÔNG được dùng cloud**; low-tech / non-tech;
muốn dùng AI để tăng hiệu suất & chất lượng công việc.

1. **Nhân viên văn phòng cơ quan nhà nước Việt Nam** — low-tech / non-tech. Muốn dùng AI để
   tăng hiệu suất và chất lượng công việc, nhưng **không được dùng cloud** vì phải xử lý dữ
   liệu, thông tin nhạy cảm.
2. **Giảng viên & học viên trường đào tạo sĩ quan; nhân viên văn phòng & quản lý thuộc biên
   chế nhà nước** — cũng **không được dùng cloud** vì phải xử lý dữ liệu, thông tin nhạy cảm.

→ Kéo theo yêu cầu: **hoàn toàn on-device / offline-capable**, dễ cài đặt, UI/UX đơn giản cho
người không rành công nghệ, tiếng Việt trước.

## What it does (NotebookLM-style)

Create notebooks → add sources (files, web links, pasted text) → chat with your sources,
grounded with citations → generate study artifacts (summary, mindmap, quiz, infographic,
flashcards). Everything runs locally.

## Tech Stack (planned)

Baseline = StudentUtils' stack, with **2026 Apple refinements** (research:
[apple-native-tech-stack-optimization-2026.md](./references/apple-native-tech-stack-optimization-2026.md)):

- **UI:** SwiftUI, one codebase (Mac/iPad/iPhone).
- **LLM:** MLX (Gemma 4 / Qwen) run **through the Foundation Models `LanguageModel` protocol**
  (`MLXLanguageModel`) — not raw MLX-Swift — for free streaming, tool calling, multi-turn; can
  also fall back to Apple's on-device system model (zero download) on eligible hardware.
- **Structured artifacts:** `@Generable` guided generation (type-safe JSON) instead of raw
  JSON prompting.
- **Storage:** SwiftData local. **CloudKit OFF / opt-in only** (sensitive-data gov users).
- **Vector search:** dedicated on-device vector DB (e.g. VecturaKit — hybrid dense+BM25);
  SwiftData has no native vector search.
- **Embeddings:** benchmark VN-strong options (bge-m3 / Qwen3-Embedding via MLX) vs Apple
  `NLContextualEmbedding` — open question.
- **Ingestion:** PDFKit + Vision OCR. **Rendering:** WKWebView + KaTeX + marked.js (pooled).
- **Tokenizers/model download:** swift-transformers Hub.

## Reference: StudentUtils / "LearningUtils"

A shipped Mac App Store app (`tech.lighton.StudentUtils`) that is already a working,
polished **local-LLM NotebookLM clone on the exact stack we want** (MLX-Swift +
swift-transformers + SwiftData + WebKit/KaTeX). Reverse-engineered as a design reference —
not to copy, but to learn proven patterns (RAG pipeline, data model, model management, UX):

- [studentutils-reverse-engineering.md](./references/studentutils-reverse-engineering.md) —
  architecture: tech stack, dual AI backend (Apple Intelligence + local MLX), data model,
  source ingestion, multi-stage RAG pipeline, artifact generators, recommendations.
- [studentutils-extracted-prompts.md](./references/studentutils-extracted-prompts.md) —
  reconstructed LLM prompts (grounded RAG answer, query classify/rewrite, HyDE, reranker,
  summarizer, quiz/infographic/mindmap/summary generators, citation generator).

> Method: static analysis only (no source). See each report's method note and open questions.

### NotebookLM (the thing we're cloning)

- [notebooklm-rag-ingest-extract-mechanism.md](./references/notebooklm-rag-ingest-extract-mechanism.md) —
  why NotebookLM's ingest/extract is so good (long-context source grounding + citation UX +
  strong OCR/parsing), and what we can/can't copy locally. Key takeaway: MLX's small context
  means we **must** build a real RAG pipeline (StudentUtils-style), and copy NotebookLM's
  citation UX + grounding discipline rather than its "load everything into context" shortcut.
- [retrieval-beyond-rag-for-small-context-mlx.md](./references/retrieval-beyond-rag-for-small-context-mlx.md) —
  2026 techniques beyond traditional RAG that fit a 4k–128k local window: Adaptive routing,
  **Contextual Retrieval** (top ROI), RAPTOR summary trees, agentic RAG, GraphRAG. Build
  order: hybrid+rerank (cap 2–3 chunks) → Contextual Retrieval → RAPTOR → gated agentic.

## Open Questions

1. Model strategy — ship a curated Gemma 4 / Qwen catalog vs. let users paste any MLX repo?
   Default model per device tier (iPhone vs Mac RAM)?
2. Embedding backend — Apple `NLContextualEmbedding` (device-gated) vs. an MLX embedder for
   better Vietnamese coverage?
3. Distribution — Mac App Store (sandboxed) vs. direct/notarized for admin-unit deployment?
4. Offline model delivery — bundled models vs. first-run download for air-gapped environments?
