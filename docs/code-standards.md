# MyNotebook Code Standards & Patterns

> Last updated: 2026-07-08  
> Audience: Developers, contributors  
> Scope: Style, architecture patterns, testing conventions

## File Organization

### Package Structure
```
Packages/PackageName/
  ├─ Sources/PackageName/
  │  ├─ Models/
  │  │  └─ Foo.swift (single model per file if >30 lines)
  │  ├─ Services/
  │  │  └─ bar-service.swift (kebab-case for clarity)
  │  └─ Utilities/
  │     └─ helper-function.swift
  ├─ Tests/PackageNameTests/
  │  └─ foo-service-tests.swift (mirror source structure)
  └─ Package.swift
```

### File Naming
- **Kebab-case**: `chat-pipeline.swift`, `engine-host.swift`, `artifact-generators.swift`.
- **Rationale**: Clarity for LLM tools (grep, search) + self-documenting.
- **Single responsibility**: One main type per file (unless tightly coupled).
- **Length**: Long names are fine if descriptive (e.g., `contextual-retrieval-prefix-generator.swift`).

### App Structure
```
MyNotebook/App/
  ├─ Sources/
  │  ├─ AppRootView.swift (entry point)
  │  ├─ NotebookWorkspaceView.swift (3-zone workspace container)
  │  ├─ Chat/
  │  │  ├─ ChatView.swift
  │  │  ├─ ChatViewModel.swift
  │  │  ├─ ChatPipeline.swift (coordinated with ChatPipeline pkg)
  │  │  └─ ...
  │  ├─ Model/
  │  │  ├─ EngineHost.swift
  │  │  ├─ EnrichmentCoordinator.swift
  │  │  └─ ...
  │  ├─ Artifacts/, Studio/, Settings/, Onboarding/, Sources/
  │  └─ Resources/
  │     ├─ Localizable.xcstrings (VN-first)
  │     └─ ...
  └─ Tests/
```

---

## Naming Conventions

### Swift Types
- **Classes/Structs**: PascalCase (`ChatViewModel`, `SourceIngestor`, `HybridMemoryIndex`).
- **Enums**: PascalCase (`ChatRole`, `IngestState`, `ArtifactKind`).
- **Properties**: camelCase (`selectedSession`, `interactiveTurns`, `embedderID`).
- **Functions**: camelCase (`run(question:)`, `retrieve(question:history:)`, `admit(_:alongside:)`).
- **Private/Internal**: Prefix with _ if only used in tests or truly internal (`_hiddenState`). Otherwise use `private` keyword.

### SwiftUI Views
- **Suffix with `View`**: `ChatView`, `SourceListView`, `ModelStatusChip`.
- **State vars**: `@State private var`, `@Binding var`, `@Environment(\.modelContext)`.
- **View composition**: Break into sub-views if body > 50 lines.

### Test Names
- **Class**: `FooTests` (e.g., `ChatPipelineTests`).
- **Method**: `test<Scenario>` or `test_<unit>_<condition>_<expected>`.
  - Good: `testEmptyNotebookShortCircuits()`, `test_retrieve_withoutEmbedder_fallbacksToBM25()`.
  - Avoid: `test1()`, `testRetrieve()` (too vague).

---

## Code Style

### Concurrency
- **Swift 6.2 strict**: All shared state must be `@MainActor`, `Sendable`, or protected by locks.
- **Avoid `DispatchQueue`**: Use `@MainActor`, `Task`, `async/await`.
- **Example**:
  ```swift
  @MainActor
  public final class EngineHost {
      public private(set) var state: State = .idle
      
      public func load(_ entry: ModelEntry) async {
          // MainActor context implicit
      }
  }
  ```

### Optional Handling
- **Prefer explicit unwrap** when you're certain: `let x = y!` (with comment explaining why).
- **Use guard let** for early exit: `guard let result = await fetch() else { return nil }`.
- **Use if let** for conditional blocks: `if let embedder = embedder { ... }`.
- **Never default to empty** unless semantically correct.

