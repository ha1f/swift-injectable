import SwiftInjectable
import SwiftUI

/// クエリキャッシュにアクセスするための DynamicProperty
/// Apollo Client の useQuery に倣った設計
///
/// ```swift
/// @Hook
/// struct UseTodosQuery {
///     @Injected var repository: any TodoRepositoryProtocol
///     let query = UseQuery(\.todos, cachePolicy: .cacheFirst)
///
///     func fetch() async {
///         await query.fetch {
///             try await repository.fetchAll()
///         }
///     }
/// }
/// ```
@MainActor
public struct UseQuery<Value: Sendable>: DynamicProperty {
    @Injected(default: QueryCache.shared) var cacheRepository: QueryCache
    private let keyPath: KeyPath<QueryCache, QueryEntry<Value>>
    private let cachePolicy: QueryCachePolicy

    public init(
        _ keyPath: KeyPath<QueryCache, QueryEntry<Value>>,
        cachePolicy: QueryCachePolicy = .cacheFirst
    ) {
        self.keyPath = keyPath
        self.cachePolicy = cachePolicy
    }

    private var entry: QueryEntry<Value> {
        cacheRepository[keyPath: keyPath]
    }

    /// 取得済みデータ
    public var data: Value? { entry.data }

    /// 読み込み中かどうか
    public var isLoading: Bool { entry.isLoading }

    /// 最後に発生したエラー
    public var error: (any Error)? { entry.error }

    /// データを取得してキャッシュに書き込む
    /// `cachePolicy` に従い、不要な fetch をスキップする。
    /// `fetcher` は hook と同じ MainActor で動くので、`@Injected` の依存をそのまま使える
    public func fetch(_ fetcher: @MainActor () async throws -> Value) async {
        switch cachePolicy {
        case .cacheOnly:
            return
        case .cacheFirst:
            if entry.data != nil { return }
            await entry.load(fetcher)
        case .networkOnly:
            await entry.load(fetcher)
        case .cacheAndNetwork:
            await entry.load(fetcher)
        }
    }

    /// `cachePolicy` にかかわらず取り直す
    /// 引っ張って更新するときや、変わったとわかっているときに使う
    public func refetch(_ fetcher: @MainActor () async throws -> Value) async {
        await entry.load(fetcher)
    }

    /// 取り直さずに、キャッシュのデータを書き換える
    /// 書き込みの返事に新しい値が入っているときや、続きを読み足すときに使う。
    /// 途中の fetch の結果は、これより古いので捨てる
    public func update(_ value: Value) {
        entry.replace(with: value)
    }

    /// キャッシュを無効化してデータをクリアする
    public func invalidate() {
        entry.replace(with: nil)
    }
}
