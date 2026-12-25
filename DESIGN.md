# Voyager のシステム設計

設計案 0.3　[要求と合格条件](SPEC.md) ・ [実験と検証範囲](VERIFICATION.md)

## 現在の実装（V14〜V22）

```mermaid
flowchart LR
  G[Host application] --> C[VoyagerLink.ManagedClient]
  C -->|acquireLease| A[VoyagerActors.Service]
  P[voyager status] -->|status| A
  A --> M[ManagementSession]
  M -->|登録| L[ManagedLifetime]
  H[VoyagerLink.Host] -->|受付・切断| L
  G -->|推論| C
  T[voyager chat] --> A
  M -->|推論| B[Pool]
  B --> S[WorkerSupervisor]
  S --> R[WorkerCapacity]
  S --> F[SessionScope]
  S --> D[Muse Driver]
  S --> V[LFM Driver]
  D --> N[Muse Metal worker]
  V --> W[LFM Metal worker]
```

起動・接続は末尾の管理接続契約を参照。単体版の serve --muse と chat は末尾の実装範囲を参照。複数ワーカーの自動配置、HTTP、KV共有は将来の設計。

## 1. 一つの管理主体と 0〜N 個の Worker

以下の複数個体に関する記述は拡張設計。現在の実行条件は V20〜V22 の単一個体構成を参照。

クライアントはモデル名と必要な機能を指定する。どの Worker を起動し、どこで計算するかは Voyager が決める。ある機種で同時実行が一件しか許されなくても、同じ API と管理機構を使う。

```mermaid
flowchart TB
  C["CLI / Host"] -->|"VoyagerLink · Unix socket"| API["SwiftNIO · Distributed Actors"]
  subgraph Service["voyager serve · 1 user / 1 process"]
    API --> R["Runtime actor · 要求の確定と割当"]
    R <--> S["Scheduler · 次の要求と候補を選ぶ"]
    R <--> K["Session Manager · 会話と KV の所在"]
    R <--> B["Resource Manager · 予算と予約"]
    R <--> W["Worker Manager · 起動・縮退・回収"]
    W --> A["Backend driver × Worker"]
    R -->|"生成・取消"| A
    A -->|"世代付きイベント"| R
    R --> M["Metrics · 実測と状態照会"]
  end
  A <-->|"専用パイプ"| P["Worker A · 重みと KV"]
  A <-->|"専用パイプ"| Q["Worker B … N · 重みと KV"]
  P & Q --> G["共通の Metal GPU / 統合メモリ"]
```

**管理の単位**はユーザー、**障害の単位**は Worker、**実行の単位**は生成枠。Worker はローカルの推論処理に集中する。他の Worker、優先度、アプリのプロジェクト、ツール認証情報を知らない。共通 GPU で計算するため、プロセスを増やすと処理量が増えるとは仮定しない。

## 2. 実装境界と所有者

実装済みのターゲットは VoyagerActors、VoyagerLink、VoyagerRuntime、VoyagerMuse、VoyagerCLI（実行製品 voyager）。管理待受は VoyagerLink.Management、推論の結線は VoyagerMuse.Server が担当する。下図の VoyagerClient、VoyagerServer と、Runtime・Muse の細分化は将来の計画。

```text
Sources/
├── VoyagerActors/    Messages/  Service/  Generated/
├── VoyagerLink/      Connection/  Transport/  Management/
├── VoyagerClient/    Connection/  ChatStream/  Control/
├── VoyagerRuntime/   Admission/  Scheduler/  Sessions/  Resources/
│                     Workers/  Backend/  Metrics/
├── VoyagerMuse/      Manifest/  Template/  Process/  Wire/  OutputParser/
├── VoyagerServer/    Listener/  ActorHost/  Lifecycle/
└── VoyagerCLI/       Command.swift
```

- VoyagerActors がメッセージ、アプリケーションエラー、公開 actor と InferenceSession 契約を定義する。VoyagerLink は VoyagerActors と SwiftNIO を使う。今後の Client は Link を利用し、Server は Link と Runtime をセッション実装で接続する。Runtime はソケット、Distributed ランタイム、HTTP の型に依存しない。Muse は Runtime のバックエンド契約に適合し、CLI が結線する。
- Runtime の一つの actor に下表の状態を置く。各担当を独立した可変台帳を持つ並行サービスに分割しない。予約・解放と世代確認は同じ actor の一回の処理で確定し、その間に `await` しない。I/O は確定後に実行し、戻ったイベントの世代・操作を再確認する。
- Worker ごとのドライバーはパイプとプロセスハンドルを所有し、I/O と計算は他の Worker と並行する。NIO のイベントループで重みの検査、テンプレート処理、子の待機、GPU 計算を行わない。