### Error Handling
- **Typed errors**: Define error enums per domain.
  ```swift
  enum IngestionError: LocalizedError {
      case unsupportedFormat(String)
      case extractionFailed(String)
      
      var errorDescription: String? {
          // VN-first messages for user-facing errors
      }
  }
  ```
- **Propagate, don't silence**: Let errors bubble to the caller (or `@MainActor` UI, which handles them).
- **Fallback gracefully**: Retrieval pipeline failures degrade deterministically (BM25-only, raw query, etc); never crash.

### Comments
- **High-level purpose at top of class/function**:
  ```swift
  /// Orchestrates one grounded chat turn: retrieve → prompt → stream → parse citations.
  /// Emits progress via the onProgress callback. Empty-notebook and no-hit cases short-circuit to the localized empty/refusal replies.
  public struct ChatPipeline: Sendable {
  ```
- **Explain *why*, not *what***:
  ```swift
  // Good: explain trade-off or non-obvious logic.
  // We use BM25 + dense RRF instead of pure embedding search because BM25 handles rare terms and is faster for small MLX contexts.
  
  // Avoid: just restate the code.
  // let result = retrieve() // retrieve the result
  ```
- **Mark red-team fixes**:
  ```swift
  // Red-team fix: crash recovery. On notebook open, any source not in a terminal state
  // (indexed / failed) is resumed or repaired by the ingestor.
  ```

### SwiftUI Views
- **Avoid deep nesting**: Use `@ViewBuilder` or extract sub-views.
- **State hoisting**: Keep state as high as possible (e.g., ChatViewModel in NotebookWorkspaceView, not repeated per subview).
- **Preview support**:
  ```swift
  #Preview {
      ChatView(session: ChatSession(title: "Test"))
  }
  ```

### Data Models (SwiftData)
- **UUID as primary key**: Use `@Attribute(.unique)` for app-owned identity (survives export/restore).
  ```swift
  @Model
  public final class Chunk {
      @Attribute(.unique) public var id: UUID
  }
  ```
- **Cascade delete**: `@Relationship(deleteRule: .cascade, inverse: \Chunk.source)`.
- **Versioned schema**: Add to `NotebookSchema.swift`; use lightweight migration for additive changes.

---

## Testing Conventions

### Test Organization
- **Unit tests**: Single component in isolation (mocked dependencies).
- **Integration tests**: Multi-component (e.g., ChatPipeline + RetrievalService + fake LLM).
- **E2E tests**: Full turn (retrieval → LLM → citations), often slower, run less frequently.

### Test Fixtures
- **Store in `Tests/Fixtures/`**: Example PDFs, docx files, etc.
- **Small & deterministic**: Use `.copy("Fixtures")` in Package.swift.
  ```swift
  .testTarget(
      name: "IngestKitTests",
      dependencies: ["IngestKit", "NotebookCore"],
      resources: [.copy("Fixtures")]
  )
  ```

### Mocking
- **Protocol-based**: Define `RetrievalLLM`, `QueryEmbedder`, `TargetResolver` for injection.
  ```swift
  struct FakeRetrievalLLM: RetrievalLLM {
      func classify(question: String) async throws -> String {
          return #"{"usesOverviewPath": false}"#
      }
  }
  ```
- **No external mocking libraries**: Use simple Swift mocks (lighter, testable under `swift test`).

### Assertions
- **XCTest**: `XCTAssertEqual`, `XCTAssertTrue`, `XCTAssertNil`.
- **Custom assertions**: Define in `Tests/` if repeated.
  ```swift
  func XCTAssertChunksInOrder(_ chunks: [Chunk], expectedCount: Int) {
      XCTAssertEqual(chunks.count, expectedCount)
      let offsets = chunks.map(\.charStart)
      XCTAssertEqual(offsets, offsets.sorted())
  }
  ```

### Test Naming (Examples)
- `testMLXTextEngine_loadsModel_successfullyInitializes()`
- `testRetrievalService_classifyFails_degradesToBM25()`
- `testCitationParser_duplicateMarkers_deduplicates()`
- `testChatViewModel_userCancelsMiddleTurn_stopsGeneration()`

