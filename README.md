# Voyager（ボイジャー）

Apple Silicon の Mac で動くローカル推論サーバー。利用者ごとに一つの管理主体が 0〜N 個の Worker を制御する。Swift Distributed Actors による管理接続、起動・状態照会の CLI、ORION からの自動起動を実装。単体のSwiftPM版は、明示的に起動したMuseワーカーでテキストを逐次生成できる。

```mermaid
flowchart LR
    A["ORION / Swift client"] -->|"Unix domain socket"| B["VoyagerLink · SwiftNIO"]
    B --> S["VoyagerActors.Service · distributed actor"]
    S --> C["Voyager Runtime"]
    C --> D["Worker A"]
    C -.-> E["Worker B … N · 未検証"]
    D & E --> F["Metal GPU"]
```

| 知りたいこと | 文書 |
|---|---|
| 何ができれば完成か | [要件と受け入れ条件 V01〜V15](SPEC.md) |
| 誰が起動・配置・停止を決めるか | [アーキテクチャ、資源管理、API](DESIGN.md) |
| 何を確認し、何が未検証か | [実機試験、TLA+、性能の採用判定](VERIFICATION.md) |

最初の対象は Muse Glimmer 1.5 30B と DFlash-2。Mac の機種名で台数を決めず、メモリ余力と応答時間、処理量から同一 Worker 内の並列化と Worker 増設を選ぶ。0 個でも状態と起動できない理由を確認できる設計とする。

## 起動と終了

ORION は同梱の `voyager serve --managed` を必要なときだけ起動し、接続上で利用登録（acquireLease）を行う。最後の登録が解除されると管理サービスも停止する。状態照会や登録前の接続は常駐に影響しない。初回登録、未登録の接続、CLI の状態照会は各10秒を上限とする。独立して起動するには `swift run voyager serve` を使う。別のターミナルで `swift run voyager status` を実行すると管理世代と推論ワーカー数を確認できる。管理ソケットは `~/.voyager/service.sock`。ORION のヘルパーは同梱されたネイティブワーカーを使い、起動時にモデルを準備する。

## 単体版でMuseを試す

Apple Silicon、macOS 26以降。ORIONを終了し、同じユーザーの管理サービスが終了してから起動する。
[Assets.swift](Sources/VoyagerMuse/Native/Assets.swift) に固定したモデルとトークナイザーが
Hugging Faceのローカルキャッシュに必要。準備スクリプトは検証済みのmacOS用wheelから
実行ファイル、Metalライブラリ、ライセンス、第三者通知だけを取り出す。

```sh
bash Scripts/prepare-muse.sh
swift build --product voyager
.build/debug/voyager serve --muse "$PWD/.build/muse-0.1.0rc7"
```

別のターミナルで同じディレクトリから状態を確認する。起動前の検査と試験生成が成功すると
`readyWorkers=1` になる。0のままの場合は起動側の標準エラーを確認する。

```sh
.build/debug/voyager status
printf '%s' '日本の首都を一語で教えてください。' | .build/debug/voyager chat
```

入力は標準入力からEOFまで。APIのモデルIDは `muse-glimmer-1.5-30b`。
Ctrl-Cでクライアントを閉じると当該依頼を取り消す。サーバーを終了するには起動側でCtrl-Cを押す。
1プロセス1生成枠で、使用中の追加要求には `overloaded` を返す。
上限は入力のUTF-8バイト数を使って安全側で判定し、出力は最大1,024トークン。
ORION と接続する場合は、会話ごとのセッションでテキスト、画像、ツール呼び出しを処理する。CLI の chat は単発のテキスト入力に対応する。

## Swift からの利用

SwiftPM の依存先は `https://github.com/salescore-inc/Voyager.git`。クライアントには `VoyagerLink` と `VoyagerActors`、ネイティブワーカーを起動するホストには `VoyagerMuse` と `VoyagerLink` をリンクする。

macOS 15 以降、Swift 6.4。呼び出し側は `VoyagerLink` と `VoyagerActors` を利用する。既存の待受ソケットに接続し、クロージャーの終了時に接続を閉じる。

```swift
import VoyagerActors
import VoyagerLink

func readStatus(at path: String) async throws -> ServiceStatus {
    try await VoyagerLink.Connection.withService(at: path) { service in
        try await service.status()
    }
}
```

ホスト側は受理した NIO チャネルごとに `VoyagerLink.Connection.serve(on:session:)` を呼び、接続単位の [InferenceSession](Sources/VoyagerActors/Service/InferenceSession.swift) を渡す。アプリ側の API は [VoyagerActors.Service](Sources/VoyagerActors/Service/Service.swift) に定義した。生成開始後は `next` で差分を受け取る。明示取消には ID と取消キーが必要。CLI は `completed`、アプリは使用量付きの `result` で終端を確認する。

### 確認とスキーマ更新

```sh
timeout 180 swift test --filter 'ConnectionTests|ManagedHostTests|PoolTests|TextTests|DriverTests|AdmissionTests'
```

初回は依存解決を先に行う。通常のビルドは同梱の生成コードを使用する。公開型の変更時は [swift-actor-system 0.3.0](https://github.com/1amageek/swift-actor-system/tree/0.3.0) の `actor-system` と `ActorSystemDistributed` を同じ Swift 6.4 ツールチェーンでビルドし、その両方を含むディレクトリを `ACTOR_SYSTEM_BIN` に指定して [生成スクリプト](Scripts/generate-actors.sh) を実行する。`ActorSchema.lock` と生成された Swift ソースを一緒に確認する。