| 所有者 | 決定・保持するもの | 境界 |
|---|---|---|
| Admission | 受理、公開 UUID、取消キー、配送先、確定結果、保持期限 | 依頼の結果と物理枠の解放を区別 |
| Scheduler | 優先度別の順番、連続選択数、割当候補 | 選択結果は提案。起動・送信・予約を行わない |
| Resource Manager | 実機の観測、構成別の費用、容量予約、利用可能枠 | 数値と許可理由を返し、子を操作しない |
| Worker Manager | 望ましい構成、実際の個体、起動権、世代、停止・復旧 | 子の生成・停止を命令できる唯一の担当 |
| Session Manager | 利用権、会話の逐次化、Worker との対応、再利用可否 | 実際の KV は Worker 内。履歴はクライアントに残す |
| Metrics | キュー時間、可視本文の初回時刻、生成速度、再利用数、メモリ、故障理由 | 個人の入力、出力、鍵、内部推論を含めない。計測不能は不明とする |

### 交換可能なバックエンド

`BackendFactory` は固定したモデル構成の検査・能力照会と、予約済み個体の生成を担当。`WorkerDriver` は ready、セッション操作、生成、取消、終了待ち、停止を提供する。外部契約は型付きのイベントとエラーを使う。各イベントに管理世代、個体の枠番号、起動世代、操作 ID を付ける。標準出力の ID だけでルーティングしない。

| ドライバーからの観測 | Runtime の扱い |
|---|---|
| 起動成功と能力 | マニフェスト、実機検証、起動時に確認した能力の共通部分だけを公開 |
| 生成差分・終端・取消応答 | 対応する操作を個別に更新。ストリーム終了だけから成功を推測しない |
| 要求エラー | その要求に失敗を返し、セッションを掃除する |
| 互換性違反・通信破損・子の終了 | 当該個体の割当を止め、確定済みの結果を維持し、未確定の送信済み要求へ失敗を返す |

初期ドライバーは公式ネイティブワーカーに JSONL で直結する。将来の別エンジンにも同じ契約試験を課す。Python サーバーは比較対象。ライブラリとして同一プロセスにリンクする案は、障害分離を失うため初版では採らない。

## 3. 起動・停止・復旧

### 管理主体の寿命

`voyager serve --muse <native-directory>` は前景で起動し、固定したモデルの準備を直ちに要求する。`voyager status` と `voyager chat` は既存サーバーに接続する。ホストアプリの管理モードは、同一ユーザーの互換サーバーがない時だけ起動する。独立起動したサーバーは起動者が停止する。管理モードでは初回登録待ちの満了か最後の利用登録解除で停止する。状態照会は常駐理由に含めない。

1. 起動ディレクトリに依存しないユーザー専用の固定ディレクトリを使用。スコープ内の同じロックファイルを開き、排他 `flock` を非ブロッキングで取得する。競合相手は状態を照会し、互換性違い・起動中・旧個体残存を区別できない場合は起動権なしと返す。ロックの再作成、別ソケットでの迂回、PID だけを根拠にした停止をしない。
2. 管理主体の生存中は同じロックを保持する。子の起動ごとに `posix_spawn` のファイル操作で同じオープン済み記述子を専用 FD へ `dup2` する。標準入出力とロック以外は継承させない。子は再取得・明示解除せず終了まで保持する。親も `LOCK_UN` やファイル削除で解放しない。全所有者の close で解放する。実機で保持を確認できないバックエンドは起動対象外。
3. ロック取得後だけ古いソケットの所有者と種類を検査して待受を復旧する。管理世代を新規発行し、Worker 数が 0 でも状態照会を受ける。親が異常終了したら、子は専用パイプの EOF で終了する。残存時は起動権の取得を拒否し、利用者に復旧待ちを示す。
4. 停止時は新規受理を閉じ、待機を終了し実行中を取り消す。個体ごとに回収し、接続、ソケット、最後に親のロック FD を閉じる。停止要求と新規利用登録を同じ状態遷移で順序付ける。初期化失敗後に管理主体を作り直す場合も必ず手順 1 に戻る。

### Worker 一個体の寿命

```mermaid
stateDiagram-v2
    [*] --> Reserved: capacity granted
    Reserved --> Loading: spawn
    Reserved --> Released: no child created
    Loading --> Warming: compatible handshake
    Warming --> Ready: private probe passed
    Ready --> Draining: reduce or stop
    Loading --> Draining: stop
    Warming --> Draining: stop
    Loading --> Quarantined: fault
    Warming --> Quarantined: fault
    Ready --> Quarantined: fault
    Draining --> Quarantined: deadline or fault
    Draining --> Reaped: exit confirmed
    Quarantined --> Reaped: exit confirmed
    Reaped --> Released: invalidate and account
    Released --> [*]
```

