# Voyager（ボイジャー）

Voyager は、Apple Silicon の Mac でローカル推論を提供する Swift パッケージです。Swift クライアントと CLI は、同じ macOS ユーザーの推論サービスに接続できます。サービスはワーカーの起動と停止、生成要求の受付、応答のストリーミング、キャンセルを管理します。

```mermaid
flowchart LR
    A["Swift クライアント / CLI"] -->|"Unix ドメインソケット"| B["VoyagerLink · SwiftNIO"]
    B --> S["VoyagerActors.Service · Distributed Actor"]
    S --> C["VoyagerRuntime"]
    C --> D["VoyagerMuse · Muse ワーカー"]
    D --> F["Metal GPU"]
```

| 知りたいこと | 文書 |
|---|---|
| 何ができれば完成か | [要件と受け入れ条件 V01〜V15](SPEC.md) |
| 誰が起動・配置・停止を決めるか | [アーキテクチャ、資源管理、API](DESIGN.md) |
| 何を確認し、何が未検証か | [実機試験、TLA+、性能の採用判定](VERIFICATION.md) |

現在の推論バックエンドは Muse Glimmer 1.5 30B と DFlash-2 を使用します。CLI で起動できる Muse ワーカーは 1 個です。複数ワーカーの自動増減は設計段階です。

## 起動と終了

管理ソケットは `~/.voyager/service.sock` です。CLI ではユーザーごとに 1 つのサービスを起動できます。別のモードに切り替えるときは、現在のサービスを終了してから起動してください。

| コマンド | 起動するもの | 終了条件 |
|---|---|---|
| `voyager serve` | 管理サービスのみ | 起動したターミナルで Ctrl-C |
| `voyager serve --managed` | クライアントの利用登録に連動する管理サービスのみ | 初回登録が 10 秒以内にない場合、または最後の登録接続が閉じたとき |
| `voyager serve --muse <ディレクトリ>` | 管理サービスと Muse ワーカー | 起動したターミナルで Ctrl-C |

`voyager status` は、起動中のサービスの世代、準備済みワーカー数、待機中の要求数を表示します。状態照会は利用登録を行いません。管理サービスだけを起動した場合、`readyWorkers=0` で、生成要求には `unavailable` が返ります。

## CLI で Muse を試す

Apple Silicon と macOS 26 以降が必要です。[Assets.swift](Sources/VoyagerMuse/Native/Assets.swift) に指定されたモデルとトークナイザーを、事前に `~/.cache/huggingface/hub/` に用意してください。`prepare-muse.sh` は macOS 用 wheel から実行ファイル、Metal ライブラリ、ライセンス、第三者通知を取り出します。モデルの重みは別途必要です。

リポジトリのルートで実行します。

```sh
bash Scripts/prepare-muse.sh
swift build --product voyager
.build/debug/voyager serve --muse "$PWD/.build/muse-0.1.0rc7"
```

別のターミナルで同じディレクトリを開き、`status` で状態を確認します。起動時の検査と試験生成が完了し、`readyWorkers=1` と表示されたら `chat` を実行してください。0 のままの場合は、起動側の標準エラーを確認してください。

```sh
.build/debug/voyager status
printf '%s' '日本の首都を一語で教えてください。' | .build/debug/voyager chat
```

`chat` は標準入力から EOF までを 1 回のテキスト生成要求として送り、応答を順次表示します。入力の上限は UTF-8 で 8,192 バイトで、テンプレートを含む長さも検査します。出力は最大 1,024 トークンです。生成中にクライアントを Ctrl-C で閉じると、その要求が取り消されます。生成枠が使用中の場合、追加要求には `overloaded` が返ります。

## Swift からの利用

Swift 6.4、macOS 15 以降に対応しています。SwiftPM の依存先は `https://github.com/salescore-inc/Voyager.git` です。Muse ワーカーを動かす Mac には、上記の実行環境が必要です。

| ライブラリ | 役割 |
|---|---|
| `VoyagerActors` | 生成要求、応答イベント、サービスの公開 API |
| `VoyagerLink` | ローカル接続、サービスの起動と利用登録 |
| `VoyagerMuse` | ネイティブワーカーを使う推論サービスのホスト |

### クライアント

`VoyagerLink` と `VoyagerActors` をリンクします。次の例は起動中のサービスに接続し、状態を取得します。クロージャーの終了時に接続が閉じます。

```swift
import VoyagerActors
import VoyagerLink

func readStatus(at path: String) async throws -> ServiceStatus {
    try await VoyagerLink.Connection.withService(at: path) { service in
        try await service.status()
    }
}
```

生成する場合は、次の操作を 1 つの接続内で行います。[Service](Sources/VoyagerActors/Service/Service.swift) に渡すモデル ID は `muse-glimmer-1.5-30b` です。

1. `acquireLease()` で接続を利用登録します。
2. `begin(_:)` に [GenerationRequest](Sources/VoyagerActors/Messages/GenerationRequest.swift) を渡します。
3. `next(_:)` に要求 ID を渡し、[GenerationEvent](Sources/VoyagerActors/Messages/GenerationEvent.swift) を順に受け取ります。`text` は差分、`completed` と `result` は生成終了、`lengthLimit` は長さ上限、`cancelled` は取消を表します。
4. 生成を途中で取り消す場合は、要求 ID と取消キーを `cancel(_:key:)` に渡します。

トークン列で要求を送る場合は、会話 ID を指定し、画像やツールの情報を渡せます。Voyager はモデルが生成したツール呼び出しを返します。引数の検証、実行の承認、ツールの実行はクライアントが担当します。

### ホスト

Muse を使う場合は [VoyagerMuse.Server.serve(at:directory:managed:)](Sources/VoyagerMuse/Native/Server.swift) にエンドポイント、ネイティブランタイムのディレクトリ、利用登録に連動して終了するかどうかを渡します。

独自の推論処理を接続する場合は、接続ごとに [InferenceSession](Sources/VoyagerActors/Service/InferenceSession.swift) を実装したセッションを用意し、受理したソケットとともに [VoyagerLink.Connection.serve(on:session:)](Sources/VoyagerLink/Connection/Connection.swift) に渡します。

## 確認とスキーマ更新

```sh
timeout 180 swift test --filter 'ConnectionTests|ManagedHostTests|PoolTests|TextTests|DriverTests|AdmissionTests'
```

初回は先に `swift package resolve` を実行してください。通常のビルドでは同梱の生成コードを使用します。公開型の変更時は [swift-actor-system 0.3.0](https://github.com/1amageek/swift-actor-system/tree/0.3.0) の `actor-system` と `ActorSystemDistributed` を同じ Swift 6.4 ツールチェーンでビルドし、その両方を含むディレクトリを `ACTOR_SYSTEM_BIN` に指定して [生成スクリプト](Scripts/generate-actors.sh) を実行します。`ActorSchema.lock` と生成された Swift ソースを一緒に確認してください。
