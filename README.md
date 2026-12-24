# Voyager

Apple Silicon 上で動くローカル推論サーバーと Swift クライアント。

Voyager がモデルの読み込みと推論を引き受けます。同じ Mac 上のアプリと CLI は、ユーザー専用の Unix ドメインソケットを通じて 1 つのサーバーを共有できます。Swift からは Distributed Actors で生成を開始し、応答をストリーミングで受け取れます。

どちらのモデルも同じ Swift API と CLI でテキストと画像を受け取ります。各サーバーは起動時に選んだモデルだけを実行します。

| モデル | サーバーとチャットの指定 | Swift の `model` |
|---|---|---|
| Muse Glimmer 1.5 30B | `--muse`（チャットでは省略可） | `muse-glimmer-1.5-30b` |
| LFM3-VL-2B | `--lfm3` または `--lfm3-vl` | `lfm3-vl-2b` |

## Muse Glimmer で始める

Muse Glimmer 1.5 30B を Metal と DFlash-2 で実行します。Apple Silicon 搭載の Mac、macOS 26 以降、Swift 6.4、Hugging Face CLI（`hf`）が必要です。

<details>
<summary>初回のみ · モデルとトークナイザーを取得する（約 17 GiB）</summary>

[モデル](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-ExecuTorch)へのアクセスに認証が必要な場合は、利用権限のあるアカウントで `hf auth login` を実行してください。

```sh
hf download meta-models/Muse-Glimmer-1.5-30B-ExecuTorch \
  metal-int4-text-vision/model.pte metal-int4-text-vision/pos_embed.bin \
  --revision e290bb1556dce9ffc4d90b19ee819ea3b5ad89f9 \
  --cache-dir "$HOME/.cache/huggingface/hub"

hf download mlx-community/Muse-Glimmer-1.5-30B-MLX-4bit \
  tokenizer.json chat_template.jinja \
  --revision 1ede117ae1ba2dc0b9fa8bc840bf5bd809d6b607 \
  --cache-dir "$HOME/.cache/huggingface/hub"
```

Voyager は起動時にファイルの整合性とメモリ余力を確認します。[起動条件](Sources/VoyagerRuntime/Native/WorkerResources.swift)は Metal の推奨ワーキングセットが 21 GiB 以上、物理メモリから固定メモリと圧縮メモリを引いた残りが 25 GiB 以上です。

</details>

**ターミナル 1** でランタイムを準備し、サーバーを起動します。

```sh
git clone https://github.com/salescore-inc/Voyager.git
cd Voyager
swift build --product voyager
runtime="$(bash Scripts/prepare-muse.sh)" && .build/debug/voyager serve --muse "$runtime"
```

**ターミナル 2** で同じリポジトリを開き、`readyWorkers=1` になったらプロンプトを送ります。

```sh
.build/debug/voyager status
printf '%s' '夕焼けが赤く見える理由を一文で説明してください。' | .build/debug/voyager chat
```

`chat` は標準入力を 1 回の要求として読み、最大 1,024 トークンを出力します。生成を中断するにはターミナル 2 で、モデルを解放してサーバーを終了するにはターミナル 1 で Ctrl-C を押します。

## LFM3 と DFlash2 で始める

