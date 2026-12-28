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
    public private(set) var isLoading: Bool = false
    /// 最後に発生したエラー
    public var error: (any Error)?

    init() {}

    func startLoading() {
        isLoading = true
    }

    func succeed(_ value: Value) {
        data = value
        error = nil
        isLoading = false
    }

    /// 取得をやめたとき。失敗ではないので、data と error は変えない
    func stopLoading() {
        isLoading = false
    }

    func fail(_ error: any Error) {
        self.error = error
        isLoading = false
    }
}

// MARK: - QueryCache

/// クエリ結果のキャッシュストア
/// キーごとに `QueryEntry` を1つ保持し、複数の `UseQuery` 間でデータを共有する
@MainActor
public final class QueryCache {
    /// キーの型と、同じ型の中で見分ける値の組
    private struct EntryID: Hashable {
        let key: ObjectIdentifier
        let id: AnyHashable?
    }

    private var entries: [EntryID: Any] = [:]

    public nonisolated init() {}

    /// キーに対応する QueryEntry を取得する（なければ作成）
    public func entry<K: QueryKey>(for key: K.Type) -> QueryEntry<K.Value> {
        entry(for: key, entryID: EntryID(key: ObjectIdentifier(key), id: nil))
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
        entry(for: key, entryID: EntryID(key: ObjectIdentifier(key), id: AnyHashable(id)))
    }

    private func entry<K: QueryKey>(for key: K.Type, entryID id: EntryID) -> QueryEntry<K.Value> {
        if let existing = entries[id] as? QueryEntry<K.Value> {
            return existing
        }
        let newEntry = QueryEntry<K.Value>()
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
