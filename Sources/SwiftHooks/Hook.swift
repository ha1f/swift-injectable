import SwiftUI

// MARK: - マクロ宣言

/// struct を DynamicProperty 準拠の hook に変換する。
/// `@HookState` が付いた stored var を `@Observable` な Storage クラスに移動し、
/// `@SwiftUI.State` で保持することでテストでも動作可能にする。
///
/// `@HookState` を付けた var には型注釈が必須:
/// ```swift
/// @Hook
/// struct UseCounter {
///     @HookState var count: Int = 0
///     func increment() { count += 1 }
/// }
/// ```
/// 値のない `let` と `var` は、React の hook の引数のように、生成される init で受け取る:
/// ```swift
/// @Hook
/// struct UseArticle {
///     let id: Int
///     @HookState var isExpanded: Bool = false
/// }
/// let article = UseArticle(id: 1)
/// ```
///
/// 子の View と状態を分け合うときは、hook ではなく `storage` を渡す。
/// hook は中に `@State` を持つので、そのまま渡すと子で別の状態になる:
/// ```swift
/// struct CounterLabel: View {
///     let counter: UseCounter.Storage
///     var body: some View { Text("\(counter.count)") }
/// }
///
/// CounterLabel(counter: hook.storage)
/// ```
@attached(member, names: named(Storage), named(hookStorage), named(storage), named(binding), named(init), arbitrary)
@attached(memberAttribute)
@attached(extension, conformances: DynamicProperty)
public macro Hook() = #externalMacro(
    module: "SwiftHooksMacrosPlugin",
    type: "HookMacro"
)

/// `@Hook` 内で Storage に移動する stored var を明示するマーカー。
/// `@HookState` が付いた var のみが `@Observable` な Storage クラスに移動され、
/// `@State` で保持される。
///
/// ```swift
/// @Hook
/// struct UseGreeting {
///     @Injected var provider: any GreetingProviderProtocol  // そのまま
///     @HookState var name: String = ""                      // Storage に移動
/// }
/// ```
@attached(peer)
public macro HookState() = #externalMacro(
    module: "SwiftHooksMacrosPlugin",
    type: "HookStateMacro"
)

/// `@Hook` が内部で使用する accessor マクロ。直接使用しない。
@attached(accessor, names: named(init), named(get), named(set))
@attached(peer, names: arbitrary)
public macro _HookAccessor() = #externalMacro(
    module: "SwiftHooksMacrosPlugin",
    type: "HookAccessorMacro"
)
