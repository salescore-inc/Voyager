# Voyager（ボイジャー）

Apple Silicon の Mac で動くローカル推論サーバー。利用者ごとに一つの管理主体が 0〜N 個の Worker を制御する。Swift Distributed Actors による管理接続、起動・状態照会の CLI、ORION からの自動起動を実装。現在は管理サービスのみで、推論 Worker は未接続。

```mermaid
flowchart LR
    A["ORION / Swift client"] -->|"Unix domain socket"| B["VoyagerLink · SwiftNIO"]
    B --> S["VoyagerActors.Service · distributed actor"]
    S -.-> C["Voyager Runtime"]
    C --> D["Worker A"]
    C --> E["Worker B … N"]
    D & E --> F["Metal GPU"]
```

| 知りたいこと | 文書 |
|---|---|
| 何ができれば完成か | [要件と受け入れ条件 V01〜V15](SPEC.md) |
| 誰が起動・配置・停止を決めるか | [アーキテクチャ、資源管理、API](DESIGN.md) |
| 何を確認し、何が未検証か | [実機試験、TLA+、性能の採用判定](VERIFICATION.md) |

最初の対象は Muse Glimmer 1.5 30B と DFlash-2。Mac の機種名で台数を決めず、メモリ余力と応答時間、処理量から同一 Worker 内の並列化と Worker 増設を選ぶ。0 個でも状態と起動できない理由を確認できる設計とする。

## 起動と終了

ORION は同梱の `voyager serve --managed` を必要なときだけ起動し、接続上で利用登録（acquireLease）を行う。最後の登録が解除されると管理サービスも停止する。状態照会や登録前の接続は常駐に影響しない。初回登録、未登録の接続、CLI の状態照会は各10秒を上限とする。独立して起動するには `swift run voyager serve` を使う。別のターミナルで `swift run voyager status` を実行すると管理世代と推論ワーカー数を確認できる。管理ソケットは `~/.voyager/service.sock`。ORION 側で推論を移行するまでは、管理サービスへの接続でモデルを読み込まない。

## Swift からの利用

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

ホスト側は受理した NIO チャネルごとに `VoyagerLink.Connection.serve(on:session:)` を呼び、接続単位の [InferenceSession](Sources/VoyagerActors/Service/InferenceSession.swift) を渡す。アプリ側の API は [VoyagerActors.Service](Sources/VoyagerActors/Service/Service.swift) に定義した。生成開始後は `next` で差分を受け取る。明示取消には ID と取消キーが必要。成功を示す終端は `completed` のみ。

### 確認とスキーマ更新

```sh
timeout 180 swift test --filter 'ConnectionTests|ManagedHostTests'
```

初回は依存解決を先に行う。通常のビルドは同梱の生成コードを使用する。公開型の変更時は [swift-actor-system 0.3.0](https://github.com/1amageek/swift-actor-system/tree/0.3.0) の `actor-system` と `ActorSystemDistributed` を同じ Swift 6.4 ツールチェーンでビルドし、その両方を含むディレクトリを `ACTOR_SYSTEM_BIN` に指定して [生成スクリプト](Scripts/generate-actors.sh) を実行する。`ActorSchema.lock` と生成された Swift ソースを一緒に確認する。
