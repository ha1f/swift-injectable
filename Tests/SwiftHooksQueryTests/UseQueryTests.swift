import Foundation
import SwiftInjectable
import SwiftHooksQuery
import Testing

// MARK: - テスト用キー定義

private enum NumbersQueryKey: QueryKey {
    typealias Value = [Int]
}

private enum StringQueryKey: QueryKey {
    typealias Value = String
}

private enum NameQueryKey: QueryKey {
    typealias Value = String
}

extension QueryCache {
    subscript(name id: Int) -> QueryEntry<String> {
        entry(for: NameQueryKey.self, id: id)
    }

    var city: QueryEntry<String> { entry() }
    var country: QueryEntry<String> { entry() }
    subscript(city id: Int) -> QueryEntry<String> { entry(id: id) }

    var numbers: QueryEntry<[Int]> {
        entry(for: NumbersQueryKey.self)
    }

    var text: QueryEntry<String> {
        entry(for: StringQueryKey.self)
    }
}

// MARK: - QueryCache テスト

@Suite("QueryCache テスト")
@MainActor
struct QueryCacheTests {

    @Test("初期状態: data は nil")
    func initialState() {
        let cache = QueryCache()
        let entry = cache.numbers
        #expect(entry.data == nil)
        #expect(entry.isLoading == false)
        #expect(entry.error == nil)
    }

    @Test("同じキーのentryは同一インスタンスを返す")
    func sameEntryInstance() {
        let cache = QueryCache()
        let entry1 = cache.entry(for: NumbersQueryKey.self)
        let entry2 = cache.entry(for: NumbersQueryKey.self)
        #expect(entry1 === entry2)
    }

    @Test("異なるキーのentryは別インスタンスを返す")
    func differentEntryInstances() {
        let cache = QueryCache()
        let numbersEntry = cache.entry(for: NumbersQueryKey.self)
        let stringEntry = cache.entry(for: StringQueryKey.self)
        #expect(numbersEntry !== stringEntry)
    }

    @Test("data を直接設定して取得できる")
    func directDataAccess() {
        let cache = QueryCache()
        cache.numbers.data = [1, 2, 3]
        #expect(cache.numbers.data == [1, 2, 3])
    }
}

// MARK: - UseQuery cachePolicy テスト

@Suite("UseQuery cachePolicy テスト")
@MainActor
struct UseQueryCachePolicyTests {

    @Test("cacheFirst: データがなければ fetch する")
    func cacheFirstFetchesWhenEmpty() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers, cachePolicy: .cacheFirst)
            await query.fetch { [1, 2, 3] }
            #expect(query.data == [1, 2, 3])
            #expect(query.isLoading == false)
            #expect(query.error == nil)
        }
    }

    @Test("cacheFirst: データがあれば fetch しない")
    func cacheFirstSkipsWhenCached() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1, 2, 3]
        }) {
            let query = UseQuery(\.numbers, cachePolicy: .cacheFirst)
            await query.fetch { [4, 5, 6] }
            #expect(query.data == [1, 2, 3])
        }
    }

    @Test("networkOnly: キャッシュがあっても常に fetch する")
    func networkOnlyAlwaysFetches() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1, 2, 3]
        }) {
            let query = UseQuery(\.numbers, cachePolicy: .networkOnly)
            await query.fetch { [4, 5, 6] }
            #expect(query.data == [4, 5, 6])
        }
    }

    @Test("cacheOnly: fetch しない")
    func cacheOnlyNeverFetches() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1, 2, 3]
        }) {
            let query = UseQuery(\.numbers, cachePolicy: .cacheOnly)
            await query.fetch { [4, 5, 6] }
            #expect(query.data == [1, 2, 3])
        }
    }

    @Test("cacheAndNetwork: キャッシュがあっても fetch して更新する")
    func cacheAndNetworkFetchesAndUpdates() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1, 2, 3]
        }) {
            let query = UseQuery(\.numbers, cachePolicy: .cacheAndNetwork)
            await query.fetch { [4, 5, 6] }
            #expect(query.data == [4, 5, 6])
        }
    }

    @Test("fetch 失敗時に error が設定される")
    func fetchFailure() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers, cachePolicy: .networkOnly)
            await query.fetch { throw URLError(.notConnectedToInternet) }
            #expect(query.data == nil)
            #expect(query.error != nil)
            #expect(query.isLoading == false)
        }
    }

    @Test("fetch 成功後の失敗: data は残る")
    func dataPreservedAfterFailure() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers, cachePolicy: .networkOnly)
            await query.fetch { [1, 2, 3] }
            #expect(query.data == [1, 2, 3])

            await query.fetch { throw URLError(.badURL) }
            #expect(query.data == [1, 2, 3])
            #expect(query.error != nil)
        }
    }

    @Test("invalidate: キャッシュがクリアされる")
    func invalidate() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1, 2, 3]
        }) {
            let query = UseQuery(\.numbers)
            #expect(query.data == [1, 2, 3])
            query.invalidate()
            #expect(query.data == nil)
            #expect(query.error == nil)
        }
    }
}