Apple Silicon 上で [Liquid AI の GGUF](https://huggingface.co/LiquidAI/LFM3-VL-2B-DFlash2-GGUF) を llama.cpp の Metal バックエンドで実行します。M4 Max で確認した方式は、DFlash2 の候補を 1 列ずつ検証します。[M5 以降向けのツリー検証](https://github.com/Liquid4All/lfm3-metal)とは速度の条件が異なります。

テキスト専用版から移行する場合も、下記の準備コマンドを実行してください。画像用のプロジェクターも取得します。Swift では旧モデル ID `lfm3-1.7b` を `lfm3-vl-2b` に変更してください。

初回は Xcode、Swift 6.4、CMake、Ninja、Hugging Face CLI（`hf`）を用意します。両ターミナルで Voyager リポジトリを開きます。同じユーザーで起動できるサーバーは 1 つです。切り替えるときは先に既存のサーバーを終了します。

**ターミナル 1** でモデルと対応するドラフトを取得し、ワーカーをビルドして起動します。

```sh
swift build --product voyager
runtime="$(bash Scripts/prepare-lfm3.sh --lfm3)" && .build/debug/voyager serve --lfm3 "$runtime"
```

**ターミナル 2** で `readyWorkers=1` を確認し、質問を送ります。

```sh
.build/debug/voyager status
printf '%s' '日本の首都はどこですか？' | .build/debug/voyager chat --lfm3
```

モデルは `~/.cache/huggingface/hub`、ワーカーは `.build` に保存されます。次回は保存したワーカーのディレクトリを直接 `serve` に渡すとオフラインで起動できます。LFM3 は会話履歴を毎回処理します。コンテキストは 8,192 トークン、出力は最大 1,024 トークンです。ツールとトークン列の直接入力には対応していません。

## 画像を送る

起動中のモデルに合わせて次のいずれかを使います。最後の質問に JPEG を 1 枚添付できます。上限は 3 MiB、縦横各 8,192 ピクセル、合計 16,777,216 画素です。

```sh
printf '%s' '何が写っていますか？' | .build/debug/voyager chat --muse --image photo.jpg
printf '%s' '何が写っていますか？' | .build/debug/voyager chat --lfm3 --image photo.jpg
```

## Swift から生成する

クライアントは Swift 6.4、macOS 15 以降に対応しています。`Package.swift` のパッケージ依存に Voyager を追加します。

```swift
.package(url: "https://github.com/salescore-inc/Voyager.git", branch: "main")
```

クライアントのターゲットに次の 2 つのプロダクトを追加します。

```swift
.product(name: "VoyagerLink", package: "Voyager"),
.product(name: "VoyagerActors", package: "Voyager")
```

起動済みのサーバーに接続して画像を送ります。モデルを変えるときは `model` だけを変更します。テキストだけで質問する場合は `image` を省略します。

```swift
import Foundation
import VoyagerActors
import VoyagerLink

let endpoint = try Endpoint.makeForCurrentUser()
let path = try endpoint.runningSocket()
let jpeg = try Data(contentsOf: URL(fileURLWithPath: "photo.jpg"))
let request = ChatRequest(
    id: UUID().uuidString,
    cancellationKey: UUID().uuidString,
    model: "muse-glimmer-1.5-30b",
    messages: [.user("What is in this image?", image: jpeg)],
    maxTokens: 256
)

try await Connection.withService(at: path) { service in
    _ = try await service.acquireLease()
    try await service.begin(chat: request)
    while true {
        let event = try await service.next(request.id)
        switch event {
        case .text(let text):
            print(text, terminator: "")
        case .completed, .result:
            print()
            return
        case .lengthLimit:
            print("…")
            return
        case .cancelled:
            throw CancellationError()
        }
    }
}
```

クロージャーを抜けると接続が閉じます。生成だけを取り消すには、同じ [Service](Sources/VoyagerActors/Service/Service.swift) で `cancel(request.id, key: request.cancellationKey)` を呼びます。

### 画像とモデルの対応範囲

[ChatRequest](Sources/VoyagerActors/Chat/ChatRequest.swift) は 1 回の要求につき、履歴中の任意のユーザー発言に JPEG を 1 枚添付できます。画像を見せた後に質問を続ける場合は、最初に画像を添付した発言をそのまま履歴に含めます。旧サーバーが履歴中の位置指定に対応していない場合は `invalidRequest("imageMessageIndex")` を返します。従来の `service.begin(request)` と `GenerationRequest.images` は引き続き最後のユーザー発言に添付します。

`service.status()` と `service.acquireLease()` の戻り値の `capabilities` から、モデル名、ネイティブのコンテキスト長、チャットの出力上限、画像の制限、トークン入力でのツール対応を確認できます。管理専用または旧サーバーでは `nil` です。稼働状況は `readyWorkers` で確認します。

| モデル | ネイティブのコンテキスト | チャットの最大出力 | 推論時の画像の長辺 |
|---|---:|---:|---:|
| Muse Glimmer 1.5 30B | 16,384 トークン | 1,024 トークン | 1,024 px |
| LFM3-VL-2B | 8,192 トークン | 1,024 トークン | 1,280 px |

入力時に JPEG の圧縮データを検査し、EXIF の向きを反映して必要な場合だけ縮小します。8 ビットの標準的な JPEG とプログレッシブ JPEG を対象とし、行の途中でリスタート区間を区切る形式など、完全に検査できない画像は `invalidRequest("image")` で拒否します。チャットはモデル固有のテンプレートと入力制限も適用されます。

### Muse で会話を続ける

同じ接続で `conversationID` を維持し、毎回の要求に会話履歴を含めてください。テキスト生成が正常に完了すると、次の入力と共通する先頭部分の KV キャッシュを再利用できます。接続・会話・利用可能なツールを切り替えた場合と、画像を含む要求ではキャッシュが破棄されます。空の会話 ID と名前付きの会話は別々に扱います。

### Muse の共通入力を事前に読み込む

接続の利用権を取得した後、会話を始める前に、次の会話と共有できる先頭のトークン列だけを渡します。通常の会話 ID に特別な意味はありません。

```swift
let prefix = PrefixRequest(id: UUID().uuidString, cancellationKey: UUID().uuidString, tokens: tokens)
try await service.begin(prefill: prefix)
let event = try await service.next(prefix.id)
```

`VoyagerMuse` の [PrefixRequest](Sources/VoyagerMuse/Text/PrefixRequest.swift) は対応状況を照会します。未対応のサーバーには送信せず、`invalidRequest("prefill")` を返します。正常終了時は `.result` で使用量だけが届きます。内部で生成する 1 トークンは表示されません。次の会話と同じ接続を維持し、実際に再利用されたトークン数は次の `TokenRequest` の結果の `cached` で確認してください。

### 再署名した Muse ワーカーを組み込む

配布元のバイナリを使う場合は従来の `serve(at:directory:managed:)` が署名と固定ハッシュを照合します。ホストが再署名する場合は、ビルド設定で信頼したチーム ID と署名識別子を指定します。検査対象のファイルから信頼条件を自動取得しないでください。

```swift
try await VoyagerMuse.Server.serve(at: endpoint, directory: directory, managed: true,
                                   trust: .signed(teamID: teamID, identifier: identifier))
```

モデルと Metal ライブラリはどちらの経路でも固定ハッシュで検証します。起動枠とメモリは子プロセスの起動ごとに確保し、終了を確認してから解放します。

## 実行時の動作

- **接続**　CLI と Swift クライアントは `~/.voyager/service.sock` に接続します。`serve` と `serve --managed` は管理機能だけを起動します。推論には `serve` に `--muse`、`--lfm3`、`--lfm3-vl` のいずれかとワーカーのディレクトリを指定します。ワーカーの準備が整うまで、生成要求には `unavailable` が返ります。
- **同時実行**　各ワーカーは同時に 1 件を生成します。別の接続からの同時要求には `overloaded`、同じ接続で前の要求が終了する前に生成を開始すると `conflict` を返します。
- **ワーカーの復旧**　生成中にワーカーが停止すると、その要求には `interrupted` を返します。送信済みの要求は再送しません。単体起動ではサーバーを起動し直してください。管理モードの Muse では、稼働確認後の異常終了や通信期限超過に限り、次の正常な回答までに 1 回だけワーカーを再起動します。
- **生成の取消**　取消が確定しても、次の要求を受け付けるまでに時間がかかる場合があります。Muse は取消処理の終了を確認し、LFM3 は送信済みの生成を止めた後にワーカーを再起動して動作を確認します。
- **Muse の画像とツール**　`VoyagerMuse` の [TokenRequest](Sources/VoyagerMuse/Text/TokenRequest.swift) を `service.begin(tokens:)` に渡すと、会話 ID とともに最大 8 枚の JPEG とツール名を指定できます。従来の `GenerationRequest.tokens` も利用できます。[GenerationResult](Sources/VoyagerActors/Messages/GenerationResult.swift) に含まれるツール呼び出しの検証、承認、実行はクライアントが担当します。
- **ホストへの組み込み**　Swift から Muse ワーカーを起動するには [VoyagerMuse.Server](Sources/VoyagerMuse/Native/Server.swift) を使います。独自のバックエンドは [InferenceSession](Sources/VoyagerActors/Service/InferenceSession.swift) を実装し、[Connection.serve(on:session:)](Sources/VoyagerLink/Connection/Connection.swift) に渡します。
