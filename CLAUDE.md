# CLAUDE.md

この repo で作業するときの手引き。

## 用語

UI、設定、コードの用語は、すべて [`docs/glossary.md`](docs/glossary.md) に従う。正式な名前
（`PerchCore`、`UIElementSource`、`hint`、`label`、`AX target`、`action mode`、`HotkeyMonitor`、`KeyTap`、
`OverlayWindow`、`pill`、`AX 5-stage filter chain`、`ScrollMode`、`SearchMode`、…）を使い、
`Don't call it:` に挙げた同義語は **使わない**。用語の追加と改名は、コードの変更と同じ PR に入れる。

## これは何か

`perch` — キーボードで UI を操作する macOS 用の navigator。グローバルな hotkey（既定は `shift+space`）を押すと、
perch は最前面のアプリの、クリックできる要素のすべてに短い文字列のラベルを付ける。ラベルを打つと
クリックになる。

**対象は、ネイティブの Mac アプリと web の内容の両方** — Chromium 系のブラウザ、Electron のアプリ、WKWebView を
埋め込んだアプリの中身にもラベルを付ける。web の AX tree は巨大で、backend ごとの癖への対応がある（下の「オーバーレイ」の
AX の項目と、[docs/architecture.md](docs/architecture.md) の *M2+* を見る）。

