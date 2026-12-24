# Voyager の設計検証

2026-12-21 · [要件](SPEC.md) ・ [設計](DESIGN.md)

## 実機で確認した境界

M4 Max、統合メモリ 36 GiB、macOS 27.2.1、Swift 6.4.3。配布物 [muse-inference 0.1.0rc7](https://pypi.org/project/muse-inference/0.1.0rc7/) 内のワーカーを一時的な Swift プログラムから直接起動した。対象は [Glimmer 1.5 30B Metal INT4 text](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-ExecuTorch/tree/e290bb1556dce9ffc4d90b19ee819ea3b5ad89f9/metal-int4-text)。同梱の _vendor/glimmer/serve_batching.py と _vendor/llm_server/multiplexed_worker_client.py を基に接続した。標準入出力は内部仕様であり、更新時に互換性を再検証する。

```text
Preparation    Python / official template → two rendered UTF-8 strings
Experiment     Swift Process ↔ JSONL pipes ↔ native worker → MLX / Metal
```

- Python の transformers で公式テンプレートを事前適用した。日付は 2026-12-21、reasoning_effort は low、add_generation_prompt を有効にした。質問は`「確認完了」とだけ返答してください。` と `日本語で、マーケティング戦略について詳しく解説してください。`。Swift が文字列を渡し、ワーカーがトークン化した。
- 起動条件は backend=mlx、dflash=true、dflash_n_draft=7、max_session_tokens=8192、max_sessions・max_decode_sequences・max_inflight_requests は各 1、prefix_cache_entries=0、bos_id=200000、eos_id=200001。ET_MLX_ENABLE_HELION_CACHE_KERNELS と ET_MLX_ENABLE_HELION_LINEAR_KERNELS は 1。生成は max_new_tokens=200、temperature=0、top_p=1、top_k=0、seed=0、停止文字列は `<|eot|>`。
- 起動ログに Apple M4 Max、DFlash2 のブロック長 16、最大提案数 7 を確認。投機の採択率は未計測。ワーカーは multiplexed=true、画像・動画は非対応と通知した。起動時に RE2 で正規表現を処理できず PCRE2 に切り替わった。2 入力のトークン数は公式 tokenizer.json による別計算と一致した。全トークン ID の一致までは確認していない。

| 操作 ID | 送信内容 | 観測した結果 |
|---|---|---|
| 1 | open | opened=true |
| 2 | 短い日本語要求 | 入力 161、生成 19。連結した出力に「確認完了」を含む |
| 3 → 4 | 長文要求の最初の出力で 3 を対象に cancel | 4 の取消応答の後、3 が done=true、finish_reason=stop、cancelled=true で終了。入力 166、生成 4 |
| 5 → 6 | reset 後に 2 と同じ入力 | 同じプロセスで reset=true、入力 161、生成 19。再度「確認完了」を含む。再利用トークンは 0 |
| 7 | close、標準入力を閉じて子の終了を待機 | closed=true、existed=true、終了コード 0 |

この試験は V02・V05 の一部。Swift からネイティブワーカーに直接接続できることを確認した。テンプレートの Swift 移植、最終本文だけの抽出、サーバー、キャッシュ再利用、配布版の Python 非依存性は未検証。今回の負荷条件と単発の結果から性能差は判断しない。

<details>
<summary>実験に使った配布物の SHA-256</summary>

```text
43fa4068d0709a7c430ebed4ed8ee642a3778fc69f6767c6a038d0581ac37a6c  model.pte
e085bf4e67f5ab6ad51aa72ca2322575c9e975124f323858c288929db2770a05  muse_glimmer_batching_worker
0d7017f30b67f25b4ecb8195cb6e5ca4a91c605e79ce5dbb3857713c092716f0  mlx.metallib
c9dbee66967b58f31a7c27f723c3760da3526ccd0427578e8905b0abb0031c4d  tokenizer.json
69a5398d64dd4b539c8dda2cd66a36397950241d6846acd3e24c75ef3586137f  tokenizer_config.json
ea996e9c9830d740c1527fbd51a3dd88ef2633bbfce9a6e969b2d617af5f5be3  chat_template.jinja
```

配布時はライセンス、同梱条件、第三者通知、署名・公証、再署名後のバイナリの識別と完全性を別途確認する。

</details>

## 管理主体の起動権と取消の実験

| 検証対象 | 条件と観測 | 設計への反映 |
|---|---|---|
| V01 旧経路 | Swift Foundation.Process から既定の起動方法で実ワーカーを起動。親の強制終了後に子が残ったまま別プロセスがロックを取得できた | 暗黙の FD 継承に依存しない |
| V01 改訂案 | 一時的な C の親が固定ファイルを `flock` し、`POSIX_SPAWN_CLOEXEC_DEFAULT` と `posix_spawn_file_actions_adddup2` で同じ記述子を専用 FD へ渡した。実ワーカーを ready 後に一時停止し、親の強制終了後も生存させた | 下表の全条件で期待どおり。署名済み Swift 製品からの実行は未検証 |
| V05 未送信 | 名前付きセッションの open 後、送っていない generate の ID を指定して cancel。`cancelled=true` が返り、対象の生成終端は届かず close と再 open が成功した | 未送信は生成の終端を待たずローカルで撤回。公式配布物の `multiplexed_worker_client.py` の送信前分岐も照合 |

改訂案では別の検査プロセスが毎回ロックファイルを開き直して取得を試みた。子は同じ公式バイナリの Muse 1 個体と、FD 継承を観測する軽量プロセス 1 個。二つの 30B モデルを同時ロードした試験ではない。

| 生存中のプロセス | 別の管理主体が起動権を取得できたか |
|---|---|
| 親と両方の子 | 取得できず |
| 親を強制終了、両方の子が生存 | 取得できず |
| 補助プロセスも終了、Muse だけが生存 | 取得できず |
| Muse を再開し、入力 EOF で終了した後 | 取得できた |

## TLA+ での検査

TLC 2.19。両モデルは独立した有限状態の安全性検査。各構成で未探索 0 件、違反 0 件。異なるモデルの状態数は合算しない。

| 対象 | モデル化した条件 | 異なる状態数 |
|---|---|---:|
| [Lifecycle](Verification/Lifecycle/VoyagerLifecycle.tla) ・ [設定](Verification/Lifecycle/VoyagerLifecycle.cfg) | V04・V05。2 要求、1 生成枠。未送信、送信中、送信済み、取消応答、生成終端、枠返却、停止、子の回収 | 156 |
| [Pool](Verification/Pool/VoyagerPool.tla) ・ [設定](Verification/Pool/VoyagerPool.cfg) | V11〜V13。2 候補、2 世代、2 要求、各個体 1 生成枠。予約、準備、縮退、圧迫、隔離、回収、異なる世代のイベント。予算 2 単位 | 2,144 |
| 同じ Pool で Budget を 1 に変更 | 2 候補が最後の 1 単位を奪い合う | 726 |

**検査が不具合を検出するか**を、隔離したコピーに意図的な変更を加えて確認した。

| 注入した誤り | 検出結果 |
|---|---|
| 取消応答だけで生成の追跡情報と実行枠を同時に消す | `NoEarlyRelease` が検出。予約 → 書き込み開始 → 取消 → 送信完了 → 取消応答 → 不正な返却 |
| 取消済み生成を後から成功扱いにする | `Safe` が検出 |
| 旧世代の終了通知で現在の個体を解放する | `NoStaleEvent` が検出 |
| 予算と同数を予約済みでももう一つ予約可能にする | 予算 1 で連続する二つの予約を `Safe` が検出 |

Lifecycle の `Reserved` は session open 待ちを含む。`Written` は送信完了後の取消発行までをまとめ、`SessionClosed` は未送信の予約返却や健全なセッションの利用権返却を含む。Pool の `Settle` は Lifecycle が返却を許した後の通知、`Reap` は実際の終了確認、予約 1 単位は均一な最大費用を抽象化したもの。実装ではこの対応を統合テストで照合する。

**未検査**　両モデルの合成、バイト単位の部分書き込み、同一個体内の複数生成、実メモリの可変費用、スケジューラの公平性、進行性、再起動後の管理世代、署名済み製品での FD 継承。モデル検査だけでこれらを合格にしない。

Voyager 直下での再検査手順。`TLA2TOOLS_JAR` は絶対パスを指定する。

```sh
(
  set -eu
  : "${TLA2TOOLS_JAR:?Set the absolute path to tla2tools.jar}"
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cp -R Verification/Lifecycle Verification/Pool "$work/"
  cd "$work"
  for model in Lifecycle Pool; do
    (cd "$model" && timeout 60 java -cp "$TLA2TOOLS_JAR" tlc2.TLC -workers 2 "Voyager$model")
  done
  cd Pool
  sed 's/Budget = 2/Budget = 1/' VoyagerPool.cfg > Single.cfg
  timeout 60 java -cp "$TLA2TOOLS_JAR" tlc2.TLC -workers 2 -config Single.cfg VoyagerPool
)
```

<a id="performance"></a>
## 性能の採用判定（V09）

比較は未実施。Mac Studio の有効な Worker 数も未確定。次の順序で決める。

| 判断 | 対照と候補 | 主指標 |
|---|---|---|
| Swift サーバーを採用できるか | 公式 Python サーバーと Voyager。同一の公式ワーカー 1、生成枠 1 | 最初の可視本文までの p95、完了までの p95、同時ピーク物理メモリ |
| 同時生成を増やすか | 1 個体 1 枠、1 個体複数枠、同じ総枠数の複数個体 | 同じ到着列での単位時間あたり正常完了数と対話の p95 |
| KV を保持するか | 無効、会話単位、共通入力あり。権限を変えた対照も含める | 実際の再利用数、入力処理時間、初回表示、保持費用 |
| ORION integration | Exercise the leased native backend with real input | Startup, tools, images, cancellation, measured cache hits |

1. **事前測定**　機種、メモリ、OS、バイナリ、量子化、入出力、DFlash 設定、監査設定、負荷を固定する。独立した対照の反復で測定のばらつきと資源の余力を求める。対象ごとに試行数、許容悪化幅、必要な改善幅、メモリ上限、無進捗・回収期限を記録してから比較を開始する。基準未定は判定保留とする。
2. **本測定**　同じ到着列で対照と候補を交互に単独実行する。新規プロセス、準備完了直後、同じ会話の続き、履歴編集、長文調査中の対話、飽和と取消を分ける。待機、入力処理、生成速度、可視本文の初回時刻、完了、枠解放、失敗率、物理メモリの時系列を取得し、中央値、p95、試行数を報告する。正しさの試験は分離する。
3. **合格規則**　機能、隔離、回収、資源上限を全て満たし、各遅延とメモリが事前の許容範囲内なら単体を採用可能とする。増設にはさらに処理量の改善が事前の最小改善幅を超えることを求める。KV は対象入力で実再利用が正、初回表示の改善が基準以上、権限違いで専用 KV の再利用ゼロが条件。同等なら少ない個体・小さい費用を優先する。

## 実装後に必要な統合検証

1. **V01–V03**　署名済みの子プロセスで排他ロックの継承、親の強制終了、モデル欠損、認可、準備用生成、公式テンプレートとの一致を検査する。実行中に外部 Python を呼び出さないことをプロセスと依存ライブラリから確認する。
2. **V04–V06**　[SwiftNIO 2.106.1](https://github.com/apple/swift-nio/releases/tag/2.106.1) の [NIOAsyncChannel](https://github.com/apple/swift-nio/blob/2.106.1/Sources/NIOCore/AsyncChannel/AsyncChannel.swift) を接続境界の候補とする。実ソケットで断片化、低速受信、切断、並行制御、ワーカー異常終了、旧応答を検査し、上の反例を回帰試験にする。
3. **V07–V08**　会話の交互送信、権限変更、履歴編集、取消後の再開をキャッシュ無効時と対照する。業務ツールの呼び出し、承認、結果の取り込み、破損と重複を検査する。公式版の _vendor/llm_server/serving_chat.py が制限する response_format と tool_choice は個別に適合性を評価する。
4. **V10** Test the same native adapter in the signed app and the CLI. Confirm lease ownership, tool authorization and image handling.
5. **V11–V13**　2 個体の一方だけを遅延・切断し、世代交替の前後で同じ操作 ID を返す。予約費用の異なる構成、起動中の圧迫、縮退と取消の競合、最後の子の終了前後を検査する。機種ごとに単体、同一個体内の並行生成、複数個体の順で計測し、合格した構成だけを許可する。

## V14 · Swift Distributed Actors の実装検証

macOS 27.2.1、Swift 6.4.3、SwiftNIO 2.106.1、swift-actor-system 0.3.0。SwiftPM の Debug ビルドで [ConnectionTests](Tests/VoyagerLinkTests/Connection/ConnectionTests.swift) を実行。ホストを別の XCTest プロセスに起動して Unix ソケットに接続し、応答に含めたホスト PID がクライアントと異なることを照合した。集約した試験は合格し、同じテストバイナリの別プロセス起動も 5 回連続で成功した。

| 入力・操作 | 実際の結果 |
|---|---|
| status → begin → next → next | 30,000 バイトの日本語本文が一致し、正常終端を受信 |
| next が保留中の別呼び出し | status に応答し、誤った鍵で型付き unauthorized、正しい鍵で取消、保留中の next が cancelled を受信 |
| 呼び出し中に相手が応答前に切断 | transportClosed で失敗。再接続・再送なし |
| 32 ビットの最大長、宣言長 40 に対して 1 バイトの本文で切断 | どちらも decodingFailed で拒否し、対応セッションを終了 |
| 同じ入力でスキーマ再生成 | ActorSchema.lock と Swift 生成物 3 ファイルのハッシュが一致 |

[接続モデル](Verification/Link/VoyagerLink.tla) と [設定](Verification/Link/VoyagerLink.cfg) は通常の Lifecycle 検査と同じ手順でファイル名を VoyagerLink に替えて実行。2 呼び出し・2 接続世代で 50 状態、未探索 0、違反 0。旧世代の応答を許した検証用コピーは Fresh 違反となった。これは接続単位の呼び出しの安全性だけを対象とする。

テスト用の [TestSession](Tests/VoyagerLinkTests/Connection/TestSession.swift) で通信とセッション終了を確認した。実モデルの生成、別 UID からの接続、持続負荷、外部アプリの署名済み起動、ORION との結合は検証範囲外。実機のワーカー直接起動試験はこの通信経路を通っていない。

## V15 · ORION からの管理サービス起動

2026-12-21、macOS、SwiftPM は Swift 6.4.3、署名付き ORION Debug は Apple Swift 6.4.4。V10 の推論移行は対象外。

| 検証対象 | 結果 |
|---|---|
| Verification/Managed の TLC | 2 クライアント、管理起動 47 状態・独立起動 59 状態。管理主体の一意性、登録と未登録の区別、最終解除、起動権の再取得可能性を検査。OS のロック、経過時間、通信自体はモデル外 |
| ConnectionTests、ManagedHostTests | 4 件成功。別プロセスの通信、先行する状態照会、重複登録、未登録ソケットと期限、最後の利用終了、異常パス、ワーカー不在時の生成拒否を確認 |
| 実行ファイル | 競合起動を拒否。強制終了後に残ったソケットから新世代で復旧。接続前に起動元が消えた場合は初期待機満了で終了。ソケットのシンボリックリンクは温存して拒否 |
| ORION scripts/test-voyager.py | 設定なしの隔離環境で GUI 2 個が同じ管理世代に接続。最初の GUI の通常終了後も続行。最後の GUI の強制終了で停止。独立起動時は GUI 終了後も同じ世代で応答。スケジュール処理は起動対象外 |
| 起動競合、切断、無応答 | 起動ロックを 1.5 秒保持して解放した後に接続。独立サービスを強制終了した後、GUI は別の世代に自動接続。応答を返さないソケットでは status がプロセス起動から 10.59 秒で statusExpired を返し、終了コードは 1 |
| 手動復旧 | 隔離環境でソケットの位置に通常ファイルを置き、接続が拒否されることを確認。検証用ファイルを除去して診断の「再接続」を押すと接続済みに変わり、世代とワーカー数が表示された。連続失敗時の再接続制限と終了時のキャンセルは接続先を差し替えて確認 |
| Swift API と Actor 登録 | actor-system 0.3.0 で再生成したロックと Swift 3 ファイルが一致。明示的な Registration を使う通信を ConnectionTests で実行し、Voyager の deslop 検査で違反 0 件 |
| 通常の GUI | 設定の診断に表示された世代と CLI の状態応答、ビルド識別子とアプリのソース指紋が一致。推論 Worker は 0 |

## 単体版のテキスト推論

M4 Max 36 GiB、macOS 27、SwiftPM Debug。Pythonのサーバーを介さず
`voyager chat → Unix socket → Service → Pool → native worker` を実行した。

| 対象 | 観測 |
|---|---|
| V01 | 親と子の同一lockを確認。子を一時停止して親を強制終了した後も次の起動は75で終了。子の終了後に再取得できた |
| V02–03 | 破損バイナリを拒否。Jinjaの単発・複数ターンの出力とSwiftのUTF-8ダイジェストが一致。署名検査、起動フレーム、DFlash2の診断、試験生成とcloseを通してから1台を公開 |
| V04–06 | 別プロセスから「確認完了」と「東京」を取得。生成中に状態照会が通り、別の生成はoverloaded。切断後の再生成で「再開」。NativeTestsで明示取消後の同じワーカーから「確認完了」を取得 |
| 容量 | 初回のXcodeビルド直後は容量判定で0台。負荷低下後に判定を変更せずMetalテストが通った |
| 限界 | 開発機での単体試験。配布物、未使用のMac、持続性能、全トークンの互換性、複数個体の自動増減、ORIONの推論移行は未検証 |

Metal試験では使用中の管理サービスを停止してから、SwiftPM版のディレクトリで次を実行する。
環境変数を設定しない場合は実機試験をスキップする。

```sh
TEST_RUNNER_VOYAGER_NATIVE="$PWD/.build/muse-0.1.0rc7" timeout 420 xcodebuild test \
    -scheme Voyager-Package -destination 'platform=macOS,arch=arm64' \
    -parallel-testing-enabled NO -only-testing:VoyagerMuseTests/NativeTests
```

## Signed Debug integration · 2026-12-21

The earlier text-only runs above describe the previous profile. The signed ORION Debug app now uses Glimmer 1.5 30B Metal INT4 text-vision with DFlash-2, one active session, a 16,384-token context and four prefix entries.

| Check | Observed result on the 36 GiB M4 Max |
|---|---|
| VoyagerIntegrationTests via the bundled service | After an intervening analysis, the original chat answered 6527 and reused 41 of 185 prompt tokens. An identical prompt in another chat reused zero. The edited prompt answered 7431. |
| Same signed service | A generated file call read a random value from a temporary workspace. A structured reply decoded to the requested count. The JPEG was identified as blue with no cached image tokens. |
| NativeTests on Metal | Cancellation followed by another generation succeeded. |
| Bounds | These runs establish functional behavior under available memory. A separate GUI run lost the worker after operation discovery. The service returned an interruption and the turn remained incomplete. The cause was not recorded by the helper. |

## Request failure isolation · 2026-12-22

SwiftPM Debug, Swift 6.4.3. DriverTests runs the real Driver and Pool against an in-memory Worker. It does not start the native process or use Metal.

| Contract | Evidence |
|---|---|
| Refused request, context overflow, malformed response | Only that request fails. One worker stays available and answers the next request in managed and standalone mode |
| Refused cancellation | The slot returns only after the generation terminal |
| Unknown operation | The worker is withdrawn |
| Worker loss | Managed mode replaces it once per completed request. Standalone mode stays offline |
| Shutdown during verification | Verification stops at the next check. A file larger than one chunk stops before its second chunk |
| Literal markers | `<|` and a trailing `<` survive every fragmentation boundary. Misplaced control markers are rejected |
| Image limit | Eight images are admitted and nine rejected. The limit comes from disassembling `prepare_muse_glimmer_prompt` in the pinned worker. The one-image branch belongs to `.ptn` models |
| Local date | One instant yields different dates in UTC and Asia/Tokyo |

### Metal follow-up · 2026-12-22

Xcode 27.3 Debug, arm64, revision `bb486b5`, pinned Muse worker 0.1.0rc7, Metal INT4 text-vision and DFlash-2. The installed application released its service lock before the run. The native cancellation test and two one-off integration probes ran under XCTest. The probes used an isolated source checkout with unchanged production code.

| Exercise | Observation |
|---|---|
| Send a truncated JPEG through the pool and real child | The native error had `request_id`, `error` and `code=invalid_argument`. The request returned `interrupted`. The same supervisor kept one slot, dropped the child and launched another child on demand. |
| Follow the failure with eight blue JPEG segments | The same client received a complete answer of “Blue” with 549 prompt tokens. A separate nine-image request failed admission with `invalidRequest("input")`. |
| Release the last managed lease during model verification | The open model descriptor showed 20,971,520 of 17,942,371,072 bytes read. The host returned in about 10 ms and removed its socket. This is one observation, not a latency guarantee. |
| Reacquire the lock immediately after shutdown | `NativeTests.testNativeCancellationAndReuse` qualified the native worker, cancelled a streaming generation and received the exact expected reply on the next request. |

The initial shutdown probe could not observe a file offset through `lsof`. The repeat checked the model device, inode and current offset directly before releasing the lease.

### V16 · LFM3 DFlash2 on M4 Max · 2026-12-24

Debug, arm64, 36 GiB. Prepared both profiles with `Scripts/prepare-lfm3.sh`.
The worker links llama.cpp at `7b923e60af99239b876f33c192b736623ab573cf`.
The single-worker Pool configuration passed TLC (124 states). This covers the
existing slot model. Metal behavior was checked separately.

| Boundary | Exercise and observation |
|---|---|
| Preparation and startup | A truncated worker with the original receipt failed integrity checking. Each real worker proposed and accepted draft tokens before registration, including after cancellation. |
| Text and vision | Both CLI profiles answered a Japanese capital question with 東京. Identical image questions with red and blue JPEGs returned Red and Blue respectively. A Muse request against either server failed with a model mismatch. |
| Limits and isolation | Both Metal profiles streamed text, cancelled, requalified and returned a one-token length limit. An oversized input was refused and the next request completed. |
| Regression | Xcode ran 5 LFM and 23 Muse tests including both native suites without failures. In a combined Xcode run the nested listener in ConnectionTests missed its startup deadline. The same Xcode test bundle passed all 4 link tests with xcrun xctest, as did SwiftPM. |

Reproduce with both runtimes prepared and the service lock free. Set `runtime` and
`muse` to the respective LFM and Muse worker directories.

```sh
timeout 600 env -u TOOLCHAINS TEST_RUNNER_VOYAGER_LFM3="$runtime" TEST_RUNNER_VOYAGER_NATIVE="$muse" \
  xcodebuild test -scheme Voyager-Package -destination 'platform=macOS,arch=arm64' \
  -parallel-testing-enabled NO -only-testing:VoyagerLFMTests -only-testing:VoyagerMuseTests
timeout 180 swift test --filter VoyagerLinkTests
```

The draft counters verify use of chain speculation. They do not establish a speedup or
equivalence to the M5 tree implementation.

### V17 · Shared image messages · 2026-12-24

M4 Max, 36 GiB, Debug. V16's text-only Liquid profile has been retired.
The same Swift request failed on the old Muse adapter with `invalidRequest("input")`
and passed on both adapters after the change. TLC found no violations in the
unchanged single-slot Pool model (124 distinct states).

| Path | Observation |
|---|---|
| Common Swift request | The real Metal workers returned Red and Blue for two different 224 × 224 JPEGs with identical text. Each returned a normal completion. A malformed JPEG failed before the successful requests. |
| CLI via the local socket | Both workers recognized the colors, identified a green triangle as a triangle in Japanese and then answered Tokyo to a text-only question. Tested explicit and default Muse, and both Liquid chat flags. |
| Template and admission | Verified image placement after history and before the last question, maximum attachment count, malformed data and excessive byte count. |
| Preformatted Muse | The unchanged token API rejected nine images. Eight blue JPEGs produced Blue with 549 prompt tokens, zero reused and no truncation. |
| Setup | Both Liquid preparation flags selected the same binary, VL target, projector and draft. The README Swift example compiled and described the blue JPEG. |

Use the prepared runtime paths from the README and release the service lock.
The first combined run encountered Muse's memory admission limit after compilation.
The test binaries were run serially after memory pressure subsided, with the
production admission limits unchanged. For future model additions, extend the
adapter list in `Tests/VoyagerVisionTests/ImageTests.swift` and run the real Metal
suite with both worker directories set. A skipped test does not qualify a model.

```sh
timeout 600 env -u TOOLCHAINS TEST_RUNNER_VOYAGER_LFM3="$runtime" TEST_RUNNER_VOYAGER_NATIVE="$muse" \
  xcodebuild test -scheme Voyager-Package -destination 'platform=macOS,arch=arm64' \
  -parallel-testing-enabled NO -only-testing:VoyagerVisionTests \
  -only-testing:VoyagerLFMTests -only-testing:VoyagerMuseTests
timeout 180 swift test --filter VoyagerLinkTests
```

Final results on M4 Max: 3 shared vision tests, 23 Muse tests, 5 LFM tests and 4 link tests passed. No tests were skipped.

## V18–V19 · Typed requests, image admission and compatibility

On Apple M4 Max, build the three model suites with the V17 Xcode command above.
Use the same derived data path for build-for-testing and test-without-building.
Keep the native directories set for both invocations. Run the link suite separately
with SwiftPM for its cross-process test host.

| Scope | Evidence |
|---|---|
| Shared vision | 7 passed. Both Metal adapters answer red for a 4,096 × 4,096 JPEG, blue for the left side of an EXIF 3 red-left/blue-right JPEG, and blue after a cut scan is refused at begin. A later question about an earlier image also returns blue. |
| Muse | 21 passed, including cancellation and recovery, token tools through the leased endpoint, parser and worker lifecycle. Image binding and the eight-image boundary now run in the shared suite with real JPEG data. |
| LFM | 5 passed, including the native Metal profile, corrupt runtime and input restrictions. |
| Link | 4 passed, including cross-process capability discovery, attachment index zero, cancellation and disconnect. |
| Pool model | TLC explored 124 distinct states for the existing single-slot, two-request model without violations. This checks admission and ownership, not image contents. |

No tests skipped. Also compare the CLI from de1b687 with the updated server and
the updated CLI with a de1b687 LFM server. The original status has no capabilities.
Legacy final-turn blue JPEG requests return blue in both directions. Both new
servers reject a 629-byte input truncated 18 bytes after the start-of-scan marker
and terminated with EOI, before processing the next legitimate request.

## V20 · Shared worker supervision

Apple M4 Max, 36 GiB, Debug, 2026-12-24. Repeat the V18–V19 Xcode run with
`-only-testing:VoyagerRuntimeTests` added to both actions. The four suites cover
the supervisor, its two production adapters and their shared vision path.
All 37 tests passed with no skips. Public messages and socket transport are unchanged.

| Suite | Evidence |
|---|---|
| VoyagerVisionTests (8) | Both Metal workers recognized large and rotated JPEGs and recovered after refusal. WorkerLossTests killed only a matching direct child after its first text event. Both requests ended with interruption and both PIDs disappeared. Managed Muse withdrew capacity, qualified a different PID, forgot the old request and answered a new one. Standalone LFM reported unavailable. |
| VoyagerMuseTests (21) | Real managed cancellation followed by a complete reply. Scripted deadlines, refusals, malformed frames and stop during verification exercise the same supervisor. |
| VoyagerLFMTests (5) | Real cancellation and fresh qualification, then length limit, context refusal and a correct answer to the capital of Japan. The DFlash2 probe accepted 17 of 45 draft tokens before and after cancellation. |
| VoyagerRuntimeTests (3) | Scripted lifecycle traces check teardown order, failed qualification, no replay and the replacement budget. A late cancellation discards a private session and keeps an already drained stateless worker. |

TLC checked WorkerReplacement with both configurations, reaching 18 managed
and 9 standalone states without violations. The model covers ordering and
bounded replacement. Process termination and inference were checked separately
on hardware. The forced-loss test uses the real exclusive endpoint lock.

## V21–V22 · Host trust, prefix isolation and capacity

Apple M4 Max, 36 GiB, Debug, 2026-12-24. Use the V20 four-suite Xcode
selection with parallel testing disabled. Set `TEST_RUNNER_VOYAGER_SIGNED_NATIVE`
to a re-signed runtime directory and supply the independently configured
`TEST_RUNNER_VOYAGER_SIGNED_TEAM` and `TEST_RUNNER_VOYAGER_SIGNED_ID` for
NativePrefixTests. The vision suite uses the original distribution. Use
`timeout 120 swift test -j 3 --filter VoyagerLinkTests` for the transport
suite because its cross-process fixture needs the SwiftPM test host.

| Contract | Observation |
|---|---|
| V21 identity | A re-signed worker failed distribution verification and both mismatched identity checks. The configured identity ran real Metal inference through a leased socket. |
| V21 intent | Explicit warmup returned usage for one private token, no text, no tool call and no truncation. Missing capability, mixed intent and unsupported LFM prefill were rejected. |
| V22 isolation | Muse returned blue then red for the edited input in a conversation named `startup`. Native reused-token counts were 544 after warmup, 550 after the edit and 0 in another conversation. Session tests also covered changed permissions, closed leases, empty IDs and images. LFM remains stateless. |
| V22 budget | Injected capacity checks rejected a second booking and rolled back a failed check. A compatible turn stayed on the same worker. A denied private restart sent nothing and the next explicit request succeeded. This tests a single slot, without exhausting physical memory. |
| Models | TLC explored 99 distinct states in VoyagerCache and 726 in VoyagerPool with the single-budget configuration above. No violations. These models check logical reuse and ownership. They do not measure Metal allocations. |

The first run reported an unlocalized `invalid` during image recognition.
A focused rerun passed. Per-model diagnostics on a later run identified
`unavailable` during the third Muse image. Wired plus compressed pages fell
from 729,032 to 720,011 within the following second, below the 720,896-page
ceiling. Qualification also rejected a launch under pressure. Preserve the
21 GiB plus 4 GiB guard and reobserve transient pressure before spawn.
CapacityTests exercise eventual admission, persistent denial, cancellation
and subsequent booking. The original unlocalized error could not be
attributed conclusively. No JPEG validation or result assertion was relaxed.

A separate lease test observed a socket before chmod. Publish the listener
only after setting mode 0600. VoyagerLinkTests exercise both the actual
listener and refusal of a symlink at the staging path. TLC checked Managed
(47 states) and Standalone (59 states) without violations. OS publication
and file modes require the native tests.

Final integrated run after both corrections: 44 Xcode tests (8 vision,
8 Runtime, 23 Muse, 5 LFM) and 5 SwiftPM Link tests passed, no skips.
These cover both changed adapters, their shared supervisor and transport.
Both real workers handled images and cancellation and were separately
interrupted during streaming. The signed Muse path repeated the cache
counts above. One earlier prefix run ended with a transport cancellation
under pressure. Its cause could not be isolated independently.

For bidirectional compatibility, run the CLI from 1a10ec6 against the new
server, then reverse client and server, with the same LFM3-VL-2B runtime.
Both pairs reported one ready worker and answered Tokyo in Japanese.
This checks normal v1 chat and status. Extended prefix preparation needs
an advertising peer. No application upgrade or multi-worker load test
was performed.