---

## Architecture Patterns

### Dependency Injection
- **Constructor injection**: Pass dependencies explicitly (no service locator).
  ```swift
  public init(retrieval: RetrievalService, engine: any TextEngine, ...) {
      self.retrieval = retrieval
      self.engine = engine
  }
  ```
- **Main app**: Use `EngineHost` as the single source of engine/embedder truth; pass it down the view hierarchy.

### Observable View Models (@Observable)
- **Decoupled from Views**: ViewModels contain logic; Views just render.
- **Main-actor**: UI state updates happen on the main thread.
  ```swift
  @MainActor
  @Observable
  public final class ChatViewModel {
      var state: State = .idle
      var messages: [ChatMessage] = []
      
      func run(question: String) async {
          state = .loading
          // ... logic
          state = .ready
      }
  }
  ```

### Error Degradation (Retrieval Pipeline)
- **Never crash**: Always have a fallback.
  ```swift
  let classification: QueryClassification
  if let raw = try? await llm.classify(question: question) {
      classification = QueryClassificationParser.parse(raw)
  } else {
      classification = .fallback  // assume chunk retrieval
  }
  ```

### Sendable for Concurrency
- **Mark all services as Sendable** (or wrap thread-safe inner state).
  ```swift
  public struct ChatPipeline: Sendable {
      private let retrieval: RetrievalService
      private let engine: any TextEngine
  }
  ```

---

## Security Practices

### Prompt Injection Defense
- **Nonce fencing**: Wrap source content with unguessable delimiter.
  ```swift
  let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
  let fence = "[FENCE_\(nonce)]...[/FENCE_\(nonce)]"
  ```

### Data Protection
- **No hardcoded secrets**: Use `@Environment(\.modelContext)` for SwiftData access.
- **File protection**: SwiftData uses OS-level keys; no need to encrypt in code.

### Network Requests
- **User confirmation**: WebURLGuard.shouldFetch(url) → user must confirm before fetching.
- **HTTPS only**: No HTTP fallback for web content.
- **Timeouts**: Set on URLSessionConfiguration (default 30s).

---

## Performance Guidelines

### Memory
- **Profile with Xcode Instruments**: Memory graph debugger for leaks.
- **Lazy load images**: Use `@StateObject` for heavy computations.
- **Chunk size**: Default 512 tokens; monitor memory with MemoryFootprintLogger (DEBUG builds).

### On-Device Model Swap (MLX, RAM-tight iOS) — HARD-WON

Swapping a multi-GB MLX model on an 8GB iPad jetsams the app if the OLD model is still
resident when the NEW one loads (two 4B models exceed the per-app limit). The failure is
**always jetsam** — no Swift crash log — so instrument, don't guess. Rules:

- **Never snapshot the engine into a view model.** A stored `let engine: any TextEngine`
  pins the engine actor (and its `ModelContainer`) for the owner's lifetime, so the swap
  cannot free the old model. Read the engine LIVE from the host each time:
  ```swift
  private var engine: (any TextEngine)? { host?.engine ?? snapshotEngine }  // snapshot = test seam only
  init(..., host: EngineHost? = nil) { self.snapshotEngine = host == nil ? engine : nil }
  ```
  Applies to EVERY holder: ChatViewModel, ArtifactsViewModel, any future consumer.
- **Capture `self` weakly in the engine's stream Task.** A strong capture lets any orphaned
  stream (early exit, lingering continuation handler, un-awaited sub-call) keep the actor
  alive across a swap. Weak self makes an orphaned stream finish empty instead of pinning
  the model:
  ```swift
  let task = Task { [weak self] in
      guard let self else { continuation.finish(); return }
      ...
  }
  ```
- **Drain, don't sleep.** Before loading the new model, poll `MLX.GPU.activeMemory` until it
  actually drops below an embedder-sized floor (`MLXRuntime.drainAfterRelease`). A fixed
  `Task.sleep` is a guess; ARC frees the actor asynchronously and an in-flight stream can
  delay it. `MLX.GPU.clearCache()` alone frees only the reclaimable CACHE pool, NOT live
  weights in `activeMemory`.
