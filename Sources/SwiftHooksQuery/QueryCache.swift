import Observation
import SwiftInjectable

// MARK: - QueryEntry

/// クエリ結果を保持する @Observable エントリ
/// data / isLoading / error の三状態を管理し、SwiftUI のビュー更新を駆動する
@Observable
@MainActor
public final class QueryEntry<Value: Sendable> {
    /// 取得済みデータ
    public var data: Value?
    /// 読み込み中かどうか
    public var isLoading: Bool { loadingCount > 0 }
    /// 最後に発生したエラー
    public var error: (any Error)?

    private var loadingCount = 0
    /// 最後に始めた fetch の順番
    @ObservationIgnored private var lastStarted = 0
    /// いまの data になった fetch の順番。これより前に始めた fetch の結果は古い
    @ObservationIgnored private var lastSettled = 0

    init() {}

    /// 取得して書き込む。先に始めた取得があとから終わっても、新しい結果を古い結果で戻さない
    func load(_ fetcher: @MainActor () async throws -> Value) async {
        lastStarted += 1
        let order = lastStarted
        loadingCount += 1
        defer { loadingCount -= 1 }
        do {
            let value = try await fetcher()
            guard order > lastSettled else { return }
            lastSettled = order
            data = value
            error = nil
        } catch {
            // 画面が閉じて Task が取り消されただけなら、エラーとして見せない
            if Task.isCancelled || error is CancellationError { return }
            guard order > lastSettled else { return }
            self.error = error
        }
    }

    /// 取得せずに書き換える。始まっている fetch の結果は、これより古いものとして捨てる
    func replace(with value: Value?) {
        lastSettled = lastStarted
        data = value
        error = nil
    }
}

// MARK: - QueryCache

/// クエリ結果のキャッシュストア
/// キーごとに `QueryEntry` を1つ保持し、複数の `UseQuery` 間でデータを共有する
@MainActor
public final class QueryCache {
    /// キーの型と、同じ型の中で見分ける値の組
    private struct EntryID: Hashable {
        let key: AnyHashable
        let id: AnyHashable?
    }

    /// 型の代わりに、書いてある場所で見分けるキー
    private struct NamedKey: Hashable {
        let value: ObjectIdentifier
        let name: String
        let file: String
    }

    private var entries: [EntryID: Any] = [:]

    /// `QueryCache` を注入していないときに使う、アプリに1つのキャッシュ
    public nonisolated static let shared = QueryCache()

    public nonisolated init() {}

    /// 呼び出し元の名前をキーにして、QueryEntry を取得する（なければ作成）
    ///
    /// `QueryKey` の型を作らずに、property か subscript を1つ書くだけで済む。
    /// 同じ形のデータを分けるときは `id` を渡す
    ///
    /// ```swift
    /// extension QueryCache {
    ///     var todos: QueryEntry<[Todo]> { entry() }
    ///     subscript(article id: Int) -> QueryEntry<Article> { entry(id: id) }
    /// }
    /// ```
    public func entry<Value: Sendable>(
        id: AnyHashable? = nil,
        name: String = #function,
        file: String = #fileID
    ) -> QueryEntry<Value> {
        let key = NamedKey(value: ObjectIdentifier(Value.self), name: name, file: file)
        return entry(entryID: EntryID(key: key, id: id))
    }

    /// キーに対応する QueryEntry を取得する（なければ作成）
    public func entry<K: QueryKey>(for key: K.Type) -> QueryEntry<K.Value> {
        entry(entryID: EntryID(key: ObjectIdentifier(key), id: nil))
    }

    /// 同じキーの中で、`id` ごとに別の QueryEntry を取得する（なければ作成）
    ///
    /// 記事ごと、ユーザーごとのように、同じ形のデータがいくつもあるときに使う。
    /// subscript を生やすと、`UseQuery(\.[article: 1])` のように KeyPath で指定できる
    ///
    /// ```swift
    /// extension QueryCache {
    ///     subscript(article id: Int) -> QueryEntry<Article> {
    ///         entry(for: ArticleQueryKey.self, id: id)
    ///     }
    /// }
    /// ```
    public func entry<K: QueryKey>(for key: K.Type, id: some Hashable) -> QueryEntry<K.Value> {
        entry(entryID: EntryID(key: ObjectIdentifier(key), id: AnyHashable(id)))
    }

    private func entry<Value: Sendable>(entryID id: EntryID) -> QueryEntry<Value> {
        if let existing = entries[id] as? QueryEntry<Value> {
            return existing
        }
        let newEntry = QueryEntry<Value>()
        entries[id] = newEntry
        return newEntry
    }
}

// MARK: - InjectionStore 統合

extension InjectionStore {
    /// クエリキャッシュ
    /// `withTestInjection` 内でキャッシュをセットアップするために使用する
    ///
    /// ```swift
    /// await withTestInjection(configure: { store in
    ///     store.queryCache.todos.data = [Todo(title: "test")]
    /// }) {
    ///     let hook = UseTodosQuery()
    ///     #expect(hook.query.data == [...])
    /// }
    /// ```
    public var queryCache: QueryCache {
        mutating get {
            if let existing = resolve(QueryCache.self) {
                return existing
            }
            let new = QueryCache()
            register(new, for: QueryCache.self)
            return new
        }
        set {
            register(newValue, for: QueryCache.self)
        }
    }
}