Ready は割当を受けられる個体を示す。使用中の生成枠数は別に数える。準備用生成は専用セッションで検査し、通常の会話・通知・ツール実行を作らない。能力不一致や準備失敗はその個体を隔離する。

- 計画的な縮退では割当を先に止め、既存生成が終わってから終了する。生成中の個体を単に低利用率という理由で停止しない。明示停止、通信障害、無進捗は別に処理する。
- 障害時は当該個体への新規割当を止め、専用ストリームを終了し、セッション対応を失効させる。制御の猶予を超えたら所有する子に終了要求、強制停止の順で対処する。終了未確認なら容量を残し隔離状態を報告する。他の健全な個体は利用できる。
- 子の不在または終了確認後だけ予約を返す。再起動は新世代として再予約する。資源不足、破損、非互換は条件が変わるまで再試行しない。一過性障害には機種別に定めた有限の試行予算と間隔を使い、使い切れば停止理由を保持する。復旧は明示操作か関連条件の変化で再評価する。

## 4. 実機ごとの容量と配置

### 台数を決める順序

1. 構成はモデルと量子化、バックエンド版、DFlash 設定、文脈長、生成枠数、セッション上限、Worker 数の組で識別する。実機のチップ、メモリ、OS と構成が適合する検証記録を選ぶ。起動時の自己申告も上限として適用する。
2. まず一つの Worker で必要な処理を満たせるかを判定する。同一モデルの並行要求には、一個体内の複数生成を先に比較する。待機が継続し、追加個体の便益と資源余力が両方確認できる時だけ増やす。実行中の生成やセッションを複製して移動しない。既存個体で生成枠数を変更できない場合は、次の計画的な再起動で設定を適用する。
3. 未計測機種では検証済みの単体構成の資源上界を満たせる場合に限って一個体から試す。上界自体がない場合は実験用の単体計測を先に行う。機種名や空きメモリだけから増やさない。同じチップでもメモリ圧迫時はゼロにできる。
4. 要求を受けた時、生成終了時、資源の変化時、起動・終了時に再評価する。増減で異なる待ち時間と余力の境界を使い、短い変動による再起動を避ける。通常は独立起動時の指定モデルを温存する。圧迫解消時には検証済みの範囲で再準備する。

| 観測 | 管理の判断 | クライアントに見える状態 |
|---|---|---|
| 0 個、適合構成と起動余力あり | 起動を一つにまとめ、同じモデルの依頼は上限内で準備に合流 | loading / warming |
| 0 個、余力なし・非互換 | 計算を受け付けず、解消条件を返す | unavailable と理由 |
| 既存枠で対応可能 | 空いている適合枠へ割当、追加起動なし | ready と使用枠数 |
| 既存枠が満杯 | 合格済みの増設が有効なら予約、その他は待機 | 待ち件数・増設しない理由 |
| メモリ圧迫 | 新規予約を抑制、未使用 KV を解放し、空き個体から縮退 | constrained と残る容量 |
| 個体故障 | 当該世代だけ隔離。他の適合個体へ未割当の要求を回す | degraded と原因 |

### 予約の計算

```text
poolBudget = physicalMemory - externalUse - serviceOverhead - safetyReserve
workerCost = max(loadPeak, warmPeak, residentWithKV + concurrentScratch)
committed  = sum(max(measuredFootprint, reservedCost)) for all held workers
admit      = compatible AND measuredConfiguration AND healthyPressure
             AND committed + candidateIncrement <= poolBudget
```

同じ観測時点と物理メモリの基準で計算する。外部使用量から Voyager 自身を除き、OS が示す追加割当可能量も独立した上限として検査する。プロセス間の共有ページは実測で確認した分だけ一度計上する。各 Worker の増分には CPU 展開、Metal の作業領域、KV、入出力、復旧に必要な一時領域を含める。予約済みの生成枠を使う時はその分を再加算しない。予約中の個体はまだ物理使用がなくても費用を保持する。