- **Cancel + await background work first.** `EngineHost.beforeReload` awaits
  `EnrichmentCoordinator.cancelAll()` so no enrichment task holds the old engine at swap time.
- **Gate the UI.** Disable "Đổi sang" while a chat turn streams (`interactiveTurns > 0`) — a
  mid-stream swap co-resides models by construction.
- **Diagnose across the crash.** Since jetsam kills the app, persist diagnostics to
  `UserDefaults` (footprint-before-death, drain before→after, engine `deinit`-fired flag) and
  surface them in `MemoryOverlay` after restart. `dealloc:N` = a holder still pins the actor
  → hunt the holder. `dealloc:Y` but high residual = MLX not returning memory → change strategy.

### Concurrency
- **Avoid blocking**: Never call `.wait()` or spin loops.
- **Cancellation**: All async operations must check `Task.checkCancellation()` per chunk/turn.
  ```swift
  for try await chunk in engine.stream(prompt) {
      try Task.checkCancellation()
      answer += chunk
  }
  ```

### Caching
- **HybridMemoryIndex**: All chunks + embeddings in RAM; no LRU eviction (notebook scoped).
- **Model cache**: Cached on disk by MLX-Swift-LM (~/Library/Application Support/...).

---

## Build & Test

### Xcode Project Settings
- **Swift Language Version**: 6.2.
- **Swift Compiler - Swift Language Mode**: Strict concurrency enabled.
- **Dead Code Stripping**: Enabled (catches unused code).

### CLI Build
```bash
cd MyNotebook
swift build                    # type-check (MLX Metal shaders fail at CLI)
xcodebuild build               # full build with Metal shaders
xcodebuild test                # run all tests
swift test -p NotebookCore     # run single package tests
```

### CI/CD Notes
- Metal shaders only compile under `xcodebuild` (not `swift build`).
- TestFlight builds require notarization (see Distribution/).
- CloudKit capability is OFF (hardcoded in Xcode project).

---

## Localization (Vietnamese-First)

### Strings
- **String Catalog** (`Localizable.xcstrings`): Single source of truth.
- **VN first**: Add Vietnamese strings in the catalog, then English.
- **Plural handling**: Define plural rules for VN grammar.
- **Example**:
  ```swift
  Text("Đang tải \(count) nguồn…", comment: "Loading sources")
  ```

### Date & Number Formatting
- Use `Locale.current` (respects system locale, but VN-specific logic in Locale extensions if needed).

### Error Messages
- **User-facing**: VN + simple language (avoid jargon).
  ```swift
  state = .failed("Máy không đủ bộ nhớ cho mô hình này. Hãy chọn bản nhỏ hơn.")
  ```
- **Developer-facing**: English, technical.

---

## Documentation

### Markdown Files
- **Save in `docs/`**: Keep technical docs modular.
- **Link across docs**: Use relative links (`[link](./foo.md)`).
- **TODOs in code**: Mark with `// TODO:` if actively planned; use `// FIXME:` for known issues.

### README
- Per-package: brief description of purpose, public API, example usage.
- **Root README**: User-facing; skip technical details.

---

## CI/CD & Release

### Git Conventions
- **Conventional commits**: `feat:`, `fix:`, `docs:`, `test:`, `refactor:`, `style:`.
- **Example**: `feat: add contextual retrieval prefix generation`.
- **No `chore:` or `docs:` in `.claude/` files** (per project rules).

### Pull Request Checks
- All tests pass (`xcodebuild test`).
- No dead code warnings.
- Swift 6.2 concurrency strict mode compliance.
- No hardcoded secrets or credentials.

### Release (Version Bump)
- Update version in Xcode project settings + Package.swift files.
- Tag commit: `git tag v1.2.3`.
- Notarize .dmg for macOS; upload to App Store or direct distribution.

---

End of code standards. For architectural decisions and system design, see system-architecture.md.
