# Voyager（ボイジャー）の要求仕様

設計案 0.3 · 2026-12-21 · Apple Silicon / macOS　[設計](DESIGN.md) ・ [検証記録](VERIFICATION.md)

## 目的

同じ Mac の複数のクライアントへローカル推論を提供する。ユーザーごとに一つの管理主体が、実測に基づいて 0〜N 個の Worker を制御する。対話の待ち時間、全体の処理量、メモリ余力を両立し、端末ごとの固定台数を利用者に選ばせない。アプリが会話履歴と業務権限を持ち、Voyager は計算を引き受ける。

- **Worker** は一つのバックエンド実行個体。初期実装は Meta のネイティブ子プロセス一つに対応し、一つのモデル構成を保持する。
- **生成枠** は Worker 内で同時に受理できる生成数。Worker 数、生成枠数、保持できるセッション数を別々に管理する。
- **N** は検証済み構成と現在の資源の両方が許す上限。上限まで常に起動する義務はない。0 は起動前、資源不足、障害、縮退時にも管理機能を利用できることを意味する。

## 対象と段階

Swift クライアントの標準接続は Swift Distributed Actors とする。通信ライブラリを先に実装し、実際の推論サービスとホストアプリの接続は以下の段階で進める。

1. 単体の `voyager serve`、`status`、`chat` と内部クライアント。取得済みの Muse Glimmer 1.5 30B Metal INT4 text、DFlash-2、テキスト生成、逐次出力、取消、明示停止を対象にする。Swift 6.4、SwiftNIO 2.106.1 を検証基準とする。初期実機は M4 Max 36 GiB。管理機構は初版から可変台数に対応し、実機で適合した構成だけを選択する。
2. 同一 Worker での複数生成と複数 Worker を比較し、合格した構成を追加する。会話 KV、共通入力の先読み、ツール、モデル取得、公開 SDK は各試験を通した単位で有効にする。単一モデルの複製と異なるモデルの同時常駐は別の検証対象とする。
3. ホストアプリの管理接続は V15、推論の移行は V10 に従う。別 Mac への委譲は将来の拡張で、初版はネットワーク待受・自動転送を行わない。音声合成、埋め込み生成、複数 GPU へのモデル分割は対象外。

## 受け入れ条件

