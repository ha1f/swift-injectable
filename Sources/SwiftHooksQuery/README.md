# SwiftHooksQuery

Apollo Client の `useQuery` に倣ったサーバーステート管理ライブラリ。

## 概要

`QueryCache` がクエリ結果をキーごとに保持し、複数の hook 間でデータを共有する。`UseQuery` は `DynamicProperty` として `@Hook` 内で使い、キャッシュポリシーに従ったデータ取得を行う。

## 使い方

### 1. キャッシュに置くものを決める

```swift
extension QueryCache {
    var todos: QueryEntry<[Todo]> { entry() }
}
```

キーは、書いた場所（ファイルと property の名前）から決まる。モジュールをまたいで同じキーを使うときは、`QueryKey` の型を作り、`entry(for:)` に渡す。

`QueryCache` を注入しなければ、アプリに1つの `QueryCache.shared` を使う。ログアウトなどで分けるときは、`@Provide(as: QueryCache.self)` で注入する。

### 2. カスタムクエリ hook を作る

```swift
@Hook
@MainActor
struct UseTodosQuery {
    @Injected var repository: any TodoRepositoryProtocol
    let query = UseQuery(\.todos, cachePolicy: .cacheFirst)

    func fetch() async {
        await query.fetch {
            try await repository.fetchAll()
        }
    }
}
```

### 3. ビューで使う

```swift
struct TodoListView: View {
    var todosQuery = UseTodosQuery()

    var body: some View {
        Group {
            if todosQuery.query.isLoading {
                ProgressView()
            } else if let todos = todosQuery.query.data {
                List(todos) { todo in Text(todo.title) }
            }
        }
        .task { await todosQuery.fetch() }
    }
}
```

## 同じ形のデータを ID ごとに持つ

記事ごと、ユーザーごとのように、同じ形のデータがいくつもあるときは、`id` で分ける。`QueryCache` に subscript を生やすと、`KeyPath` で指定できる:

```swift
extension QueryCache {
    subscript(article id: Int) -> QueryEntry<Article> { entry(id: id) }
}

let query = UseQuery(\.[article: 1])
```

## キャッシュを書き換える

書き込みの返事に新しい値が入っているときは、取り直さずに `update` で書き換える:

```swift
func rename(_ title: String) async throws {
    query.update(try await repository.rename(id: id, title: title))
}
```

引っ張って更新するときのように、ポリシーにかかわらず取り直すときは `refetch` を使う。

`fetch` が重なったときは、あとから始めたものの結果が残る。途中で `update` した値も、それより前に始めた `fetch` の結果では戻らない。

`fetch` の途中で `Task` が取り消されたときは、`isLoading` だけを戻し、`data` と `error` は変えない。

## キャッシュポリシー

| ポリシー | 動作 |
|---|---|
| `.cacheFirst` | キャッシュがあれば返し、なければ fetch（デフォルト） |
| `.networkOnly` | 常に fetch。結果はキャッシュに書き込む |
| `.cacheOnly` | キャッシュのみ参照。fetch しない |
| `.cacheAndNetwork` | キャッシュを先に返し、裏で fetch して更新（stale-while-revalidate） |

## テスト

`withTestInjection` 内で `InjectionStore.queryCache` を使ってキャッシュをセットアップする:

```swift
await withTestInjection(configure: { store in
    store.queryCache.todos.data = [Todo(title: "test")]
}) {
    let hook = UseTodosQuery()
    #expect(hook.query.data?.count == 1)
}
```

## API リファレンス

| 型 | 説明 |
|---|---|
| `QueryKey` | クエリキャッシュのキーを定義するプロトコル。`associatedtype Value: Sendable` |
| `QueryEntry<Value>` | `@Observable` なクエリ結果コンテナ。`data` / `isLoading` / `error` を管理 |
| `QueryCache` | キーごとに `QueryEntry` を保持するキャッシュストア |
| `QueryCachePolicy` | キャッシュポリシー enum |
| `UseQuery<Value>` | クエリキャッシュにアクセスする `DynamicProperty`。`fetch` / `refetch` / `update` / `invalidate` メソッドを提供 |
| `InjectionStore.queryCache` | `withTestInjection` 内でキャッシュにアクセスするためのプロパティ |

## 内部動作

1. `QueryCache` の extension に computed property か subscript を生やし、`KeyPath` でアクセス可能にする
2. **QueryCache** は、書いた場所か `QueryKey` の型と、`id` をキーとして `QueryEntry` を管理。同じキーの `UseQuery` は同じ `QueryEntry` インスタンスを共有する
3. **UseQuery** は `@Injected` で `QueryCache` を解決し（テスト時は `withTestInjection` でオーバーライド）、`KeyPath` で `QueryEntry` にアクセスする
4. **QueryEntry** は `@Observable` なので、`data` / `isLoading` / `error` の変更が自動的に SwiftUI のビュー更新を駆動する