構造の上では [stroke](https://github.com/akira-toriyama/stroke) /
[facet](https://github.com/akira-toriyama/facet) の兄弟にあたる: Swift 6、macOS 26+、3 層の hexagonal な分割。

## build と実行

```sh
swift build                  # compile
swift test                   # tests
.build/debug/perch --help    # smoke test
.build/debug/perch config --validate
./run.sh                     # Perch-dev.app + log tail (dev loop)
./run.sh --release           # Perch.app (pre-publish verify)
./install-cli.sh             # symlink `perch` onto $PATH
                             #   (prefers Perch-dev.app → Perch.app)
./stop.sh                    # kill every running instance
```

commit の前に、`swift build` と `swift test` の両方を手元で通す。どの toolchain で動くかと、`no such module 'XCTest'`
で落ちたときの直し方は、hub の [docs/swift-toolchain.md](https://github.com/akira-toriyama/.github/blob/main/docs/swift-toolchain.md) にある。

`@main enum PerchApp` は [Sources/PerchApp/Main.swift](Sources/PerchApp/Main.swift) にある（`main.swift` の
top-level code では **ない**）。`PerchAppTests` の `@testable import PerchApp` が、daemon を起動せずに動くように
するため。**`main.swift` というファイルを再び作らない** — stroke / facet / ws-tabs と同じ罠。

## 自明でない制約 — 編集の前に読む

### 層の規則（プロジェクトの背骨）

- **3 層は譲れない**: `PerchCore` は純粋なロジック（CoreGraphics は可、AppKit / AX / Carbon は **不可**）。現在
  そこに含まれるのは、`Config`（`~/.config/perch/config.toml` の型付きの view）、`PerchConfig+Spec`（config.toml の
  宣言 1 つから、decode・検証・JSON Schema を導く）、`LiveConfig`、`OverlayArea`、`VisionCoords`、`Theme`（sill の theme への
  **bridge** — `perchThemeSpec` / `ThemeSelection` に、perch の pill の半透明度と、暗い pill 用の独自の
  `system` spec を加えたもの — と、`PillShape` / AppearEffect / MatchEffect / UnmatchEffect / BorderEffect /
  EffectIntensity / ModifierBadgeStyle）、`Labeler`、`Models`、`UIElementSource`、`SearchFilter`、`EmojiTable`、
  `ModeKeys` と mode ごとの `KeyVocabulary`（キーの意味）、AX の列挙が値だけで決めること（`WalkPolicy`、`AXRoles`、
  `ElementFilter`、`MenuItemText`、`RendererWake`）、プロセスの logger である `log`。`PerchAdapterMacOS` は OS を包む層
  （AX の列挙、Carbon RegisterEventHotKey、NSPanel のオーバーレイ、AXPress、NSSound）で、それらの型が現れるのは
  **ここだけ**。`PerchAdapterTest` は、ラベル付けを端から端までテストするための合成の対応物。層を
  またぎたくなったら、それは必ず protocol が欠けているということ。
- **静的な theme のカタログは `sill` から来る**（計画 atelier の共有 theming ライブラリ）。perch の中にカタログは
  持たない。`PerchCore` は、sill の純粋で AppKit を使わない `Palette` module（`ThemeSpec` / `paletteFor` /
  `FontKind` / `canonicalThemeNames`）に依存する — perch は family の「純粋な双子」であり、その module が facet の
  View の外でも再利用できることを証明している。`PerchAdapterMacOS` は、sill の AppKit 側の `PaletteKit` を link
  する: `ResolvedPalette.overlay`
  （[OverlayPalette.swift](Sources/PerchAdapterMacOS/OverlayPalette.swift)）が選ばれた spec を `PaletteKit.resolve` に渡し、
  役割ごとの色が `NSColor` で返る。どのオーバーレイも、色と font をここから取る。perch が足すのは sill がモデル化しない
  ものだけ: `[overlay].accent` による上書きと、pill の半透明度（`perchThemeSpec` が spec の `backgroundAlpha` に入れる）。
  `Package.swift` に書く依存は sill だけにし、サードパーティの package を足さない。link されるサードパーティのものは、sill の
  `ThemeKit` を通して入る SwiftDraw だけ。sill は url で pin する（`.upToNextMinor`。lockfile はコミット済み）。sill と
  perch を不可分に編集するときは、`Package.swift` の url の依存を `.package(path: "../sill")` に差し替える。
- **`UIElementSource` が継ぎ目**:
  [Sources/PerchCore/UIElementSource.swift](Sources/PerchCore/UIElementSource.swift) が protocol を宣言する。
  `Controller` は本物の `AXUIElementSource` を直接持ち、合成の `SyntheticUIElementSource` を使うのは test だけ。
  新しい列挙の戦略（Electron の AX adapter、CGWindowList の fallback、…）を足すことは、Adapter の module に
  `UIElementSource` の新しい準拠型を足すことを意味する — Core に `#if` を入れることは決してない。
- **hint のオーバーレイは `PerchAdapterMacOS` に置く**。別の View module にはしない
  （[Sources/PerchAdapterMacOS/OverlayWindow.swift](Sources/PerchAdapterMacOS/OverlayWindow.swift)）。Core の `Hint` の値を
  sill の部品で描く。画面上の UI はこれと search mode の面だけなので、**独立した module に昇格させない**。理由は stroke の
  `GestureOverlay` と同じ。

### AX を軸とする背骨 — これを退行させない

perch の要点は、**hint mode が最前面のアプリの focus のあるウィンドウに作用する** こと。継ぎ目は、hint を押した
時点ではなく、`activate()` の時点で捕まえる:

- 最前面のアプリは、`NSWorkspace.frontmostApplication` で **activation 1 回につき 1 度だけ** 解決する。ユーザーが打ち
  終わるまでに focus が移っていることがあるが、それは意図どおり: 対象への `AXUIElement` の handle を、すでに持って
  いる。
- **`UIElement` は値型** で、[Sources/PerchCore/Models.swift](Sources/PerchCore/Models.swift) にある。その中に
  `AXUIElement` を入れない — Core は Application Services の型を持たないままにする。adapter は、合成した id を key
  とする side-table（`liveById: [String: AXUIElement]`）を持ち、`act(id:as:)` の中でそれを引く。Core を流れるのは、
  シリアライズされた `UIElement` のほう。
- **`act(id:as:)` は、AX を軸とする dispatch（hint、regional、search、menu、windows）に
  `AXUIElementPerformAction(_, kAXPressAction)` を使う**。AX press は邪魔が少なく（focus が変わらず、カーソルも
  飛ばない）、ネイティブの UI テストがコントロールを動かす方法とも一致する。
  **Mouse synthesis carve-out（マウス合成の例外）**: クリックとカーソルの移動を合成してよいのは、次の 2 つだけ。どちらも
  カーソルが目に見えて **飛ぶ**。
  - **AX の対象が無い mode**: `overlay --grid` / `overlay --rgrid` / `overlay --nudge` / `overlay --drag` /
    `overlay --vision`。`CGEvent` のマウスイベントが **唯一の** dispatch の経路になる。Figma の canvas / Photoshop /
    独自描画の UI に届くための、受け入れたトレードオフである。
  - **AX press では表せないクリック**: chord の `,m` / `,h`（Cmd / Shift を押したクリック）と `,d` / `,t`（double /
    triple click）。hint の経路から、解決した要素の中央に `CGEvent` を撃つ。`kAXPressAction` は、修飾キーもクリックの
    回数も運べない。

  **ほかの操作では、AX を軸とする経路で `CGEvent` のクリックに手を伸ばさない** — hint / search / menu / windows に
  合成クリックを足そうとしているなら、手を止めて考え直す。
- id は `"\(pid):\(seq)"` で、`seq` は **1 回の列挙** の中だけで単調に増えるカウンタ。side-table は毎回の
  `enumerate()` の先頭で空にするので、前の列挙の id は解決できない。これが「ユーザーが打っている間に、ラベルの付いた
  要素が消えた」という race を防ぐ。

### 設定

- **repo の root の `config.toml` が、正本となるテンプレート**。ユーザーは `curl` でそれを
  `~/.config/perch/config.toml` に置く（[README.md](README.md) の Configuration の節を見る）。
  **アプリは読むだけ** — 書かない、例を自動生成しない、実行時の上書きを保存しない。stroke / facet と同じ方針: perch が
  何をするかを知るためにユーザーが見るべきものは、このファイルだけ。
- **`[hotkey].active` が key の名前** で、`combo` ではない。CLI の面（`perch overlay --activate`）を映している —
  継ぎ目の両側で同じ動詞を使う。元の名前に戻さない。
- **設定の GUI は無い** — 設計による。NSPanel を使った環境設定の追加を提案しない。メモリ: facet の
  `config-default-behavior` のパターン。
- **config.toml の誤りで hint mode は止まらない。** 範囲外の数は近いほうの端に、key が持てない値は既定値になる。誤りは
  1 件につき 1 行で log に出る。`perch config --validate` は同じ行を出して exit `1` になる。読めないか TOML でないファイルは、
  全体を使わない: 起動時は既定値で動き、reload では使っている設定を保つ（`LiveConfig`）。
- **読み込み・decode・検証・schema は、sill の `ConfigSchema` が宣言 1 つから行う**: 宣言は
  [`PerchConfig+Spec.swift`](Sources/PerchCore/PerchConfig+Spec.swift) の `configSpec`、入口は `PerchConfig.file`。perch に
  書くのは、文法を持つ文字列の `parse:` と、名前をユーザーが付ける表の `finish` だけ。どちらも log を出さず、受け付けない値は
  sill が報告する。key の型・範囲・語彙の扱いが足りないときは、perch に builder を書かずに sill を直す。
- **1 つのファイルが何に decode されるかは、`Tests/Fixtures/config` の見本と答えが固定する。** decode を変えたら
  `PERCH_WRITE_FIXTURES=1 swift test --filter ConfigFixtureTests` で答えを書き直し、その diff を pull request で説明する。
- **新しい設定項目を足すときは、完全に入れ子にした TOML を優先する** — どの key も `[section]` の見出しの下に置く。
  section に混ざった top-level のスカラーは孤児に見え、ユーザーが好まないと明言している（メモリ
  `user-collaboration-style`）:

  ```toml
  # liked — everything under a section
  [foo]
  color = "red"
  length = "short"

  [bar]
  color = "red"
  size = "xl"

  # disliked — top-level scalar floating above sections
  color = "red"
  [foo]
  length = "short"
  ```

  これは *want* / *better* であって、*must* ではない — 代わりの形が明らかに悪いときは破ってよい（自然な section を
  持たないグローバルな切り替えが、その例になる）。規則が緩い理由: TOML は浮いた形を許しており、規則を満たすためだけに
  key が 1 つの `[global]` section を強いるのは、形だけの儀式に見える。迷ったら、最も近い兄弟とまとめ、孤児を 1 つ
  作るより section を 1 つ余分に作るほうを選ぶ。
- **一貫性が得られるなら、設定の破壊的変更をしてよい。** 見た目の面を続けて作っていた時期に、ユーザーが繰り返し示した
  姿勢は「破壊的変更は OK — 一貫性のほうが大事」だった（メモリ `user-collaboration-style` を見る）。破壊して入れた例:
  PerchConfig の sub-struct への refactor（PR #89）、`show-modifier-badge` の Bool → 文字列 enum（PR #92/#96）、
  `[overlay.theme.<name>]` → 複数形の `[overlay.themes.<name>]`（PR #95）。古い書き方は、ほかの誤りと同じく log と
  `config --validate` に出る。読み替えは書かない。新しい名前まで伝えるときは、宣言に `.rejected(key, 理由)` を足す。
- **`PerchConfig` は 11 個の sub-struct に分かれている**（PR #89）: `hotkey` / `labels` / `overlay` / `effect` /
  `border` / `sound` / `behavior` / `regional` / `grid` / `chord` / `search` — TOML の section と 1:1 で対応する。
  どの accessor も、そのどれか 1 つを通る（例: `config.effect.match`、`config.behavior.effectiveRoles(...)`、
  `config.grid.maxDepth`）。平らな配置をやめたのは、合成された memberwise-init が、field が 40+ になって引数の順序の
  バグを起こし続けたため。各 sub-struct は明示的な `public init` を持つので、field の順序はもう意味を持たない。
- **`~/.config/perch/config.toml` は生きたまま監視される**。sill の `FileWatch`（`FileWatcher`、
  `PerchApp.runServer` で仕掛ける）を通す。保存すると、150 ms の末尾 debounce の後に
  `Controller.reload(cause: "fs")` が 1 回走る。watcher は、エディタの atomic な保存をまたいで path を追い、無い
  ファイルや無い `~/.config/perch/` は、どちらも作らずに待ち、そのディレクトリに書かれた兄弟のファイル
  （`config.schema.json` の sidecar）は無視する。仕掛けるのは最初の設定の読み込みの **前** なので、その間に入った保存は
  失われずに reload になる — この順序を保つ。状態の遷移は `config-watch: …` として log に出る。
  `perch daemon --reload` の IPC も、明示的な経路として引き続き動く。「便利だから」と watcher を迂回しない —
  `daemon --reload` は手動の上書き手段である。

### ラベルの割り当て

- **1 文字のラベルは、2 文字のラベルと prefix を決して共有しない。**
  [Sources/PerchCore/Labeler.swift](Sources/PerchCore/Labeler.swift) は、アルファベットの末尾を「prefix 用の文字」と
  して取り置き、2 文字のラベルの 1 文字目にだけ使う。この互いに素という不変条件があるので、controller は、キーが候補を
  1 つに絞った瞬間に `unique-match` で発火できる — これが無いと、2 文字のラベルの 1 文字目を打ったときに、1 文字の
  ラベルと一瞬衝突しうる。
- **中央優先は配置の選択であって、sort ではない。** `prioritiseCenter` の flag が並べ替えるのは、*文字の割り当て*
  （中央に最も近い要素が `a` を得る）であって、入力の配列ではない。テストは `Labeler.assign(...)` を直接呼ぶ —
  「テストを簡単にする」ために `elements` を先に sort しない。テストが固定しているのは割り当てであって、順序ではない。

### hotkey

- **hotkey は Carbon の `RegisterEventHotKey`** で、`NSEvent.addGlobalMonitorForEvents` ではない。NSEvent の global
  monitor は受け身で（イベントを飲み込まない）、`shift+space` が focus のあるテキスト欄に空白も入れてしまう。Carbon の
  API は、イベントが下流のアプリに届くのを止める — hint mode に必要なのは、まさにこれ。
- **C の trampoline は、`Unmanaged.passUnretained` で userData から `self` を取り出す。** `passRetained` に変えない —
  `HotkeyMonitor.deinit` がすでに `UnregisterEventHotKey` と `RemoveEventHandler` を呼ぶので、trampoline の寿命は、
  それを所有するオブジェクトに結び付いている。
- **`HotkeyMonitor` は `@unchecked Sendable`** で、`callback` は `@Sendable`。Carbon が handler を main thread で
  dispatch することは、Swift 6 の厳格な検査器には見えない。callback は `Task { @MainActor in ... }` で、明示的に
  `MainActor` へ移る。

### オーバーレイ

- **窓は non-activating な `NSPanel`**（sill の `OverlayShell`）で、`NSWindow` は使わない。non-activating な panel は
  focus を奪わないので、最前面のアプリは key のままで、ユーザーが hint を解決したときに `AXUIElementPerformAction` が
  正しいウィンドウに届く。「キーの扱いをきちんとするため」に `NSWindow` へ変えない — press の dispatch が壊れる。
- **panel は画面ごとに 1 枚**。macOS は 1 枚の panel を 1 つの画面にしか描かないので、全画面の和集合を覆う 1 枚では、残りの
  画面の pill が見えない。`OverlayWindow` は、出すたびと、画面が増減・移動したときに panel を並べ直し、
  `OverlayScene.part(on:)` が画面ごとの pill を切り出す。2 つの画面の境をまたぐ pill は両方に描く。search mode の
  `SearchWindow` だけは、focus のあるウィンドウの画面に 1 枚: `--search` の一致は、すべてその画面にある。
- **窓は daemon に 1 組だけ作り、mode の起動のたびに作らない。** 閉じた panel の一部を AppKit が手放さず、使うほどメモリに
  残る（[docs/capabilities.md](docs/capabilities.md) の 9 節）。
- **描くものは値で、時計を持たない。** `OverlayScene`
  （[Sources/PerchAdapterMacOS/OverlayScene.swift](Sources/PerchAdapterMacOS/OverlayScene.swift)）は、時刻から pill・去る
  pill・粒子を返す純関数で、窓を知らない。座標は hint と同じ CG のまま持つ。`OverlayView`（SwiftUI）がその時刻の絵を描き、
  `OverlayWindow` は mode の指示を scene に伝える。test は scene の値を読む。pill の状態を view や timer に
  持たせない: 前の activation の残りが次に届く。
- **時計は、動くものがあるときだけ動く。** `EffectClock` は、最後の動きが止まる時刻（`restsAt`）で終わる。枠の色だけは別の
  30Hz の時計で回す。
- **`OverlayWindow` は、hint mode と grid mode が同じ instance を使う見た目の面。** 違いは `PillPlacement`
  （`.elementTopLeft` か `.elementCenter`）と、badge の動詞だけ — hint の pill は要素の左上に、grid の pill はセルの
  中央に固定する。同じ theme / pill-shape / effect / border の面が要る新しい mode は、自前の窓を作らずに
  `OverlayWindow.show` を呼ぶ。`SearchMode` は例外 — 検索語の帯と数字を前置したラベルという配置が、要素ごとの pill の
  モデルに合わないので、自前の `SearchWindow` と `SearchView` を持ち、共有の層からは theme の palette / font / sound だけを借りる。
- **動きの式は sill の `Effects` が持ち、perch は数だけを持つ。** 時間・距離・曲線・粒子の数は
  [`OverlayEffects.swift`](Sources/PerchAdapterMacOS/OverlayEffects.swift) にある。新しい種類の effect は、perch に式を
  書かずに sill に足す。
- **blur は、pill の外形で切り抜いた 1 枚**（sill の `ThemedBackdropView`、`.hudWindow`）。外形の座標は pill と同じで、Y の
  反転は要らない。`.underline` の下では `pill` の形に切る: 塗りの無いラベルが、アプリの上に裸で載ると読めない。
- **pill のスタイルの基準**: 描くのは sill の `ThemedPillCanvasView`（数百の pill を 1 枚の `Canvas` に描く）。perch の値は
  [`OverlayLook`](Sources/PerchAdapterMacOS/OverlayLook.swift) が渡す `PillStyle` にあり、角の半径は 10pt。待機中の枠
  （1pt、accent α=0.55）と、一致した pill の枠の太さ（2pt）は sill の `PillLook` が持つ。`PillStyle` の既定値は sill の
  見た目で、perch の見た目ではない。perch の値は [docs/capabilities.md](docs/capabilities.md) の 3 節の表で、
  `OverlayLookTests` が画素で確かめる。設定で変わるもの:
  - **font**: `[overlay].font-size`（8..32 に丸める、既定 15）を、解決された spec が選ぶ family（mono / rounded /
    system。sill の `.menu` は、pill の上では system で描く）で使う。sill の pill は、描く font で幅も測るので、custom palette
    の font は大きさにも効く。
  - **shape**: `[overlay].pill-shape`（`pill` / `square` / `circle` / `underline` / `tag`）。`.underline` は本体をまったく
    描かない。
  - **palette**: `[overlay].theme` が、共有の sill のカタログ（`canonicalThemeNames` — terminal / dracula / … と、
    アプリをまたぐ `chomp` / `rainbow`）か、`[overlay.themes.<name>]` の custom palette から選ぶ。既定の `"system"` は、
    `NSColor.controlAccentColor` と暗い pill の色合いを保つ（従来の見た目）。`[overlay].accent` は palette の accent
    を上書きするので、ユーザーはどの theme の本体にも自分の強調色を重ねられる。
    [docs/glossary.md](docs/glossary.md) の "theme palette" / "custom palette" / "pill shape" を見る。
- **effect の channel**（PR #86 / #87 / #93）は 4 つ。`match` と `narrow` は 1 つの種類の語彙を共有する（off / fade /
  explode / drop / rise / slide-* / vibrate / fireworks / confetti / random）。`unmatch` は、その `explode` を `shake` に
  替えたもの。`appear` は別の語彙を持つ（off / pop / cascade / fade-in / drop-in / bloom / random）:
  - `[overlay.effect].appear` — 登場（既定の `pop` は、従来の 150ms の `0.85 → 1.0` の拡大）。
  - `[overlay.effect].match` — 解決したときに選ばれた pill。action の後に始まるので、クリックは遅れない。mode は action の
    前に終わり、キーボードを手放す: alert を開く press は 1 秒ほど戻らず、その間に打ったキーは alert のもの。
  - `[overlay.effect].unmatch` — 200ms の赤い点滅の上に重ねる。
  - `[overlay.effect].narrow` — 打った prefix で pill が絞り落とされたときの、pill ごとの退場（PR #93）。
    `.fireworks` / `.confetti` は、ここでは `.fade` に格下げし、`PerchConfig.notes` がユーザーに伝える（密な集合で pill
    ごとに particle を散らすと、数百個が同時に出る）。
  - `intensity`（subtle/normal/bold/wild）は振幅を、`duration-scale`（0.1..5.0）はテンポを拡大・縮小する。「150ms」/
    「200ms」という時間は基準値で、掛かるのは `duration-scale` だけ。
- **アプリごとの effect の上書き**（PR #92）: `[behavior."<bundle>"]` は、AX の walk の設定項目に加えて
  `appear-effect` / `match-effect` / `unmatch-effect` / `narrow-effect` を受け付ける。
  `BehaviorConfig.effective*(for: fallback:)` の resolver は、まずアプリごとの値を見て、無ければグローバルの
  `[overlay.effect]` に落ちる。読むのは `OverlayEffects.init(_:bundleID:)` で、grid は `bundleID` に nil を渡す。
- **修飾キーの badge**（PR #92）: `[overlay].show-modifier-badge` は文字列 enum（`"off"` / `"glyph"` /
  `"action"`）で、bool ではない。引用符つきの bool の綴り（`"true"` / `"on"` / `"false"` など）は、decode も schema も
  受け付け、`"glyph"` か `"off"` に読む。`"action"` は、解決すると何が起きるかをユーザーが読めるように動詞を付ける: hint mode
  では `⌘ Copy` / `⇧ Right` / `⌥ Focus` / `⇧⌘ Chain`、grid では `⌘ Move` / `⇧ Right` / `⇧⌘ Chain`。`"glyph"` は `⌃⌥⇧⌘`
  だけ。同じ修飾キーが mode ごとに違うことをするので、動詞は mode が渡す（`HintAction.badgeVerb`、`GridClick.badgeVerb`）。
- **枠の neon**（PR #91）: `[overlay.border]`（`effect` / `glow` / `width` / `color-cycle-seconds`）。`color-cycle-seconds`
  が 0 のときと、macOS の「視差効果を減らす」が on のときは、色が回らない。
- **sound**（PR #91）:
  [`Sources/PerchAdapterMacOS/SoundPlayer.swift`](Sources/PerchAdapterMacOS/SoundPlayer.swift) が
  `[overlay.sound].match / unmatch / activate` を鳴らす。macOS のシステムサウンドの名前か、`~/foo.mp3` の形の path を
  受け付ける（チルダを展開し、AVFoundation で decode する — mp3 / m4a / wav / aiff）。空か `"none"` で無音になる。
- **theme の上書き（CLI の session）**（PR #96）: `perch overlay --theme NAME` は `theme:<name>` の IPC を送る。
  `LiveConfig`（[Sources/PerchCore/LiveConfig.swift](Sources/PerchCore/LiveConfig.swift)）が上書きを重ねた設定を持ち、
  `Controller` はそれだけを source / overlay / sound と各 mode に渡す。上書きの無いファイルの値は `LiveConfig` の private で、
  外に出さない。`daemon --reload` か、空の `overlay --theme ''` で消える。CLI の面で値を取るただ 1 つの flag（単独で使える modifier。空白で区切り、`--theme=NAME` とは決して書かない）。
- **キーボードの捕捉には `KeyTap`（CGEventTap）を使い**、`NSEvent.addLocalMonitorForEvents` は使わない。この module の
  最初の試みは、local monitor と、オーバーレイが出ている間だけ自分のプロセスを key にする一時的な
  `NSApp.activate(...)` を使っていた。キーの捕捉はできたが、focus が下のアプリから **離れた** — ユーザーはそれを「focus
  が足元から飛んでいった」感じと報告した。AXPress の直後に特に目立った（caret が、あると思った場所にもう無かった）。
  CGEventTap の方式は、キーをシステム全体で横取りし、**しかも** 飲み込む（callback から `nil` を返す）。perch を
  activate することは一度も無いので、下のアプリはずっと key のまま。
  [Sources/PerchAdapterMacOS/KeyTap.swift](Sources/PerchAdapterMacOS/KeyTap.swift) を見る。
  **`NSApp.activate` と local monitor の組み合わせを再び入れない** — ユーザーがラベルを打ち終えるまで見えないことが、
  この daemon の要点である。
- **キーの意味は `PerchCore` の純粋な状態機械が決める。** `ModeKeys`
  （[Sources/PerchCore/ModeKeys.swift](Sources/PerchCore/ModeKeys.swift)）が、どの mode でも同じ意味のキーを
  cancel → peek → Ctrl の順に扱い、残りを mode ごとの `KeyVocabulary`（`HintKeys` / `SearchKeys` / `GridKeys` /
  `ScrollKeys` / `NudgeKeys` / `DragKeys`）に渡す。adapter の mode は、返ってきた action を実行するだけにする。キーの分岐を
  adapter に書かない — tap の中の分岐には test が届かない。
- **ラベルとコマンドは `KeyPress.bare` で照合し、`typed` を使うのは検索語への入力だけ。** `typed` は修飾キーで変わった文字で、
  US 配列の Option+`a` は `å`、Shift+`1` は `!`、Ctrl+`d` は制御文字になる。数字で選ぶキーと chord の leader だけは両方を見る:
  フランス語の配列では数字に Shift が要り、leader には Shift の要る文字も書ける。
- **cancel のキーは設定できる**。`[hotkey].cancel`（既定 `"esc"`）を使う。`ModeKeyTap` が
  `HotkeyMonitor.keyCode(for:)` で名前 → keycode を解決し、未知の名前は log を出して Esc に戻る。cancel のキーに修飾キーを
  使えないのは意図どおり — 裸のキーにすることで、cancel の面が起動の hotkey と分かれる。
- **hint mode では、cancel のキーも、文字でないキーも、一致しない文字も cancel する。** 後の 2 つは、赤い点滅
  （`HintKeys.Action.miss`）の後に終わる。「親切に」文字でないキーを no-op として扱わない — modal なオーバーレイで入力に
  無反応なのは最悪の UX である（ユーザーは `J` を打ち、何も起きず、理由がまったく分からない）。
- **修飾キーを押したままの文字は、cancel ではなく action mode を選ぶ。** 解決の打鍵の間に Cmd / Alt / Shift を押して
  いると、既定の `.press` の代わりに、`HintAction`（それぞれ `.copyTitle` / `.focus` / `.rightClick`）を通る。
  **Cmd + Shift = `.pressContinuous`** — AX の dispatch は `.press` と同じだが、発火の直後に Controller が hint mode に
  入り直すので、ユーザーは毎回 hotkey を押し直さずに操作を連ねられる（PR を 5 つ続けて開く、通知を 8 つ閉じる、…）。
  search mode も同じ対応に従う — `overlay --search` での Cmd+Shift は、一致を選び、**さらに** 次の回のために空の検索語で
  search mode に入り直す。対応の唯一の正本は [Sources/PerchCore/Models.swift](Sources/PerchCore/Models.swift) の
  `HintAction(flags:)` で、hint mode、search mode、修飾キーの badge がそれを呼ぶ。今も cancel になる修飾キーは
  Ctrl だけ — ユーザー自身のショートカット（Ctrl-C など）のために空けてあり、システムの割り当ては動き続ける。
- **chord を後置する action mode（issue #57）** は、上の修飾キーによる dispatch の代わりに選べる方式。
  `[chord].leader` が空でなければ、裸の解決は `HintKeys` の chord の待ちに入る: 選ばれた pill だけが残り、
  tap は入ったままで、`HintMode` が `[chord].timeout-ms` の時計を動かす。leader の後の文字が action を選ぶ: `c`
  `.copyTitle`、`o` `.revealInFinder`、`u` `.copyURL`、`s` `.speakTitle`、`m` `.synthCmdClick`、`h` `.synthShiftClick`、`d`
  `.doubleClick`、`t` `.tripleClick`、`g` `.nestedGrid`（正本は `HintKeys.chordActions`）。timeout とほかのキーは
  `.press` で確定する。Esc は全体を中止する。
  **既定は leader が空 → chord mode は OFF** なので、裸の解決の UX は軽快なまま — 使うには設定を変えるだけでよい。chord
  の state machine は **`HintKeys`（hint mode）だけ** にある。search mode の変種（`overlay --search` /
  `overlay --menu` / `overlay --windows` / `overlay --emoji`）は、修飾キーだけの対応を保つ。本当の需要が無いのに、chord
  をそちらへ広げない — 数字で選ぶ UX（`1-9`）が、複数の操作に切り替える場合をすでに覆っている。新しい action は
  `AXUIElementSource.act(...)` で dispatch する（`.nestedGrid` だけは、`GridMode` に入るので `Controller` が扱う）:
  `.copyURL` は `kAXURLAttribute` を読む（NSURL か NSString — 両方を扱う）。`.revealInFinder` も同じものを読み、file-URL を `NSWorkspace.activateFileViewerSelecting` に通す。
  `.speakTitle` は、instance が長く持つ `speechSynth` に `AVSpeechUtterance` を積む。
  **`speechSynth` をローカル変数にしない** — synth が解放されると、発話が止まる。
- **AppKit の座標と CG の座標は、1 画面では同じ値になるので、取り違えても手元では気付かない。** 画面の範囲は
  `OverlayArea`（[Sources/PerchCore/OverlayArea.swift](Sources/PerchCore/OverlayArea.swift)）で渡す: panel には
  `appKitFrame`、AX の要素・grid のセル・クリックには `cgFrame` を使う。`NSScreen` から読むのは `OverlayCoords` だけで、
  変換には主画面の高さを渡す。`NSScreen.main` は focus のあるウィンドウの画面なので、その高さを渡さない。Y の反転を手で
  書かない（sill の `ScreenCoords` を使う）。
- **Chromium / Electron の renderer の AX は、アプリが active になった時点で先に温める**
  （`AXUIElementSource.prewarm`）。Chrome の renderer は、AX の client が最初に問い合わせたときに、AX tree を非同期で
  作る — prewarm が無いと、Chrome に切り替えた後の *最初の* hotkey は、ブラウザの外枠だけを列挙する（ページのリンクや
  ボタンが無い）。Controller は `NSWorkspace.didActivateApplicationNotification` に hook し、Chromium と検出した
  bundle のすべてに `prewarm(pid:bundleID:)` を呼ぶ。この呼び出しは `isWebBearing(_)`（静的な `isChromiumBundle` の
  許可リスト ∪ `discoveredWebBundles`）で絞られ、pid ごとに idempotent で（daemon の生存期間に 1 回だけ）、関心を登録
  するのに必要な最小限の AX の問い合わせ（focus のあるウィンドウと、その直接の子）だけを行う。log には
  `ax: prewarm → <bundle>` と出る。ネイティブの AppKit アプリのためにこの絞り込みを迂回しない — Office のアプリは
  `AXEnhancedUserInterface` の下でイベントの扱いを別の経路に回すので、遅くなる。
- **WebArea の発見が、WKWebView を持つアプリを昇格させる**（issue #38）。WKWebView を埋め込んだネイティブの AppKit
  アプリ（Books、Mac App Store、Slack の通知の flyout、ログイン用の web view）は `chromiumPrefixes` に無いが、walker が
  その中を降りた瞬間に `AXWebArea` を見せる。最初に見つけたときに、その bundle を `discoveredWebBundles`（session の間
  有効）に足すので、その後の activation でも wake / prewarm の経路を通る。log には、bundle ごとに 1 回
  `ax: WebArea in non-listed bundle <bid> → promoted` と出る。生きた一覧は `/tmp/perch.status`
  （`discovered-web-bundles:` の行）にも書き直すので、`perch daemon --show` で perch が何を学んだかを見られる。
  **Enhanced wake の gate をこの方法で広げるのは安全** — 観測に基づくので、Office（WebArea が無い）がそこに入ることは
  決してない。
- **Manual wake と Enhanced wake は、pid ごとの独立した latch を持つ**（`wokenPids` / `enhancedPids`）。分けてあるから、
  WebArea の発見が bundle を昇格させ、Enhanced の flip が *次の列挙で発火する* — もし両者が 1 つの latch を共有していたら
  （元の設計）、最初の activation での Manual の flip が、発見の前に pid を「woken」と印し、Enhanced の分岐は昇格した状態を
  決して見なかった。`clearRendererWake()` は、`wokenPids` ではなく `enhancedPids`（実際に flip した pid）を使って
  Enhanced を戻す。`prewarm()` は両方の latch を更新するので、後に続く `enumerate()` が二重に flip することはない。
- **AX の列挙は、5 段の filter chain を通る**（`docs/architecture.md` の "AX filter chain" を見る）: 見えている子の
  walk → 役割の許可リスト → `supportsPress` → `insideWindow`（Quartz の境界を visibleFrame に丸める） →
  `dedupNearOverlaps`。どの段も、web の外枠を持つアプリで報告された特定の壊れ方のためにある。対応するバグを確かめずに段を
  外さない。診断の行 `ax: bounds … → filter=…` は `log.line`（常に on）なので、ユーザーは `PERCH_DEBUG=1` で実行し直さずに
  `/tmp/perch.log` をバグ報告に添付できる。`ax: de-dup M → N` は `log.debug` で、5 段目が何かを落としたときだけ出る。

### scroll mode・search mode・regional mode・menu mode・ウィンドウの切り替え・emoji の選択・grid mode・vision の hint

- **どの mode も `ModeSession`**
  （[Sources/PerchAdapterMacOS/ModeSession.swift](Sources/PerchAdapterMacOS/ModeSession.swift)）で、1 回の起動につき
  1 つ作り、使い回さない。出ている mode を持つのは `CurrentMode`
  （[Sources/PerchAdapterMacOS/CurrentMode.swift](Sources/PerchAdapterMacOS/CurrentMode.swift)）で、1 つしか持たないので、mode は
  **互いに排他的** になる。hotkey、CLI の verb、chord `g`、Cmd+Shift の入り直しは、どれも `CurrentMode.enter` を通る: 出ている
  mode と同じ verb はそれを終わらせ、違う verb は切り替える。見分けるのは verb で、mode の class ではない（`--menu` と
  `--windows` はどちらも `SearchMode`）。排他や切り替えの分岐を `Controller` に書かない。mode から mode に
  移るときは、前の mode が `makeWay()` で画面から下り、キーボードは次の mode の tap が付くまで持つ: 次の mode が対象を読むのに 1 秒かかることがあり、その間のキーは次の mode の
  もの（`KeyTap.hold` / `take`）。共有の `stop()` は、`close()` の **後に** tap を外す。この順を変えない: `DragMode` の
  `close()` は mouse のボタンを放し、ボタンが押されている間はキーをアプリに届かせない。
- **`KeyTap` の callback は専用の thread で動き、key を飲み込んですぐ返す。mode が答えるのは、callback が返った後の main
  thread。** callback の中で main を待たない: 約 1 秒答えないと macOS が tap を無効にし、待っていた key をアプリに渡す。
  callback が返る前に mouse の event を post しない: click の down がアプリに届かず、修飾キーを押したまま放した button は、
  combined session の状態が down のまま残る。別の thread から post しても同じ。アプリに渡す key は、答えの後に
  post し直す。目印は書き込まない: `eventSourceUserData` は 1 度しか書けず、chord の目印が付いた key を自分のものと
  見分けられない。down を post し直した key は、up も post し直す。tap が down を受けていない key（mode に入った hotkey）の
  up は、止めずに通す。片方だけを post し直すと、次に押した hotkey が効かない。押したままの key の repeat は、
  down と同じ行き先に送る。
- **`ScrollMode` と `SearchMode` は `HintMode` と並列の mode**。この 2 つがあるのは、hint mode の
  「ラベルを打ってクリックする」UX に越えられない限界があるため: scroll はラベルを選ぶ形では表せず、クリックできるものが
  数百あるアプリ（Xcode、Logic）ではアルファベットが足りない。
- **scroll mode が合成する `CGEvent` の wheel は、focus のあるウィンドウではなく、pointer の下のウィンドウに届く**
  （本物の wheel と同じ）。focus のあるウィンドウに届ける方法は、測った限り無い: event に `location` を入れると届くが、pointer が
  そこへ動く。`postToPid` では何も動かない（2026-12-22、macOS 26.5 の TextEdit・Safari・Finder）。scroll のたびに pointer が飛ぶ形は
  採らない。`gg` / `Shift+g` は、大きな刻みを 20 回発火して
  先頭 / 末尾へ行く（macOS が scroll view の端で止める — 行き過ぎは安全で、アプリごとの AX のつなぎが要らない）。
- **search mode は、入るときに AX の列挙を cache し**、walk し直さずに、打鍵ごとにメモリの中で絞り込む。数字での解決
  （`1-9` → match[N-1]）は、**一致の一覧が空でないときだけ** 働くので、一致が無いときの数字は検索語の文字として打てる
  （"v2" / "API 3" など）。
- **regional mode（issue #34）** は hint mode の変種で、並列の mode のオブジェクトではない。
  `UIElementSource.enumerateRegions()` は、同じ AX tree を別の `WalkPolicy`（`regionalRoles` の許可リスト、枠の下限は
  既定で 200×100 — ユーザーが `[regional].min-width` / `min-height` で調整できる、`requirePress = false`）で walk し、
  `Controller.enterHints(…)` が、その結果を既存のラベル付け / オーバーレイ / dispatch の pipeline に流す。action mode の
  修飾キーはそのまま効く — Cmd → copyTitle が代表的な用途（「この記事の題をクリップボードにコピーする」）。入口は CLI の
  `perch overlay --regional` だけで、Carbon の hotkey は無い（ユーザーが Karabiner / skhd / Raycast につなぐ）。
  **共有の `enterHints` が、今後の「列挙は別、pipeline は同じ」mode のための正しい継ぎ目** — 新しい種類のたびに
  オーバーレイの経路を分岐させない。
- **menu mode（issue #52）** は `SearchMode` の変種 — filter と KeyTap は同じで、列挙（`enumerateMenu()` が
  `kAXMenuBarAttribute` を再帰的に walk する）と `SearchRenderMode`（枠の上の pill ではなく `.verticalList`。menu の項目
  は、開くまで画面上の枠を持たないため）が違う。`Controller.enterSearch(…)` が、`overlay --search` と
  `overlay --menu` の共有の継ぎ目。今後の検索系の mode（ウィンドウの切り替え、emoji の選択）は、SearchMode を分岐させずに
  そこへ差し込む。menu の項目の dispatch は、ほかのすべてと同じ `AXUIElementPerformAction(kAXPressAction)` — menu 専用の
  IPC は無い。
- **emoji の選択（issue #55）** は、AX にまったく触れない `SearchMode` の変種 — `enumerateEmoji()` は、選び抜いた
  `EmojiTable.entries`（≈400 行、純粋な Core のデータ）を、`"emoji:<glyph>"` の形の id を持ち `liveById` の項目を持たない
  `UIElement` に写す。`AXUIElementSource.act(id:.press)` は `"emoji:"` の prefix を確かめ、`typeUnicodeString(...)` で
  dispatch する — 上限が UTF16 で 20 単位の `CGEvent.keyboardSetUnicodeString` で、表のどの emoji も収まる（最も長い ZWJ
  の並びで ~11）。**合成した Cmd+V の経路に手を伸ばさない** — perch が pasteboard を汚さないことは、issue の受け入れ条件の
  1 つであり、unicode の payload の経路なら、タイミングに頼る保存と復元の曲芸なしにそれを満たせる。唯一の例外は
  `.copyTitle`（glyph を pasteboard に書く — ユーザーが明示的に求めたもの）。表は意図して選び抜いたもので、CLDR の全体
  ≈3700 ではない — ユーザーが `"I typed X and got nothing"` と報告したときに項目を足し、まとめて取り込まない。
- **Vision-OCR の hint（issue #73 / M5）** は、**AX を迂回する最後の層**。grid は、ラベルの付いたセルで座標を選ぶ。vision
  は、**文字が何と書いてあるか** で選ぶ — Apple Vision の `VNRecognizeTextRequest` が、主ディスプレイのキャプチャに OCR を
  かけ、認識した文字列ごとに `UIElement` を 1 つ出す。dispatch は、認識した重心での、合成した `CGEvent` のマウスクリック
  （AX の対象は無い — grid と同じ）。結果の id はクリックの点を直接 encode する（`"vision:<x>:<y>"`）ので、dispatch に
  side-table は要らない。Vision の `boundingBox` は、左下を原点とする画面に対する割合（0..1）で、`VisionCoords` が CG の
  frame に変える。**画面収録の TCC の許可** が要る。許可が無いと ScreenCaptureKit のキャプチャが
  失敗する。log を出して空を返すので、オーバーレイは crash せずに黙って消える。遅延は 1 回の呼び出しにつき 100-400ms —
  意図して使う `overlay --vision` の fallback としては許せるが、既定の経路にはできない。
  **vision の結果を hint の walker に統合しようとしない** — 遅延の性質も dispatch の経路も違い、混ぜると pipeline が
  混乱する。
- **grid mode（issue #66 / M4-α）** は、hint mode に見えない UI（Figma の canvas、Photoshop、web の `<canvas>`、独自描画の
  view）のための、**AX を明示的に迂回する fallback**。画面の和集合をセルに分け、合成した `UIElement`（id は
  `"grid:<r>:<c>"`、役割は `"GridCell"`）を既存の
  `Labeler.assign(...)` に流すので、アルファベットは hint mode と一致する。**dispatch は `CGEvent` のマウスイベント** で、
  `AXUIElementSource.act(...)` では **ない** — セルには AX の対象が無い。カーソルは目に見えて **飛ぶ**。これは受け入れた
  トレードオフ（上の「Mouse synthesis carve-out」を見る）。action の対応: 裸 → 左クリック、Shift → 右クリック、Cmd → 移動
  だけ（`overlay --drag` の作業のため）、Cmd+Shift → 左クリックして入り直し、操作を連ねる。
  **grid のセルを、AX を軸とする UIElement に昇格させない** — AX の層が無いことが要点であり、合成した id は印であって、
  side-table の key ではない。
- **`overlay --grid` と `overlay --rgrid` の密度**（PR #87 / #88）: `overlay --grid`（1 回で終わる）は
  `[grid].cols × [grid].rows`（既定 12×8）を使う。`overlay --rgrid`（再帰的）は、**掘り下げるどの段でも**
  `[grid].recursive-cols × .recursive-rows`（既定 **3×3**）を使う。1 段の密度が小さいので、毎回の選択が 1 文字のラベルで
  済む。`[grid].max-depth` は **1..10** に丸める（3×3 がピクセル単位の精度まで届く余地を持つように、PR #88 で 5 から上げた
  — 4K で 3⁷≈2pt のセル、軸ごとに 3¹⁰≈59k のセル）。grid mode は hint mode の `OverlayWindow` を使うので、
  theme / shape / font / border / modifier-badge と `appear` / `narrow` の effect を受け継ぐ。`match` と
  `unmatch` の effect、`unmatch` の音、アプリごとの effect の上書きは、grid では働かない。
- **grid での hold-to-peek**（PR #87）: `[overlay].peek-key`（既定 `"space"`）は、`overlay --grid` / `overlay --rgrid` でも
  働く。Space が以前持っていた「今の深さの中央をクリックする」役割は、`Return` / `KeypadEnter` だけに移したので、peek が
  確定クリックのショートカットを隠すことはない。
- **ウィンドウの切り替え（issue #54）** も `SearchMode` の変種 — 共有の `enterSearch` という同じ継ぎ目を使い、
  `enumerateWindows()` が `NSWorkspace.runningApplications` → 各 pid の `AXUIElementCreateApplication` →
  `kAXWindowsAttribute` と walk する。hint mode / menu mode と違う、adapter だけの癖が 2 つある:
  - **dispatch は役割で分かれる。** `AXUIElementSource.act(id:as:)` は `kAXRoleAttribute == "AXWindow"` を確かめ、
    `.press` / `.pressContinuous` を `kAXRaiseAction` と、所有する側の `NSRunningApplication.activate()` に通す。
    ウィンドウへの `kAXPressAction` は、たいてい何もしない — press の経路を再び入れない。
  - **`.copyTitle` はラベルの cache を使う。** `customLabelById` は、`enumerateWindows()` が組み立てた
    `"<App> — <Window Title>"` を保存する。`act(id:.copyTitle)` は、生きた `kAXTitleAttribute` に落ちる前にそれを読む。
    どの列挙（`prepareWalkRoot`、`enumerateMenu`、`enumerateWindows`）でも先頭で空にするので、前のウィンドウの mode の
    session で組み立てた古い文字列が、後の、ウィンドウでない copyTitle に漏れることはない。

  アプリは `.activationPolicy == .regular` に絞るので、UI の無い背景のツール（ユーザーが切り替えられるウィンドウを持たない
  もの）が一覧を膨らませることはない。アプリごとの除外は、hint mode と同じ設定項目の `[exclude].apps` が受け持つ。

### log

- **`log` は sill の LogKit の logger** で、[`Sources/PerchCore/Logging.swift`](Sources/PerchCore/Logging.swift) で 1 度
  だけ宣言する（`public let log = Log(app: "perch")`）ので、Adapter と App のどちらの module も、層の規則を破らずに届く。
  段階は 2 つ: `log.line`（常に on）と `log.debug`（環境変数 `PERCH_DEBUG` が起動時に設定されている間だけ — launcher が設定
  する。brew での起動や直接の起動は静かなまま）。2 つ目の logger や `--debug` の flag を足さない。
- **どちらも `/tmp/perch.log` に書く**。`PERCH_DEBUG` は stderr にも写すので、foreground で動かすユーザーはイベントをその場で
  見られる。行の形は `<ISO-8601 time> message`、debug の行は `<time> DEBUG message`。
- AX の walk の hot path では **`log.debug` を惜しまず使う**。message は autoclosure なので、無効な呼び出しのコストは bool の
  検査 1 回だけで、文字列は決して組み立てない。深いウィンドウの AX の walk では、再帰ごとの log を省く — gate があっても
  コストが積み上がる。

### debug — 動いている daemon を Claude Code が観察する方法

perch は **headless**（`LSUIElement`、Dock のアイコンも menubar の項目も無い）。agent は「画面を見て」何をしているかを知る
ことができない — だから daemon は、端末だけですべて debug できるように作ってある。

**早見表**: [docs/debugging.md](docs/debugging.md) に、作業の流れの全体と log の形式の参照がある。
[docs/troubleshooting.md](docs/troubleshooting.md) に、M1 の修正の波が生んだ「このバグの兆候 → あの直し」の項目の一覧がある。

5 秒の切り分け:

1. **`./run.sh`** — build し直し、前の daemon を止め、`Perch-dev.app`（bundle id は
   `com.perch.perch.dev` で、TCC の許可が brew で入れた Perch.app と衝突しない）を入れて起動し、log を tail する。起動した
   アプリには `PERCH_DEBUG=1` を設定するので、debug の跡が出る。開発の loop の入口はこれ 1 つで、実行するのは repo の
   contributor だけ。エンドユーザーは `brew install` する。既定が dev なのは、実際に毎日呼ぶのがそれだから。
   `./run.sh --no-tail` は tail を省く。`./run.sh --release` は、公開前の検証のために本番用の bundle を build する。
2. **`perch config --doctor`** — macOS / accessibility / 設定 / daemon / 画面 / 最前面のアプリ / log ファイル。どの行もバグ
   報告に使える情報で、出力全体のコピーが、切り分けに最も役立つ添付になる。
3. **`perch ax --dump`** — 今の最前面のアプリで、perch がラベルを付ける AX の要素をすべて出力する。見えない要素が dump に
   あれば、バグはラベルの割り当てかオーバーレイの描画にある。無ければ、バグは AX の walk か filter chain にある。
4. **`perch ax --tree`** — focus のあるウィンドウの **生の** AX tree（深さ優先、filter の前）を出力する。hint があるはずの
   場所で `ax --dump` が何も出さないときに使う — 最も多いのは web の外枠（Chrome / Electron / WKWebView）で、AX の backend が
   まだ見せていないために、要素が filter chain に届いてすらいない場合。`*WEB*` の印を探し、その下を調べる。walker は印を
   越えると深さの上限を引き上げるので、web area の 40+ 段下の葉も dump に届く。
5. **`perch ax --regions`** — `ax --dump` と同じ形で、`perch overlay --regional`（issue #34）のためのもの。今の
   `[regional].min-width / min-height` の下限を当てた上で、regional mode がラベルを付ける大きな container を並べる。特定の
   アプリに合わせて下限を調整するのに役立つ（「Books で何にもラベルが付かない」→ 下限を下げる。「GitHub で一覧の項目すべてに
   ラベルが付く」→ 上げる）。

hint を押して成功すると、`/tmp/perch.log` に次の跡が残る:

```
hotkey: bound shift+space
ax: bounds cg=(…) ax=(…) → filter=(…)
ax: enumerated N hint(s) in <bundle-id>
activate: N hint(s)
dispatch: AXPress ok → id=<pid>:<seq>
```

欠けている行が、失敗を 1 つの段に絞り込む（hotkey → filter / AX の列挙 → ラベル付け → dispatch）。

**build し直した後の AX の許可**: `swift build` は binary に ad-hoc で署名し直すので、Accessibility の許可が落ちることが
ある。症状は、`perch config --doctor` の `✗  Accessibility  not granted` か、ユーザーが「hint が出なくなった」と報告して
いる間に `/tmp/perch.log` のすべての AX の呼び出しに出る `kAXErrorAPIDisabled`（-25211）。恒久的な直し方:
`./setup-signing-cert.sh` を 1 回実行する。`./package.sh`（`./run.sh` が呼ぶ）は、その identity で
Perch.app / Perch-dev.app に署名するので、TCC は許可を変わらない証明書に結び付け、許可はその後の build をまたいで残る。
`perch config --doctor`（Daemon の行が、`/tmp/perch.lock` を持つ pid を示す）で何が動いているかを確かめ、起動し直す前に
`./stop.sh` で余分な instance を片付ける。

### bundle と署名

- **bundle id は `com.perch.perch`**（[Info.plist](Info.plist) で設定）。TCC は Accessibility の許可を署名の identity に
  結び付けるので、ad-hoc の署名では build のたびに許可を失う。[setup-signing-cert.sh](setup-signing-cert.sh) が永続する
  自己署名の証明書を作るので、許可は build をまたいで残る。[package.sh](package.sh) は `Perch.app` を組み立て、その
  identity で署名する（`--dev` → `Perch-dev.app` / `com.perch.perch.dev` で、TCC を衝突させずに Homebrew で入れたものと
  共存する）。stroke / facet と同じパターン。
- **`package.sh` と `setup-signing-cert.sh` は、fleet-sync が配る正本の写しである**。直すときは、
  `akira-toriyama/.github` の `fleet/` にある同じ名前の file を変える。どうしてその形なのかは、script のコメントに
  ある。perch の値は [app.vars](app.vars) に書く: bundle の名前は `APP`、icon は `ICON`、identity の名前は
  `SIGNING_CN`。
- **Homebrew の formula は、常に ad-hoc で署名する。** formula の中で `setup-signing-cert.sh` を呼ぶ形に戻さない: install は
  login keychain に届かない。build の sandbox が keychain を拒み、`HOME` は一時 directory になる。どちらか 1 つだけでも script は
  exit 1 になり、利用者が先に identity を作っておいても変わらない（2026-12-22 に Tart VM の macOS 26.5、Homebrew 7.0.22 で測定。
  homebrew-tap#41）。formula は script を `share/perch/` に入れるだけで、利用者が端末で 1 回実行し、install と upgrade の
  たびに `codesign` で署名し直す。手順は formula の caveats にある。
- **`LSUIElement = true`** — Dock のアイコンも menubar の項目も無い。daemon は、hotkey が発火するまで見えないように作って
  ある。

### CLI の面

- **文法の表は 1 つ**: コマンドラインの全体が [Sources/PerchApp/PerchCLI.swift](Sources/PerchApp/PerchCLI.swift) の
  `PerchCLI.grammar` で、sill の `CLIKit.Grammar` である（sill の `docs/clikit.md`）。形は
  `perch <domain> --<verb> [--<modifier> VALUE]`（yabai 風）で、domain は 4 つ: `config` / `ax`（単独で動く）と `overlay` /
  `daemon`（動いている daemon が要る。無ければ exit `3`）。CLIKit は、argv の解決のしかた、走る handler、`--help`（全体と
  `perch <domain> --help`）、`--version` / `-V`、すべての usage error、EXIT CODES の block を、この表から導く — そのどれも
  **決して** 手で書かず、`if argv.contains(...)` を決して足さない: 表に `Verb` / `Modifier` を足す。各 domain が取る verb は
  ちょうど **1 つ**。2 つ目の verb、2 度渡した flag、domain の外の flag、verb が挙げていない modifier は、`perch: …` の 1 行を
  出して exit `2` になる（Rule of Repair — 黙った fallback は無い）。`overlay --theme NAME` は **単独で使える modifier**:
  単独なら上書きを設定し、overlay の verb と一緒なら、verb の通知の `userInfo` に載せる（`ControlRequest`）。通知を 2 つに
  分けない: CLI はすぐに exit するので、2 つ目は届かないことが多い。裸の `perch` は agent を動かす。`--debug` の flag は
  無い — 詳細な log は環境変数 `PERCH_DEBUG`。
- **handler は `CLIKit.Outcome` を返す**。出力して exit することは決してしない: `PerchApp.main` がそれを、CLI のただ 1 つの
  exit の場所である `CLIKit.finish` に渡す。だから `Tests/PerchAppTests` は、すべての経路を解決し、daemon の要らない handler を
  すべて実行できる。新しい handler もこの形を保つ。exit code は family の下限: `0` は ok、`1` はコマンドの失敗、`2` は usage
  だけ、`3` は daemon が無いときだけ。
- **wire の語彙は `ControlCommand`**（[Sources/PerchApp/Control.swift](Sources/PerchApp/Control.swift)）: 各 case の
  `rawValue` が、凍結した DNC の文字列。CLI の verb は `--<rawValue>` で、`Controller.handleControl` が網羅的に switch する。
  新しい mode = case 1 つ + `OverlayMode` の行 1 つ + そこで compiler が求める Controller の分岐 + README の行 1 つ
  （`CLIGrammarTests.theReadmeNamesEveryVerb` が README を検査する）。
- **`config --doctor`** は、[Sources/PerchApp/Doctor.swift](Sources/PerchApp/Doctor.swift) が組み立てる sill の
  `CLIKit.DoctorReport`: `Doctor.Facts.gather()` が machine を読み、`Doctor.report(_:)` はその純粋関数。判定（失敗なら
  exit 1）は、Accessibility と、解析できないか schema に反する config.toml。残り（無い設定ファイル、daemon、hotkey、画面、
  最前面のアプリ、log）は事実。`--json` は同じ report を JSON で出力する。
- **`overlay` の verb は、グローバルな hotkey を CLI に広げたもの** で、`daemon --reload` と同じ DNC の channel で送る。これがあるので、perch に組み込みの Carbon の hotkey を手放さずに、
  Karabiner / skhd / Raycast の script コマンドからどの mode でも起動でき、shell script からの起動も安く済む。mode が出ている間に、
  その mode の verb をもう一度呼ぶと cancel になる（`overlay --cancel` と同じ経路）。
  これらを 2 つ目の IPC の仕組みに分けて流さない — 観測者は `installControlObserver` 1 つだけ。
- **daemon とその CLI は `PerchApp.link` で出会う**。sill の `DaemonKit.DaemonLink`
  （[Sources/PerchApp/Control.swift](Sources/PerchApp/Control.swift)、sill の `docs/daemon-link.md`）である。生存の確認は lock で
  行い、プロセスの検索では決して行わない: `runServer` は、何よりも先に `/tmp/perch.lock` を取り（`flock`。どう終わるにせよ、
  プロセスが終わるまで持つ）、2 つ目の daemon は、それを持つ pid を示して exit `1` になる。`overlay` / `daemon` の verb はどれも、
  まず lock に尋ね（`requireRunning`）、誰も持っていなければ family の message を出して exit `3` になる — 答えは、daemon の
  起動のしかた（brew の symlink、bundle、SwiftPM の build）に左右されない。`pgrep` を復活させない。
- **`daemon --reload` / `daemon --quit` は、動いている daemon と Distributed Notification Center で話す**
  （`com.perch.app.control`、凍結）。link の `post` を通し、`Controller.installControlObserver` が link のただ 1 つの
  `observe` — stroke / facet と同じパターン。別の IPC を発明しない。
- **`daemon --show` は逆向きの一方通行**: DNC は返信できないので、daemon は、起動 / reload / hint を押すたびに小さな status
  ファイル（`/tmp/perch.status`、link の `statusPath`）を書き直し、`daemon --show` がそれを出力する — ただし、daemon が lock を
  持っている間だけ。ファイルは daemon より長く残るため。
- **新しい flag を足すときの CLI の面の慣習** — 設定の規則と同じ形（メモリ `user-collaboration-style`）:
  - **主流のスタイルを優先する。** 面の形は `perch <domain> --<verb> [--<modifier> VALUE]`。verb は裸の `--<name>` で、
    値を取る flag は `overlay --theme NAME` ただ 1 つ（空白で区切った文字列で、`--theme=NAME` とは決して書かない） — その場
    限りの上書きをユーザーに渡すので、元が取れている。本当の必要が無いのに、値を取る *2 つ目の* verb、`--<verb>-<noun>` の
    スタイル、位置引数を持ち込まない。mode の入口は常に `overlay --<mode-name>`（`--enter-<mode>` / `--start-<mode>` のような
    儀式は無い）。
  - **family の既存の名付けに合わせる。** AX の診断は `ax` の domain にある（`ax --dump` / `ax --tree` / `ax --regions`）。mode
    の入口は、`overlay` の下の裸の名詞（`overlay --grid` / `overlay --vision`）。daemon を制御する verb は、`daemon` の下の
    裸の命令形（`daemon --reload` / `daemon --quit`） — `overlay --cancel` は mode の cancel の経路を映す。新しい verb を発明する
    前に、合う domain と family を選ぶ。
  - **一貫性が得られるなら、破壊的な改名をしてよい。** 設定項目の規則と同じ姿勢（ユーザーが繰り返した「破壊的変更は OK —
    一貫性のほうが大事」）。認識できない flag は、"did you mean …?" の hint を添えて exit `2` になる — typo を許す fallback は
    無く、CLIKit に alias も無い — ので、改名は初めから目立つ。改名は README の行と同じ PR で入れ、release notes に書く。
  - **入れ子の flag の形は使わない**（`--overlay.theme=<name>`、`--effect:appear=<kind>`）。入れ子の設定項目の正しい面は TOML の
    ファイルで、CLI は *mode* と *その場限りの session の上書き*（`overlay --theme NAME`）のためのもの。入れ子にしたくなったら、
    TOML の設定項目を足して reload し、CLI の名前空間を発明しない。

## 慣習

- **commit メッセージ**: 文法の正本は [glyph.toml](glyph.toml) — `<:code:>[(<scope>)]<sigil> <subject>`。sigil は必須で、
  version を決めるのは sigil だけ。shortcode は `glyph emoji` で選ぶ。Conventional の `<type>(scope):` は lint が拒む。
  手元の hook は、clone ごとに 1 回入れる: `glyph hook install`。
- **docs は英語だけで書き、コードを先にする** — fleet の
  [doc-consistency policy](https://github.com/akira-toriyama/.github/blob/main/docs/doc-consistency-policy.md) に従う（翻訳を
  保存しない — 日本語の読み手は、英語の docs を必要なときに訳す。事実はコードと CLI にあり、docs はそれを指す）。
- **release と formula**: 手順の正本は、hub の
  [docs/app-release.md](https://github.com/akira-toriyama/.github/blob/main/docs/app-release.md)。perch の formula は
  [packaging/homebrew/perch.rb](packaging/homebrew/perch.rb) で直す。tap の `Formula/perch.rb` はその写し。
- ソースを編集した後は、turn を終える前に **`swift build` が通らなければならない**。

## 参考資料

perch の API とアーキテクチャの決定に影響した外部の資料。将来の contributor（人間でも AI でも）が何も知らずに repo を開き直しても
理由が残るように、ここに置く。

小節は **広い → 狭い / 言語に依らない → 言語に固有** の順に並べる（メモリ `external-reference-selection` の、適用の優先順位の
規則）。どの項目にも `(reviewed YYYY-MM-DD)` を付け、鮮度が一目で分かるようにする。6+ か月空いたら確かめ直し、確かめたら日付を
更新する。

### アーキテクチャ

- [facet's CLAUDE.md → References → Architecture](https://github.com/akira-toriyama/facet/blob/main/CLAUDE.md) を見る
  *(reviewed 2026-05-24)* — hexagonal / Clean Architecture / DDD の同じ文献がここにも当てはまる。ここに並べ直さない。
- [stroke's CLAUDE.md → References](https://github.com/akira-toriyama/stroke/blob/main/CLAUDE.md) を見る
  *(reviewed 2026-05-24)* — perch が構造を最も直接に写しているプロジェクト（単一画面のオーバーレイ + AX の dispatch +
  config.toml の daemon）。構造の問い（「X はどこに置くべきか」）が出たら、まずそこに当たる。

### macOS / Apple

- [Accessibility API — AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement_h)
  *(reviewed 2026-05-24)* — perch の要となる API。`AXUIElementCopyAttributeValue` が AX tree を walk する。再帰の辺は
  `kAXChildren`。`AXUIElementPerformAction(_, kAXPressAction)` がクリックを発火する。
- [AXIsProcessTrustedWithOptions](https://developer.apple.com/documentation/applicationservices/1462089-axisprocesstrustedwithoptions)
  *(reviewed 2026-05-24)* — `AXTrust.ensureTrusted()` が使う、prompt を出して確かめる API。注意: option の key は、Swift 6 の
  「reference to var」の診断を避けるために、グローバルの symbol `kAXTrustedCheckOptionPrompt` ではなく、文書化された文字列
  リテラル（`"AXTrustedCheckOptionPrompt"`）で参照する。
- [Carbon Event Manager — RegisterEventHotKey](https://developer.apple.com/documentation/coreservices/1567440-registereventhotkey)
  *(reviewed 2026-05-24)* — 元のキー入力を飲み込む、現代の AppKit の同等品は無い。本格的な launcher（Raycast、Alfred、
  Hammerspoon）は、どれもこの同じ API を使う。`HotkeyMonitor.swift` を見る。
- [Quartz Event Services — CGEventTap](https://developer.apple.com/documentation/coregraphics/quartz_event_services)
  *(reviewed 2026-05-24)* — **オーバーレイの中** でのキーの捕捉に perch が使う、session の段の event tap
  （`KeyTap.swift`）。callback から `nil` を返すとイベントを飲み込むので、打った hint の文字が、focus のあるテキスト欄に漏れない。
  stroke がマウスの tap に使うのと同じ仕組みで、`tapDisabledByTimeout`/`UserInput` の自己修復のパターンも引き継ぐ。
- [NSPanel — non-activating panel](https://developer.apple.com/documentation/appkit/nspanel/styleemask/nonactivatingpanel)
  *(reviewed 2026-05-24)* — perch が最前面のアプリから focus を取らずにオーバーレイを描ける style mask（だから
  `AXUIElementPerformAction` が正しいウィンドウに解決される）。
- [Hardened Runtime / Code Signing](https://developer.apple.com/documentation/security/hardened_runtime)
  *(reviewed 2026-05-24)* — stroke / facet が書いているのと同じ、TCC の Accessibility の許可の問題。永続する自己署名の
  identity が、build をまたいで許可を安定させる。

### 形式と慣習

- [TOML 1.0.0 spec](https://toml.io/en/v1.0.0)
  *(reviewed 2026-05-24)* — config.toml の形式。解析するのは、sill の `ConfigFile` の下にある swift-toml-edit。
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
  *(reviewed 2026-07-20)* — **引退した祖先** で、由来を示すためだけに残す。その `<type>(<scope>)<!>: <subject>` の形は、
  glyph の lint が拒む（慣習の節を見る）。
- [Gitmoji](https://gitmoji.dev/)
  *(reviewed 2026-07-20)* — 先頭の `:code:` を選ぶ元の語彙。どの code を選ぶかは `glyph emoji` に、どの bump になるかは
  code ではなく sigil にある。ここに並べ直さず、code を引退した `feat` / `fix` の語に対応付け直さない。文章の規則は、アカウント
  全体の [CONTRIBUTING.md](https://github.com/akira-toriyama/.github/blob/main/CONTRIBUTING.md) にある。CI が
  `commit-lint.yml` で強制する。

### CLI の設計

- [facet's CLAUDE.md → References → CLI design](https://github.com/akira-toriyama/facet/blob/main/CLAUDE.md) を見る
  *(reviewed 2026-05-24)* — POSIX の utility の慣習、Art of Unix Programming の *Rule of Repair*（目立つ形で即座に失敗し、黙った
  fallback は決してしない）、clig.dev。perch の exit code の分け方（0 / 1 / 2 / 3）は、そこに直接対応する。ここに並べ直さない。

### Swift / Apple

- [Swift 6 Migration Guide](https://www.swift.org/migration/documentation/migrationguide/)
  *(reviewed 2026-05-24)* — strict concurrency への移行のパターン（`Sendable`、`@MainActor` の isolation、移り方のパターン）。
  `HotkeyMonitor` の Carbon の callback を `Controller.run(.activate)` につなぐときに参照した（C の trampoline →
  `Task { @MainActor in ... }` で移るパターン）。
- [Swift Package Manager docs](https://www.swift.org/documentation/package-manager/)
  *(reviewed 2026-05-24)* — `Package.swift` の manifest、target / product / test-target の宣言。module か test target を足すときに
  使う（新しい `Sources/Perch*` のディレクトリには対応する `.target` の項目が、新しい `Tests/Perch*Tests` には `.testTarget` が
  要る）。

### GitHub / CI

- [GitHub Docs](https://docs.github.com/en)
  *(reviewed 2026-05-24)* — この repo が実際に触れるものの、第一の参照先: `gh` CLI、Actions の workflow の構文、release の draft、
  branch protection、fine-grained PAT の scope。stroke と facet の CLAUDE.md が使う入口の写し。

### 着想

- [Vimium (philc)](https://github.com/philc/vimium)
  *(reviewed 2026-05-24)* — 「f ですべてのリンクにラベルを付ける」vim 風 navigator の元祖（Chrome の拡張機能）。
  `Labeler.swift` の、1 文字のラベルと 2 文字の prefix が互いに素という不変条件は、Vimium が使うのと同じ工夫。
- [Surfingkeys (brookhong)](https://github.com/brookhong/Surfingkeys)
  *(reviewed 2026-06-04)* — ブラウザの中の vim 風の hint mode で、DOM に基づく（AX ではない）。UI の慣習は持ち込めるが、継ぎ目は
  持ち込めない。参照として役立つもの: 領域の hint（roadmap の M3、"Regional Hints" / `L`）、続けてたどる mode（ラベル →
  クリック → またラベル。hotkey を押し直さずに一覧を処理する）、重なった hint を修飾キーで区別する方法（Shift で、重なった候補を
  入れ替える）。AX に基づく Mac の経路には、vimac / Homerow のほうが近い参照になる — ここでの Surfingkeys の価値は、キーボード
  操作の UX にあり、要素を列挙する仕組みには無い。

## 共有ライブラリ（atelier）

このアプリは、swift のアプリ family の共有ライブラリの上に乗る（計画:
[atelier](https://github.com/akira-toriyama/atelier)）。共有ライブラリが持つ責務は **ライブラリの側で拡張し、ここで再実装する
ことは決してしない**（目指すところ: 「facet の theme を真似して」と二度と言わない）。module → target の正確なつなぎ方の正本は
[Package.swift](Package.swift)。

- **[sill](https://github.com/akira-toriyama/sill)** — 共有の theming / CLI の土台。設計 →
  [`docs/DESIGN.md`](https://github.com/akira-toriyama/sill/blob/main/docs/DESIGN.md)。perch が使うもの: `Palette`（theme の
  カタログ） / `PaletteKit`（spec → `NSColor` の resolver） / `ThemeKitUI`
  （オーバーレイの窓 `OverlayShell`、pill の `ThemedPillCanvasView`、blur の `ThemedBackdropView`） / `Effects`（pill の動きと
  粒子の式、枠の cycle） / `Motion`（動きの曲線） / `CLIKit`（コマンドラインの文法） /
  `ConfigSchema`（config.toml の読み込み・decode・検証・schema） / `LogKit`（logger の `log`） / `FileWatch`（設定の hot reload） / `DaemonKit`（daemon と
  その CLI をつなぐ link: lock、DNC の post、status ファイル） / `ScreenCoords`（CG の座標 ⇔ AppKit の座標） /
  `Glob`（`[exclude].apps` の照合）。
- **[swift-toml-edit](https://github.com/akira-toriyama/swift-toml-edit)** — family で唯一の TOML 実装（`Toml` module、toml_edit の
  Swift への移植）。perch は sill を通して使い、直接は依存しない。

**自己完結しない — 共有の候補は PR で sill に出す**: アプリの側で実装する前に、「これは 2+ のアプリで重複することになるか」と
問う — なるなら、sill への PR を検討する（一般化のしすぎもしない。負債ゼロ ≠ 何でも共有する）。

## roadmap の board（GitHub Projects）

issue の扱い（集約した Project「roadmap」#5、既定の lane である Inbox、Status の流れ、`Closes #N`）は、family 全体の方針。正本 →
https://github.com/akira-toriyama/atelier/blob/main/docs/roadmap-board.md