// MARK: - キャッシュ共有テスト

@Suite("QueryCache 共有テスト")
@MainActor
struct QueryCacheSharingTests {

    @Test("同じキーの UseQuery は同じキャッシュを共有する")
    func sharedCache() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query1 = UseQuery(\.numbers)
            let query2 = UseQuery(\.numbers)

            await query1.fetch { [1, 2, 3] }

            #expect(query2.data == [1, 2, 3])
        }
    }

    @Test("異なるキーの UseQuery は独立している")
    func independentKeys() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let numbersQuery = UseQuery(\.numbers)
            let textQuery = UseQuery(\.text)

            await numbersQuery.fetch { [1, 2, 3] }
            await textQuery.fetch { "hello" }

            #expect(numbersQuery.data == [1, 2, 3])
            #expect(textQuery.data == "hello")
        }
    }
}

// MARK: - ID ごとのキャッシュ

@Suite("ID ごとの QueryCache テスト")
@MainActor
struct QueryCacheIDTests {

    @Test("同じ ID は同じキャッシュを共有し、違う ID は独立している")
    func entriesByID() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let first = UseQuery(\.[name: 1])
            let sameAsFirst = UseQuery(\.[name: 1])
            let second = UseQuery(\.[name: 2])

            await first.fetch { "one" }

            #expect(sameAsFirst.data == "one")
            #expect(second.data == nil)
        }
    }

    @Test("QueryKey を作らなくても、書いた場所と ID で見分ける")
    func entriesByCaller() {
        let cache = QueryCache()
        #expect(cache.city === cache.city)
        #expect(cache.city !== cache.country)
        #expect(cache[city: 1] === cache[city: 1])
        #expect(cache[city: 1] !== cache[city: 2])
    }

    @Test("ID なしの entry とは別になる")
    func entryWithoutID() {
        let cache = QueryCache()
        #expect(cache.entry(for: NameQueryKey.self) !== cache[name: 1])
    }
}

// MARK: - 書き換えと取り消し

@Suite("UseQuery の書き換えと取り消しのテスト")
@MainActor
struct UseQueryUpdateTests {

    @Test("update: データが替わり、前のエラーが消える")
    func update() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers)
            await query.fetch { throw URLError(.badURL) }
            query.update([1])
            #expect(query.data == [1])
            #expect(query.error == nil)
        }
    }

    @Test("取り消された fetch はエラーにしない")
    func cancelledFetch() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1]
        }) {
            let query = UseQuery(\.numbers, cachePolicy: .networkOnly)
            await query.fetch { throw CancellationError() }
            #expect(query.data == [1])
            #expect(query.error == nil)
            #expect(query.isLoading == false)
        }
    }

    @Test("refetch: cacheFirst でデータがあっても取り直す")
    func refetch() async {
        await withTestInjection(configure: { store in
            store.queryCache.numbers.data = [1]
        }) {
            let query = UseQuery(\.numbers)
            await query.refetch { [2] }
            #expect(query.data == [2])
        }
    }

    @Test("途中の fetch の古い結果で、update した値を戻さない")
    func updateDuringFetch() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers)
            await query.fetch {
                await query.update([2])
                return [1]
            }
            #expect(query.data == [2])
            #expect(query.isLoading == false)
        }
    }

    @Test("あとから始めた fetch の結果を、先に始めた fetch の結果で戻さない")
    func overlappingFetches() async {
        await withTestInjection(configure: { store in _ = store.queryCache }) {
            let query = UseQuery(\.numbers, cachePolicy: .networkOnly)
            await query.fetch {
                await query.fetch { [2] }
                #expect(await query.isLoading)
                return [1]
            }
            #expect(query.data == [2])
            #expect(query.isLoading == false)
        }
    }

    @Test("注入していなければ、アプリに1つのキャッシュを分け合う")
    func sharedCacheByDefault() {
        let query = UseQuery(\.[city: 1_000_001])
        query.update("Kyoto")
        #expect(UseQuery(\.[city: 1_000_001]).data == "Kyoto")
    }
}
