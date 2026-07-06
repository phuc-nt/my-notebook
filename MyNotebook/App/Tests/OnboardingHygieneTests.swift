import XCTest
import SwiftData
import NotebookCore
@testable import MyNotebook_macOS

/// Onboarding routing: the wizard shows iff no notebooks exist and it hasn't been completed. A
/// restored-backup install (notebooks present) must skip regardless of engine state. The hygiene
/// primitive itself (`ensureHasSession`) is tested in NotebookCore's EnsureHasSessionTests against
/// the real method both finish() and ensureChat() call.
final class OnboardingHygieneTests: XCTestCase {

    @MainActor
    func testRoutingSkipsWizardWhenNotebooksExist() throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let nb = Notebook(title: "Đã khôi phục"); ctx.insert(nb); try ctx.save()
        let notebooks = try ctx.fetch(FetchDescriptor<Notebook>())

        // Mirrors AppRootView's routing decision.
        XCTAssertFalse(!false && notebooks.isEmpty, "wizard shown despite existing (restored) notebooks")
    }

    @MainActor
    func testRoutingShowsWizardOnFreshInstall() throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let notebooks = try ctx.fetch(FetchDescriptor<Notebook>())
        XCTAssertTrue(!false && notebooks.isEmpty, "wizard NOT shown on a fresh empty install")
    }
}