ロード前に予算と枠を同時に確保する。起動直後・最初の完全な生成・長文生成後に再評価する。予算縮小で既存予約が上限を超えた場合は超過を明示し、新規割当を抑制する。保持中の割当を下回るように allocator 上限を書き換えない。余力、連続選択回数、滞留時間、各監視期限は [測定手順](VERIFICATION.md#performance) から運用設定として決定する。

## 5. 一つの依頼が通る経路

```mermaid
sequenceDiagram
    participant C as Client
    participant R as Runtime
    participant W as Worker Manager
    participant A as Worker A
    participant B as Worker B
    C->>R: request and capabilities
    R->>R: admit and queue
    alt no compatible capacity and expansion allowed
        R->>W: reserve budget and start
        W->>B: spawn and warm
        B-->>W: verified ready
        W-->>R: publish slots
    end
    R->>R: choose one worker and reserve one slot
    R->>A: generate on selected worker
    A-->>R: typed events
    R-->>C: visible deltas and terminal
    R->>R: settle session and release slot
```

図の A は最終的に選ばれた個体を示す。増設中も既存の枠の空きを利用できる。予約の前にモデル、必要能力、文脈予算、権限、会話の利用権を検査する。適合する空き枠の中から、再利用可能な入力長と待ち時間、実測の入力処理速度から最初の可視本文までの予測が短い候補を選ぶ。観測不足なら同一会話の空き枠、次に負荷の低い空き枠の順とし、同条件は巡回する。

**割当の確定点**は request UUID、管理世代、個体の枠番号、起動世代、生成枠、操作 ID の対応を Runtime が記録する時点。以降、同じ依頼を他の個体に同時投入しない。未送信であっても割当後の故障では当該要求を明示的に失敗させる。未割当の要求だけ候補を再評価する。ワーカー交替時は新しい依頼として完全な履歴を受け取る。

対話・通常・背景の各クラスでは実行可能な最古の依頼を先に選ぶ。同じ会話の順序は維持する。クラス間は有限の重み付き巡回とし、空きのある他のモデルを先頭の待機で塞がない。待機の上限に達したら理由を返す。優先度は接続の権限で決め、本文に指定させない。

### 取消と実行枠の回収

**利用者への取消確定と、次の依頼への枠の返却は別の出来事。** Runtime は正常終了、取消、失敗の最初の確定を保持する。制御と書き込みが競合するため、ドライバーは書き込みの直前に Runtime から一回限りの送信許可を取得する。許可後は物理的に未送信でも Sending として扱う。

| 状態 | 取消時の処理 | 返却条件 |
|---|---|---|
| Queued | 待機から除外 | 生成枠なし。受付容量だけ返す |
| Reserved / Opening | 送信許可を失効。generate とその cancel を送らない | open が先行していれば応答と close を回収。未操作なら即時解除 |
| Sending | 取消意図を記録。書き込みを中途で切らず、完了後に cancel を一度送る | 不完全書き込み・成否不明なら個体を隔離し回収 |
| Sent | 別の操作 ID で対象の生成を指定して cancel | 対象の終端と発行済み cancel の応答を両方回収する |
| Closing | 既存の確定結果を返す。新しい cancel は発行しない | セッション整理の成功または個体回収 |
| Released | 認可した呼出元に保持中の結果、期限後は未検出を返す | 二重解放しない |

送信成功の通知より先に届いた応答は同じドライバー内で順序付け、Sending 中の取消を確定してから処理する。送信後の取消では終端と取消応答の到着順を問わない。取消応答単独で生成の終了を推定しない。生成終端の `cancelled=true` は `finish_reason=stop` より優先する。自発的な取消を含め、正常完了として扱わない。発行済みの制御に失敗した場合は生成終端を確認し、セッションが健全と確認できなければ個体を隔離する。欠落や無進捗は回収期限で隔離し、子の終了確認を代替の解放条件とする。

正常時は専用セッションを close する。再利用が許可されたセッションは未回収操作ゼロを検査し、利用権を Session Manager に戻す。取消・解析失敗時は reset または close の成功が必要。取消後の生成差分は読み捨て、実行枠の解放前後で確定結果を上書きしない。

## 6. 会話と KV の配置

| 保持範囲 | 識別と利用条件 | 失効条件 |
|---|---|---|
| 会話履歴 | クライアントが完全な入力を毎回送信 | 利用者による編集・削除を次の入力に反映 |
| 会話専用 KV | サーバー発行の利用権、権限範囲、会話、個体世代、モデル構成の一致と先頭トークンの一致 | 個体消失、権限変更、取消、破損、利用権終了 |
| 共通入力の KV | 同一権限内で共有可能と確認したポリシーとツール定義の先頭部分だけ | 構成変更、ポリシー変更、分離不能、資源圧迫 |

会話 ID だけを再利用権として扱わない。履歴編集時は一致を証明できる先頭まで戻す。証明できないときは KV を捨て、完全な履歴から計算する。個体間で KV をコピーしない。同じ会話への並行更新は直列化し、クライアントの履歴版が古い場合は競合を返す。予約中のセッションは追い出さない。

単体試験は KV 無効を基準とする。個体ごとにセッション数・KV 費用・実際の `reused_prompt_tokens` を記録する。準備用の生成成功と共通入力の再利用成功は別に表示する。共通入力は V21 の明示操作で登録する。利用権をまたぐ共有は行わない。

## 7. ローカル API と操作

### Swift クライアントの標準経路（V14）

```mermaid
sequenceDiagram
    participant C as Swift client
    participant P as Service proxy
    participant H as Service host
    participant R as Runtime session
    C->>P: begin(request)
    P->>H: ActorFrame over UDS
    H->>R: begin
    R-->>C: accepted
    loop bounded pull
        C->>H: next(requestID)
        H-->>C: text batch or terminal
    end
    opt user cancellation
        C->>H: cancel(requestID, key)
        H->>R: commit cancellation
    end
```

- VoyagerActors は共有の `distributed actor Service` を定義する。SwiftActorSystem（swift-actor-system 0.3.0）を接続単位で生成し、ホストだけがローカル実体を保持する。クライアントは同じ型と固定のサービス名から参照を解決する。スキーマをロックし、互換性のない呼び出しを拒否する。Worker の数だけ公開 actor を作らない。
- VoyagerLink は SwiftNIO の接続済み Unix ソケットと ActorFrame の間を仲介する。双方で接続元を検査する。4 バイトのビッグエンディアン長とバイナリフレームを使い、上限超過、破損、切断時には当該接続と保留中の呼び出しを終了する。再接続は別の ActorSystem とし、旧参照を復活させない。
- `acquireLease`、`status`、`begin`、`next`、`cancel` を型付きで公開する。出力は一度に一つのまとまった差分を要求する。待機時は入力をポーリングせず、セッションに次の結果が来るまで中断する。呼び出しの Task 取消と生成の取消は別の操作であり、生成の取消には明示的な cancel または生成接続の切断を使う。制御専用接続からの取消に備え ID と鍵は受理前に発行する。
- ホストは接続ごとに InferenceSession を注入する。セッションが権限、入力の検査、順序、実行の確定、切断時の後始末を Runtime に委譲する。公開 actor は推論や資源管理を代行しない。接続スコープ終了時に session と ActorSystem を閉じる。切断後の生成は再送しない。
- 通信層の実装範囲は接続済みチャネルからの送受信とセッション境界。管理待受、ユーザー専用ディレクトリ、管理主体の生存確認は VoyagerLink の Management が担う。推論は Backend 契約を通じて VoyagerMuse が提供する。
- Darwin 用の接続アダプターで UDS のアドレス種別を確認し、NIO の socket option API に SOL_LOCAL / LOCAL_PEERCRED と対応する xucred 型だけを指定する。NIO が一時領域を所有して値を返す。取得失敗、版不一致、実効 UID 不一致を拒否する。同じ UID を持つ全アプリを区別する仕組みは含めない。
- 受信側は actor-system のフレーム長上限と最小ヘッダー長を検査し、分割されたデータを再構成する。バックエンドの処理単位と別に、接続あたり同時 16 呼び出し・受信待ち 16 フレームで試験する。上限超過時はエラーで当該接続を閉じる。これらの暫定値は配布前に実測する。

### 外部クライアント向けの互換 API（将来）


HTTP/1.1 と SSE は別ソケットで提供する互換アダプターとする。Swift の標準経路では使用しない。両経路で Unix domain socket を使う。ディレクトリは 0700、ソケットは 0600、所有者と接続元 UID を照合。制御用パスのシンボリックリンクや所有者違いを拒否する。Mac の同一ユーザーが信頼境界。未信頼のアプリに公開する場合には別の認可が必要。

| 操作案 | 契約 |
|---|---|
| `voyager serve --muse <native-directory>` | ローカルの検証済みモデルで管理主体を起動。個体数の決定は管理主体に任せる |
| `voyager status` / `GET /runtime/status` | 管理世代、準備状態、構成、能力、待ち件数、予約・実測メモリ、個体ごとの世代・状態・使用枠・KV 実績、増減理由を返す |
| `GET /v1/models` | 利用可能なモデルのみ。起動中は status で区別 |
| `voyager chat` / `POST /v1/chat/completions` | OpenAI 形式の限定サブセット。初版は text の model、messages、stream、max_tokens、temperature、reasoning_effort。未対応項目を拒否 |
| `DELETE /runtime/requests/{id}` | 所有者の取消キーを検査し、取消確定か既確定かを返す。回収待ちを区別する |
| `Ctrl-C` | chat では自身の要求だけを取消。serve では管理主体の停止を開始。利用者が個体の PID を管理する必要はない |

- SDK は送信前に UUID と要求ごとの秘密鍵を作り、専用ヘッダーで渡す。取消と状態取得用に別の制御ソケットを確保し、生成接続が満杯でも利用可能にする。取消が受理より先に到着した場合、同じ管理世代・UUID・鍵の先行取消を有限の受付期限まで有界に保持する。要求側も期限超過後は失効する。登録失敗時に取消成功を返さず元接続も閉じる。拡張を使わない接続は切断で取り消す。
- 管理モードは認証後に acquireLease が成功した接続だけを利用登録とする。生成の受理、接続消失、最後の登録解除を順序付ける。SDK の Task 取消は同じ経路に合流させる。明示的な shutdown で全ストリームを終了し、切断後の生成を自動再送しない。
- 開始前のエラーは不正入力 400、ID 重複・競合 409、過大入力 413、能力・文脈超過 422、待機超過 429、利用不能 503。コード、理由、再試行可否を返す。開始後の失敗は可能ならエラーイベントで伝える。正常時は本文差分、終端チャンク、`[DONE]` の順。予期しない EOF、`length`、取消時はツール呼び出しを実行しない。
- HTTP 接続ごとに進行中の生成は一件。ヘッダー、本文、接続数、待機総バイト、受信時間、フレーム長、送信待ち、取消記録に上限を設ける。遅い受信者は書き込み可能状態とバイト上限を基に個別に中止し、子の出力は回収し続ける。通信完了の待ちを管理 actor に持ち込まない。

## 8. Muse ドライバーの契約

VoyagerMuse の内部だけで特定版の多重化プロトコルを扱う。公式 CLI の動作を比較基準とし、配布物のバージョン、実行ファイル、Metal ライブラリ、モデル、トークナイザー、テンプレート、制御トークンを一つのマニフェストに固定する。取得元とダイジェストの正本を署名済み製品側に持たせる。初回取得・変更時に検証し、同一性を保証できないファイルは再検証する。起動時に外部の Python コードを読み込まない。

1. 明示したパスの子プロセスに必要な環境変数だけを渡す。標準入力の書き手、標準出力の読み手を各一つに限定し、標準エラーは別途読み続ける。対話、生成内容、秘密値を診断ログに記録しない。
2. 起動フレームの ready、multiplexed、上限、停止文字列、対応モダリティを照合する。公開機能はモデル、ワーカー、変換器の検証済み機能の共通部分とする。DFlash-2 の実際の有効化を起動診断で確認できない場合は設定不一致を通知し、その構成を Ready にしない。
3. 依頼を整形し、名前付きセッションを open して opened を待つ。generate に整形済み文字列と生成条件を渡す。初版では独立した各依頼と準備用生成の後に close の完了まで確認する。セッションを初期化して再使用する場合は reset の成功を必須とする。
4. 子の世代と単調増加する整数 request_id の組で各操作を追跡する。公開 UUID、会話 ID、操作 ID は別物。古い世代のイベントを破棄する。同一世代で未知の ID、矛盾する終端、異常なサイズ、解析不能なフレームが出たら当該個体を隔離し、影響を受けた未確定処理に障害を返す。

### 入力と出力の互換性

- Swift 側に Glimmer 1.5 向けの限定的な整形器を置く。公式テンプレートから生成した期待値とバイト単位で照合する。日付、推論設定、複数ターン、日本語、改行、特殊トークン、ツール定義と結果を含める。未信頼の本文で役割を切り替えられないよう予約記号を検査する。
- モデルが使うトークン列の生成はワーカーに任せる。受付時にバイト数と出力上限を検査し、文脈予算は同じ定義で照合済みのカウンタか、安全側の上界で判定する。超過時は入力を切り捨てず、上限と理由を返す。ワーカーの文脈超過も同じ公開エラーに写す。
- 断片をまたぐ制御記号を保持し、Muse の出力形式を状態機械で解釈する。本文と確定した区間だけを送る。内部推論・制御記号・途中のツール引数を本文に出さない。一括と逐次で同じ解析器を使う。
- ツール対応時は完結した呼び出しの名前、ID、引数の形式と宣言への適合を確認してから返す。権限と実行済み ID の確認はクライアント側で行う。実行中は推論枠を解放し、結果を含む次の要求で再開する。

## 9. ホストアプリへの接続条件

The signed helper owns inference. The GUI validates structured output and required tool arguments before publishing a result. Unsupported recipients and invalid output fail explicitly.

単体 CLI → Swift クライアント → ホストアプリの Debug 比較 → 署名済み配布版の独立環境試験の順で検証する。サーバーとアプリの依存グラフを分離し、SDK 接続時にはアプリ側の NIO 解決結果も検査する。同梱時は両エンジンを同時に先読みしない。切替前に旧エンジンの解放を確認し、障害時に利用者の入力を別エンジンへ自動転送しない。

### 管理接続（V15）

GUI → ManagedClient → Unix socket → Service.acquireLease → ManagedLifetime
CLI → ManagedClient.status → Connection → Service.status → ServiceStatus

ManagedLifetime serializes admission, registration, timeout and disconnection. Up to 64 channels share one listener. A channel is pending until its authenticated lease RPC. Its deadline and the host's first-lease deadline follow SPEC V15. Lease acquisition is idempotent per channel. Disconnect removes that channel exactly once. On initial expiry with no lease or loss of the last lease, stop accepting and close pending channels. A standalone listener only expires pending channels. A CLI probe cannot acquire a lease by reading status.

ManagedClient starts at most one child at a time. After a lock conflict it checks for a running socket and available ownership with bounded backoff within the original deadline. Each reconnection creates a fresh actor system and lease. The host owns reconnection policy. The explicit bootstrap registers Service before resolution. The generator omits automatic reverse registration and shortens module-local symbols without rewriting wire identifiers. Update both peers together.


### Managed and standalone inference

Host → leased Service → Pool → Runtime supervisor → Muse driver → Muse Glimmer text-vision + DFlash-2.
The same backend serves the standalone CLI. The host lock outlives the native process.

| Owner | State and transitions | Verification |
|---|---|---|
| Pool | One slot reserved through drain. Lease shutdown invalidates reuse and cancels outstanding work. | Admission and disconnect tests |
| Runtime | Empty → open → complete → reuse on matching lease, conversation and tool set. Native checkpoints are process-wide, so fence owner changes and unsafe results by retiring the child before any subsequent send. Images use isolated state. | Cache model and native token counts |
| Worker | One session, 16384 total tokens, four prefix entries at 512-token intervals. Native token comparison bounds reuse to the matching prefix. | Native continuation and edits |
| Parser | Private, user or declared tool recipient → bounded response. Only known control markers delimit messages. A rejected response retires the native session, not the slot. | Fragmentation, literal markers, tools and cancellation tests |

The Runtime supervisor owns one worker lifetime at a time. Pipe EOF or a native I/O deadline withdraws the slot. Both consume the same bounded replacement allowance. Release the old child and its session before validating fresh assets. A successful user generation renews the replacement allowance. The pool retains the client lease but never retains a failed job or its KV.

The Muse driver owns the wire protocol and depends on the Worker contract. Assets verifies the pinned files and Child implements Worker over pipes. Tests substitute a scripted Worker at this boundary, so production has no alternate path.

| Native observation | Runtime action after driver classification | Slot |
|---|---|---|
| Error for the active generation, or its session open | Fail that request, retire the child, relaunch on the next request | Kept |
| Rejected or oversized model response | Same | Kept |
| Error for an issued cancellation | Settle the control, keep draining until the generation terminal | Kept |
| Unknown ID or conflicting frame | Isolate the worker | Withdrawn |
| Unexpected exit or missed I/O deadline after qualification | Replace once in managed mode, stay offline in standalone mode | Withdrawn |
| Stop during verification, launch or generation | Interrupt at the next check | Withdrawn |

### V16 · Standalone LFM3

Client → leased Service → Pool → LFM driver → inherited-lock JSONL child → local llama.cpp
server_context. No network listener in the child. The child owns Metal, template, tokenizer,
image decoding, generation and draft counters. Runtime owns admission. The Swift driver owns monotonically
increasing operation IDs, native qualification checks and cancellation mechanics. Model selection is explicit at startup.

| Phase | Boundary | Exit |
|---|---|---|
| Verify and probe | SHA-256 in 4 MiB chunks, Metal working set, local signature, private generation | Publish only after nonzero proposed and accepted tokens |
| Serve | One assignment, 8,192 context, 1,024 output tokens, 64 KiB text mailbox, 4 MiB encoded image | Deltas then one explicit stop or limit, invalid input fails just that request |
| Cancel or disconnect | Pool settles cancellation immediately, driver retains slot through child disposal | Requalify before new work, never retry the cancelled request |
| Stop or fault | No new work, reap before releasing lock, no replacement on protocol fault | Offline |

The existing Pool model covers single-slot reservation, cancellation isolation and stale events.
Child retirement must precede replacement. Each task disables prompt reuse, context shifting and
persistent prompt cache. Only the VL target with the verified projector is eligible. The CLI flags are aliases.
The former text model ID is invalid.

### V17 · Image messages

CLI or Swift client → GenerationRequest.messages + images → shared JPEG admission
in VoyagerRuntime → model adapter → native context → streamed text and terminal.
The client owns message history. Attachments belong to one request. Legacy input binds to the last user
turn. V18 also supports an explicit position. The pool validates before assignment. The existing cancellation, isolation
and retirement state machine is unchanged.

| Adapter | Input mapping | Lifetime |
|---|---|---|
| Muse | Render escaped transcript and insert a native image segment before the owning user text. Use a direct user recipient for the image answer. Keep the existing raw token path separate. | Discard private checkpoints at image boundaries |
| LFM3-VL | Pass one inline JPEG followed by text to the embedded template. Require the projector at load. | No prompt reuse |

Qualify the common API with a cross-model Metal test under the host lock. Change only
the model ID between backends. Exercise both CLI aliases and the default Muse client
over the socket. The CLI and the Swift API share the same admission contract.

### V18–V19 · Request and media boundaries

| Owner | Input → output | Lifetime and failure |
|---|---|---|
| VoyagerActors | Chat turns → existing wire request with optional attachment position | Last-turn input stays v1. Only send an earlier index after peer capability discovery. |
| VoyagerMuse | Token request → existing wire request | Preserve checked placeholder order, tool recipients and token accounting. |
| Model adapters | Immutable profile → status and admission policy | One configured model per host. Status distinguishes unknown capabilities from zero available slots. |
| VoyagerRuntime | Bounded JPEG → checked, upright image within adapter budget | Decode scans against declared dimensions, ignoring embedded previews. Reject errors before assignment. Temporary pixels live within one preparation. |
| Pool | Prepared request → one assignment | Preparation adds no suspension points or shared state. The existing reservation, cancellation and retirement model still applies. |

Shared message limits remain 3 MiB and 16,777,216 pixels with either side at most
8,192 pixels. The adapter selects a working resolution separately. The native
worker owns final frame tokenization. Existing token placeholders delimit images
and are removed by the adapter. No model receives the unvalidated original.


Validate 8-bit Huffman scans with swift-jpeg 2.1.0 in fixed-height mode.
Reject unverified encodings and non-row-aligned restart intervals. ImageIO may
synthesize missing pixels on its own, so it only applies the display transform
and scaling after validation. Never use an embedded preview. Muse uses a
1,024-pixel long edge to bound work within the existing generation deadline.
LFM uses 1,280 pixels. Neither limit increases the public upload envelope.

### V20 · One supervisor per local backend

Host lock → LocalBackend → Runtime supervisor → prepared driver factory → native child.
Pool assigns one Generation per slot. Only Runtime can publish, settle or retire it.

| Transition | Runtime decision | Driver contract |
|---|---|---|
| Waiting → verifying → probing | Check cancellation and publish only on probe success | Resolve assets, verify in chunks, launch, prove native capabilities |
| Serving → serving | Settle one result or refusal, respect first terminal | Encode, authorize at send, drain and classify native frames |
| Private reset | Drop the child before the next send, keep the slot and verified factory | Identify incompatible lease, expired session, image or unsafe output |
| Cancelled decode without native drain | Retire, reap, repeat verification and probe | Report that cancellation requires a fresh worker |
| Loss | Retire, interrupt, reap, apply V20 replacement budget | Throw transport failure or protocol violation |
| Shutdown | Signal stop, await thread exit, then return the descriptor | Observe stop during verification and native polls |

The synchronous driver and child stay on one dedicated thread. A mutex protects
only the stop bit. Never hold it across I/O. Use a per-iteration autorelease pool.
No process crosses an attempt boundary. Native I/O bounds and managed asset
waiting remain unchanged. At final exit, managed Muse and LFM report unavailable.
Standalone Muse preserves its observable zero-slot status. Management leases,
native token matching and backend-specific verification remain separate. V21–22 define trust selection, cache isolation and capacity.

### V21–22 · Host and qualified single-worker profile

| Boundary | Owner and flow | Verification |
|---|---|---|
| Server → executable | Host supplies directory and optional signing identity. Muse checks the selected policy and pinned files. Paths never grant trust. | Original binary, signed copy, wrong identity |
| Client → lease | Capability → explicit prefix intent → private sample → usage. Absent fields keep legacy generation semantics. | Schema compatibility, socket and Metal |
| Lease → supervisor | Runtime tracks a prefix or conversation on one process. The driver knows the native session handle only. | Cache model, session fences and native usage |
| Host lock → launch → reap | Runtime reserves the single qualified slot and memory together, before every spawn. Release after child destruction even on throw. | Pool model, competing reservations, denied relaunch, loss |

The single-worker specialization of sections 3–5 uses the supervisor thread for
ordered transitions and a mutex for synchronous reservation. No lock spans I/O.
Startup and replacement fail closed on insufficient capacity. A private relaunch
denial leaves the verified slot available for a later explicit request. Multi-worker
scaling remains subject to independent hardware qualification under V01–06.

Physical pressure can outlast process exit. On M4 Max the post-reap
wired plus compressed count fell from 729,032 to 720,011 pages across the
next second, crossing the 720,896-page ceiling. Use the ten-second startup
observation window as an upper bound and the existing 100 ms idle poll
cadence. Each observation precedes spawn, outside the mutex. No worker,
probe or input is retried. In the Pool model, waiting leaves worker state
unchanged while pressure can change. Only a successful check allows Reserve.

The host binds a sibling socket within the private directory, checks ownership
and type, sets mode 0600 and renames it exclusively to the public endpoint.
This rename is the Managed model's transition to listening. A subsequent lock
owner may recover an abandoned staging socket owned by the user. It cannot
replace a different file type or overwrite an existing published entry.

### Managed LFM

The host chooses the resource directory and owns acquisition. The adapter
waits for readable snapshots only in managed mode. Runtime supervises a
stateless 4 GiB worker under the host lock. Last lease release cancels even
an asset wait. The standalone overload keeps its immediate checks.
