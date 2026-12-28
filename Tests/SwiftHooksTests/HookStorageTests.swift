import SwiftHooks
import SwiftUI
import Testing

@Hook
@MainActor
private struct UseStage {
    @HookState var isOpen: Bool = false
}

@MainActor
@Suite("子に渡す storage のテスト")
struct HookStorageTests {
    @Test("渡した先で書き換えると、もとの hook にも映る")
    func sharesState() {
        let hook = UseStage()
        let passed = hook.storage
        passed.isOpen = true
        #expect(hook.isOpen)
    }
}