| ID | 保証 | 不合格を判定できる試験 |
|---|---|---|
| V01 | 同じユーザーの管理主体は高々一つ。起動予約を持つ Worker だけが存在し、同じ枠の新旧世代は重ならない | 二重起動、異なる起動ディレクトリ、親の強制終了、最後の子の終了前後で起動権を照合する。意図した複数起動は許す |
| V02 | 署名と完全性を照合したモデルとバックエンドで、取得後は Python 環境とネット接続を必要としない | クリーンな Mac でオフライン生成。ファイル欠損、破損、機能不一致で当該 Worker を利用可能にしない |
| V03 | 接続元、モデル、機能、入力と出力の予算を検査する | 不正入力、未対応パラメータ、文脈超過、権限違いが生成に届かない。無断で別モデルを使わない |
| V04 | 各要求の確定結果は高々一つ。確定と配送を区別する | 一括・逐次の本文一致、切断、長さ上限、不正フレームと子の停止を検査。未完了の出力で成功やツール実行を発生させない |
| V05 | 取消確定後は成功に戻らない。未送信の生成はローカルで撤回し、送信開始後は回収条件を満たすまで枠を返さない | 受付前後、予約、セッション準備、書き込み中、生成中、最終出力で競合させる。取消応答と生成終端を逆順・欠落・重複にし、次の要求への影響を調べる |
| V06 | 遅い受信者や長文生成でも制御が進む。各待機領域は有界で、実行可能な背景要求に順番が回る | 生成接続の飽和、読み止め、連続する対話、空きのない特定モデルでも、状態取得・取消と他の実行可能な要求が進む。停止処理も有界 |
| V07 | 履歴はクライアントが所有。KV は権限と入力が一致する範囲でだけ再利用する | 会話交替、履歴編集、権限変更、Worker 交替、取消を試し、無効時と内容を比較。再利用時は実際のトークン数を確認 |
| V08 | ツール承認、実行、業務更新はクライアントの責務 | 未登録、引数不正、重複、取消、途中切断で副作用ゼロ。正常時は対応する ID の結果を次の依頼へ渡す |
| V09 | 性能の採否条件を測定前に定める | [比較手順](VERIFICATION.md#performance) で単体版と拡張構成の合否を個別に判定。品質・隔離・資源上限の違反を速度で相殺しない |
| V10 | The host uses the leased Muse backend for chat, images and tools | 承認、必須ツール、構造化出力、画像、履歴、圧縮、録音中の操作、取消、共通入力の先読みを Debug 版で通し、署名済み配布版も確認 |
| V11 | メモリと起動枠は起動前にまとめて予約する。起動途中・縮退中・回収待ちも計上する | 最後の空きを二要求で争う。起動失敗、圧迫、二重終了通知、予算縮小時に過剰予約、二重解放、実行中の強制追い出しがない |
| V12 | 一要求の実行先は高々一つ。障害は当該 Worker と依頼に閉じる | 2 Worker で同じ内部 ID を使い、一方を停止・再起動。旧応答を注入し、他方の結果・セッション・容量が保たれ、送信済み要求が再送されない |
| V13 | Worker の増減は管理主体だけが決定し、根拠と実効状態を観測できる | 0 → 1 → 複数 → 1 → 0、準備中の停止、連続故障を試す。縮退対象への新規割当、起動の無限反復、内容や秘密値のログ出力がない |
| V14 | Swift クライアントは別プロセスの distributed actor を Unix domain socket 上で呼び出す。接続を越えて応答を混ぜず、途中切断を成功にせず、自動再送しない | 別プロセスで状態照会、逐次受信、取消、型付きエラーと切断を検査する。HTTP を経由しない |
| V15 | ホストアプリの GUI 起動で管理サービスへ接続する。同じ利用者の管理主体は一つ。起動直後は Worker 0 で実際の状態を返し、生成要求は unavailable とする | 同時起動、状態照会の先行、初回登録の期限、最終登録解除、起動権の再取得、切断後の再接続、強制終了、既存の独立サービス、古いソケット、異常なパス、実アプリからの状態照会を検査する |

## V14 / V15 management contract

The module owns the Swift namespace. Use VoyagerActors.Service, VoyagerLink.Connection, Host, Endpoint and ManagedClient. Install generated registration explicitly per connection. Regenerate the schema and test both peers together. Unsupported peers must fail without dispatching generation.

A verified GUI connection acquires one lease via acquireLease. Only a lease keeps managed mode alive. Read-only status and unregistered sockets must neither end startup nor delay final shutdown. Reject duplicate releases and late registrations. Bound both the first lease wait and each unregistered channel to ten seconds. Bound CLI status, including connection and reply, to ten seconds. An independently run service stays available.

Within one ten-second startup budget, recheck ownership after transient lock contention. On loss of an established lease, the host makes one automatic recovery attempt per outage. Expose manual retry after failure. Stop on cancellation, never replay inference and never count a process without a validated lease reply. Exercise two clients, idle sockets, status before registration, contention, stalled replies, crash recovery and cancellation.

## Managed and standalone Muse inference (V01–06, V14)

The SwiftPM CLI opts into the pinned, local backend with `serve --muse <native-directory>`.
The GUI helper hosts the same backend. Plain CLI serve remains management-only.
Accept only the verified Glimmer 1.5 30B text-vision profile, a leased connection and one
outstanding request per connection. Reject excess demand immediately. The initial
hardware profile admits at most one worker and one generation. Additional workers
require independent qualification. Report zero until a private generation and close succeed.

Verify the official text template by digest, fragmented recipient boundaries,
overload, cancellation during open and generation, session isolation, malformed
output, worker loss, a subsequent clean request and a real offline CLI round trip.
The standalone process owns the worker until exit. A failed worker stays offline.

## Conversation reuse (V07, V10)

The host sends the entire templated input, scoped by conversation and execution permissions.
Reuse one active session only for that scope on its originating lease. The native worker
compares actual prompt tokens, including edits. A new owner, image boundary, cancellation
or incomplete output fences all private checkpoints before subsequent use. Report actual
reused tokens. Test continuation, edited input, isolation, cancellation and image changes.
Accept only declared tool recipients and complete calls. The host validates arguments and owns
approval and execution. Never expose private channels or replay calls after disconnection.

## Managed worker loss

Only the managed helper may replace a previously qualified native worker that exits or misses a native I/O deadline. Retire its slot and terminate its assignment before reaping it. Validate the replacement with a fresh private probe before publishing capacity. Allow one replacement until a real request completes. Shutdown, failed qualification and repeated loss stop the loop. No driver resubmits a job. Standalone mode remains fail-closed.

During qualification or replacement a live managed backend reports zero slots. Once supervision has terminated it reports unavailable instead of continuing to advertise a pending startup. The GUI observes changes over its existing lease and offers a manual restart after terminal failure. Diagnostics may log the failure category and stage, never prompts or output.

A lease may warm the public prefix using one sampling token with no tools, images or forced recipient. Consume this token privately even on a normal stop. Require valid usage and a native stop or length terminal. No prefill counts as a user answer or renews a replacement. A rejected model response interrupts only its assignment and invalidates its private cache. It must not terminate the service.

## Request failure isolation (V03, V04, V06, V12)

A native error naming the active request fails only that request in managed and standalone mode. Report context overflow as an invalid request and other refusals as interrupted. Retire the native session before the next request. A refused cancellation still waits for the generation terminal. An error without a known operation is a protocol violation and isolates the worker. Reject more than eight images at admission, matching the pinned `.pte` worker.

Only complete known control markers delimit messages. Preserve any other text, including `<|` and a trailing `<`, in its own channel. Reject a known control marker in an invalid position.

Stopping the service interrupts asset verification at the next 4 MiB chunk, so ownership does not wait for the whole model to be hashed. Standalone prompts use the current date in the local time zone, as the official template does.

## Package boundary

SwiftPM builds the standalone voyager command. Its serve, status, explicit Muse directory and chat operations use the public libraries. A host application supplies its own signed entry point and native resource directory through VoyagerMuse.Server. Consumers pin this repository by revision and must not compile CLI sources from a dependency checkout. Verify standalone status, invalid command rejection and client lifetime.

Worker diagnostics must distinguish native refusal, invalid recipient framing, invalid tool envelopes and output delivery failure using fixed categories and the local operation number. Never log native messages, model output or client identifiers. DriverTests and TextTests verify isolation and classification.

## V16 · LFM3-VL-2B with DFlash2

Both `--lfm3` and `--lfm3-vl` select only LFM3-VL-2B during preparation, service
startup and chat. Retire the text-only profile. Reject the former model ID without
rerouting its requests. Keep the existing Muse default and wire schema.
V01–06, V08, V12 and V14 apply. Require verified source, local signed worker and
pinned GGUF digests for the QAD Q4_0 target, Q4_0 DFlash2 draft and F16 projector.
Require a vision-capable Metal context and accepted draft tokens before advertising a slot.
Use llama.cpp chain verification and the embedded template with thinking disabled.
Accept an optional system instruction and alternating user/assistant turns ending
in user. Reject raw tokens, tools, recipients and context overflow. No cross-request KV reuse.
Verify prompt streaming, length limits, cancellation with recovery, input isolation,
integrity failures and model mismatch. Tree performance parity is outside this profile.

## V17 · Common image recognition

Every supported model must accept the same GenerationRequest with a valid transcript
and a single base64 JPEG in images. Default to the final user turn. No client rendering,
tokens, explicit recipient or conversation ID is required. Preserve text-only messages,
the Muse pretokenized interface with up to eight images, and existing terminal semantics.
Enforce the same image envelope before admission (3 MiB decoded, up to 8,192 pixels
per dimension and 16,777,216 pixels total). Reject bad format and excess attachments
without dispatch. Never silently omit an image or reuse a previous image.

Both CLI selectors and default chat must accept --image JPEG. Model admission requires
a real Metal test using identical text with two different images, correct distinct
answers, and normal completion for both. Verify refusal, recovery, and text-only
regressions. Model capability declarations alone do not qualify a model.

## V18 · Typed requests and capability discovery

Keep the v1 Service methods, request initializer, message cases, terminal events and
field IDs. Add optional fields using the compatible actor schema evolution rules.
A client may submit chat turns containing text and one JPEG on any user turn.
Legacy messages + images bind to the final question. A historical attachment must
fail before submission to a peer that does not advertise placement support.
The separate Muse token facade requires a conversation, tokens and a token budget.
The legacy wire DTO continues to carry tokens and tool routing for existing clients.

Status and lease acquisition report the configured model, context, output and media
limits and advanced input capabilities independently of ready capacity. A legacy or
management-only status without metadata means unknown. A client cannot switch the
running backend by changing the requested model.

## V19 · Image admission

Validate JPEG dimensions and byte limits before decoding, and check complete scan
data before worker assignment. Reject damaged inputs with invalidRequest("image").
Use the displayed orientation, including reflections. Preserve aspect ratio within
the backend's inference budget. Apply this to legacy, typed and token attachments.
Keep up to eight token-bound images and their order. Preparation is synchronous,
request-local and ends before pool assignment. Never retry a generation.
Verify both Metal adapters on 4096-square inputs, cut scans with intact end markers,
EXIF rotations, a subsequent healthy request and existing message behavior.
Check legacy client interoperability and the published limits over the local socket.

## V20 · Shared worker supervision

Both shipping adapters use one Runtime supervisor per backend under the borrowed
host lock. Runtime owns the thread, stop signal, verification/launch sequence,
qualification gate, slot and assignment loop, settlement, retirement, reaping and
replacement policy. A driver owns native operations, verification rules, protocol
checks, native session handles and cancellation mechanics. V22 governs session isolation. It never owns
a Pool or retries an assignment. Worker lifecycle transitions remain internal.
V21 extends the wire schema only for explicit prefix preparation.

* Verify and probe before publishing capacity. Withdraw before teardown on loss
  or cancellation requiring a new worker. Reap before another launch or host return.
* A request refusal leaves the slot usable. A private cache reset may discard
  the child while preserving the qualified slot, with a new handshake before use.
  A cancelled LFM decode requires fresh verification and probe. This planned
  recycle consumes no fault allowance. A cancelled user never receives success.
* Only an exit or deadline during qualified service allows managed replacement.
  Permit one until a real, successfully settled response renews it. Never renew
  on prefill, probe, refusal, cancellation or incomplete delivery. Stop on
  qualification failure, protocol fault, shutdown, standalone loss or exhaustion.
  Preserve terminal status behavior for existing clients.
* Exercise both Metal workers under the host lock, including cancellation,
  subsequent requests, images and shutdown. Check the loss policy, lifecycle
  order, and absence of replay with deterministic failures and real processes.

## V21 · Independent host and prefix operation

The original Muse server API accepts the pinned distribution. A host that
re-signs the executable must explicitly supply its Team ID and signing identifier.
Verify the Apple anchor and both identifiers, independent of the executable path.
Preserve model and library digests under either policy. Use library diagnostics.
The caller owns directory selection and download. Never infer trust from location.

Add optional prefix intent and capability fields to the v1 schema. The Muse
client checks the peer before submitting a private one-token sample. Require
tokens only, no conversation, tools, recipient or media. Reject on unsupported
profiles and legacy servers. Return usage without text. Never infer intent from
a conversation name. Existing chat and token calls keep their API and wire IDs.
Hosts using implicit warmup must migrate to the explicit operation when upgrading.

## V22 · Session isolation and capacity

Use the qualified single-worker profile under the host lock. Runtime owns
session eligibility and one exclusive capacity reservation before every launch,
including private resets. Check the current Metal and physical limits with the
backend's cost (21 GiB Muse or 4 GiB LFM) and 4 GiB headroom. Hold until reap,
release on failed launch, reject competing reservations. Do not charge a live
worker twice or evict a running generation on reduced headroom. A denied private
relaunch must fail the assignment without sending it. Preserve V20 loss bounds.

A completed text session belongs to its live lease, exact conversation and
tool permissions. A warm prefix belongs to its lease only until first use.
Do not promote private history to a prefix. Isolate images, cancellation,
refusal, partial replies and disconnect. Stateless adapters never claim KV.
Check real cached token counts, cold boundaries, cancellation and image
recognition on both adapters where applicable. Keep native matching in the child.

### V22 admission under transient pressure

A just-reaped process may remain charged to host memory. Reobserve only
transient physical pressure for up to ten seconds on the supervisor thread
before launch. Keep the exclusive claim while waiting. Check stop and
assignment cancellation on each observation, at most 100 ms apart plus
measurement and scheduling time. Fail immediately on unsupported GPU,
impossible physical budget, failed measurement or contention. Persistent
pressure fails closed. No submission occurs while waiting. Test recovery,
expiry, cancellation, release and absence of replay.

### V14/V21 socket publication

A new client checking prefix capabilities during startup must observe either
an absent endpoint or the owner-only listener. Preserve rejection of unsafe
paths. Publish atomically under the existing exclusive host lock after setting
mode 0600. Refuse unexpected staging entries. Test actual connection, lease
acquisition, unsafe path handling and cleanup.

## V23 · Managed LFM service

Expose the vision profile to a leased host while keeping standalone behavior.
Publish zero capacity until the three pinned assets exist. Verify before
qualification. Reuse the managed replacement and shutdown rules in V20.
Allow building a worker alone without fetching weights. Check real managed
lease acquisition, generation and shutdown, plus standalone Metal regression.
