// World — ゲームの状態そのものと、次の状態を作る規則（すべて純粋）。
// 夜の廊下をマス目づたいに歩く。板壁は通れないが、床のぬけた穴は入れてしまう — 踏んだら落ちる。
// 廊下の端の出口を踏むと別の廊下へ移る。
// 歩きは 1 マスを「じわじわ渡る」— 押しっぱなしなら渡り終えた拍で次の一歩へ続く（立ち止まらない）。
// 1 マスにかける時間と歩きのコマ送りは RPGツクール2000 と同じ数え方（KindDoc が秒へ読み替える）。
// 部屋のデータは MapDoc（1 ファイル = 1 部屋）、始まりと文言は GameDoc、手触りは KindDoc —
// 実行中の状態はこの World だけが持つ。
//
// 場面の移り変わり（Phase）:
//
//     Title ──決定(confirm)──▶ Play ──穴を踏む(arrive)──▶ Fallen
//                               ▲                          │
//                               └────決定(confirm)─────────┘
//
// 遷移を起こす関数の doc には [遷移: X→Y] を付けてある（探すときの目印）。
//
// Doc が壊れていても止まらない（fail-open の 3 段）:
//   読めない → 既定値で起動（Controls.loadDocs / *Doc.defaults）
//   一部が欠け → その欄だけ既定値（fromJson が欄ごとに拾う）
//   型が違う   → その欄は既定値のまま（数を入れる欄に文字 等）
// だからプレイヤーの前でクラッシュしない。編集ミスは既定に倒れて遊びは続く。
mod World {

    /// いま画面が何をしているか。Title = 表紙（決定で歩き出す）、Play = 廊下を歩いている、
    /// Fallen = 穴に落ちた（決定でもう一度はじめから）。
    pub enum Phase with Eq, ToString {
        case Title
        case Play
        case Fallen
    }

    /// 起動時に読む Doc の束（Main と Bake が同じ形で組む）。
    pub type alias Docs = {
        game = GameDoc.Doc,
        rooms = List[MapDoc.Doc],
        kind = KindDoc.Doc,
        theme = ThemeDoc.Doc,
        floor = FloorDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        terrain = TerrainDoc.Doc,
        sfxTune = { master = Float64, sounds = Map[String, SfxTuneDoc.Tune] },
        scenes = List[CutsceneDoc.Doc]
    }

    /// 漂っている人魂。cell / prev / moveT は女の子と同じ「1 マスを渡る」表し方、
    /// restGauge = 次の一歩まで留まる残り秒、hops = 何度目の一歩か（次に行く向きを決める種）、
    /// heading = 向かい先（イベントシーンが指す目的のマス。None なら気の向くまま漂う。
    /// 向かっている間は休まず、着いたら消える — 動きの規則は World のここ 1 箇所）。
    pub type alias Soul = {
        cell = Grid.Cell,
        prev = Grid.Cell,
        moveT = Float64,
        restGauge = Float64,
        hops = Int32,
        heading = Option[Grid.Cell]
    }

    /// ゲームの状態。map = いま居る部屋（部屋の id はここから引く。どの部屋かの唯一の権威）、
    /// girl = 渡り先のマス、prev = 渡り始めたマス、moveT = 渡り具合（0 = 出たところ、
    /// 1 = 着いた＝止まっている）、facing = 向き、steps = 歩いたマス数、
    /// walking = いま足を動かしているか、walkClock = 移動とは独立した歩行コマの時計、
    /// elapsed = 起動からの秒（炎の揺らぎと時計の針に使う）、
    /// held = 持ち物の名前（懐中電灯も鍵も同じ袋に入る）、
    /// fired = もう起きた仕掛けの名札（物をくれない、言葉だけの一度きりの行のため）。
    pub type alias World = {
        game = GameDoc.Doc,
        rooms = List[MapDoc.Doc],
        kind = KindDoc.Doc,
        theme = ThemeDoc.Doc,
        floor = FloorDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        terrain = TerrainDoc.Doc,
        sfxTune = { master = Float64, sounds = Map[String, SfxTuneDoc.Tune] },
        // ドット絵をテーマの色で解決して 1 枚に焼いたアトラスと、その中身の指紋。
        // 描くときは 1 体 = 1 クアッドになる（矩形の列より速い）。絵か色票が変わったら焼き直す。
        pxAtlas = PxSpriteAtlas.Baked,
        pxAtlasGen = Int32,
        phase = Phase,
        map = MapDoc.Doc,
        girl = Grid.Cell,
        prev = Grid.Cell,
        moveT = Float64,
        facing = Dir4.Dir4,
        steps = Int32,
        walking = Bool,
        walkClock = Float64,
        risen = Bool,
        wakeClock = Float64,
        openingSaid = Bool,
        held = Set[String],
        fired = Set[String],
        unlocked = Set[String],
        torchLit = Bool,
        torchClock = Float64,
        elapsed = Float64,
        pianoVolume = Float64,
        sfxBaked = String,
        soul = Option[Soul],
        dialog = UiDialog.Dialog,
        spoken = Int32,
        // カメラの注視点（盤の中の px 座標）。None なら従来どおり主人公を追う。
        // イベントシーン（Cutscene）がカット割りのために差す口で、遊びの規則は触らない。
        gaze = Option[Vec2.Vec2],
        // 暗転の幕の濃さ（0 = 無し、1 = 真っ黒。すべての上に掛かる）。
        // これもイベントシーンの口 — 遊びの間は 0 のままで、画面には影も出ない。
        curtain = Float64,
        // 女の子の向かい先（イベントシーンが指す目的のマス）。押しっぱなしの入力と同じ
        // 規則で 1 歩ずつ歩き、着いたら消える。遊びの間は None のまま。
        heading = Option[Grid.Cell],
        // 読み込んだイベントシーンの束と、演じている最中のシーンの進行状態。
        // 進行を回すのは Director（World は状態を運ぶだけ — 演じ方は知らない）。
        scenes = List[CutsceneDoc.Doc],
        scene = Option[SceneSeq.State[CutsceneDoc.Guarded, Cutscene.Progress]],
        // シーン開始の合図（始めたいシーンの id。空なら無し）。begin が GameDoc の
        // prologue から立て、Director が拾って演じ始める。
        cue = String,
        // 白い瞬き・画面の揺れの残り秒（イベントシーンの口。0 なら画面には影も出ない）。
        flash = Float64,
        quake = Float64,
        // 直前に演じ終えたシーンの報せ（飛ばしたカットとその理由。無ければ空）。
        // Director.settle が格納し、SceneNotes.step が debug/ に書き出す —
        // 実機でも脚本の誤りが無音で消えないため。
        sceneNotes = List[String],
        sceneNotesWritten = String,
        activeDocsWritten = String
    }

    // ── 盤の寸法（RPGツクール2000 と同じ規格。project.json と同じ値） ──

    pub def width(): Float64 = 320.0
    pub def height(): Float64 = 240.0

    /// マスの 1 辺（px）。20×15 マスで画面がちょうど埋まる。
    pub def tileSize(): Float64 = 16.0

    pub def terrainPath(): String = "assets/kaidan.terrain.json"

    /// ゲーム開始時の状態。表紙から始まる。
    pub def initial(docs: Docs): World =
        { game = docs#game, rooms = docs#rooms, kind = docs#kind, theme = docs#theme,
          floor = docs#floor, sprites = docs#sprites, terrain = docs#terrain, sfxTune = docs#sfxTune,
          pxAtlas = bakeAtlas(docs#sprites, docs#theme), pxAtlasGen = 0,
          phase = Phase.Title,
          map = Rooms.byIdOrFirst(docs#rooms, docs#game#startRoom),
          girl = docs#game#start, prev = docs#game#start, moveT = 1.0,
          facing = Dir4.Down, steps = 0, walking = false, walkClock = 0.0,
          risen = false, wakeClock = 0.0, openingSaid = false,
          held = Set.empty(), fired = Set.empty(), unlocked = Set.empty(),
          torchLit = false, torchClock = 0.0,
          elapsed = 0.0,
          pianoVolume = 0.0,
          sfxBaked = "",
          soul = soulOf(Rooms.byIdOrFirst(docs#rooms, docs#game#startRoom), docs#kind,
                        Set.empty()),
          dialog = UiDialog.closed(), spoken = 0,
          gaze = None, curtain = 0.0,
          heading = None, flash = 0.0, quake = 0.0,
          scenes = docs#scenes, scene = None, cue = "",
          sceneNotes = Nil, sceneNotesWritten = "",
          activeDocsWritten = "" }

    /// ドット絵をテーマの色で解決して 1 枚のアトラスに焼く（純粋）。
    /// これがあると PxSprite.drawQuad が使えて、1 体が画素ごとの矩形の列ではなく
    /// 1 枚のクアッドになる — 机や椅子が並ぶ教室で 1 秒あたりのコマ数が落ちない。
    def bakeAtlas(sprites: PxSpriteDoc.Doc, theme: ThemeDoc.Doc): PxSpriteAtlas.Baked =
        PxSpriteAtlas.bake(sprites, key -> ThemeDoc.resolver(theme, key))

    /// 焼いたアトラスを引くときの名前（実機のテクスチャ名 = 焼きの PNG 名）。
    pub def atlasName(): String = "pxatlas"

    /// アトラスの中身を決める入力の指紋。焼き直すたびに変わるので、
    /// 同じあいだは GPU へ上げ直さない（App.withSpriteAtlases の約束）。
    pub def atlasKey(w: World): String = "gen${w#pxAtlasGen}"

    /// 部屋の宣言から人魂を起こす。宣言が無ければ居ない。
    /// **道をふさぐ人魂（needs）は、その鍵を持っていればもう居ない** — 退いたことを
    /// 状態に覚えず持ち物から導く（導出できる値は World に置かない）。
    /// 部屋へ入り直したときも同じ判断が働くので、開けた道が閉じ直すことはない。
    pub def soulOf(room: MapDoc.Doc, kind: KindDoc.Doc, held: Set[String]): Option[Soul] =
        room#soul |> Option.filter(declared -> not stepsAside(declared#needs, held))
                  |> Option.map(declared ->
            { cell = declared#cell, prev = declared#cell, moveT = 1.0,
              restGauge = kind#soulRest, hops = 0, heading = None })

    /// シーンの口（イベントシーンだけが触る演出の欄）をぜんぶ仕舞う:
    /// 注視は追従へ、幕は上げ、向かい先は消し、瞬きと揺れは止める。
    /// begin・stagedAt・withScenes・Director.settle が同じ列を写経しないための唯一の畳み方 —
    /// 口が増えたらここへ 1 行足せば、仕舞い忘れの箇所が生まれない。
    /// （initial だけはレコードを丸ごと組むので、ここを通れない — 同じ値を並べている。）
    pub def restStage(w: World): World =
        { gaze = None, curtain = 0.0, heading = None, flash = 0.0, quake = 0.0 | w }

    /// 出発点に置き直す（表紙から始めるとき・落ちたあと・部屋の Doc を差し替えたとき）。
    /// はじめの部屋のはじめのマスに立ち、こちらを向く。[遷移: Title→Play / Fallen→Play]
    /// 立った瞬間に女の子がひとりごとを言う（GameDoc#opening）— 廊下に投げ出された不安が
    /// 先に来るので、歩き出す前に言わせる。言葉が出ているあいだは足が止まる（talking の規則）。
    def begin(w: World): World =
        let room = Rooms.byIdOrFirst(w#rooms, w#game#startRoom);
        restStage(
            { phase = Phase.Play,
              map = room,
              girl = w#game#start, prev = w#game#start, moveT = 1.0,
              facing = Dir4.Down, steps = 0, walking = false, walkClock = 0.0,
              risen = List.isEmpty(w#game#opening), wakeClock = 0.0, openingSaid = false,
              held = Set.empty(), fired = Set.empty(), unlocked = Set.empty(),
              torchLit = false, torchClock = 0.0,
              soul = soulOf(room, w#kind, Set.empty()), dialog = UiDialog.closed(), spoken = 0,
              scene = None, cue = w#game#prologue | w })

    /// イベントシーン（Cutscene）の始まりの状態に置く。部屋・立ちマス・向きを合わせ、
    /// **目覚めの振り付けを済ませた歩ける状態**（risen / openingSaid）で始める。
    /// この関数が World に居るのは、risen や openingSaid が「目覚め演出の内臓」だから —
    /// 外から旗を立てさせると、目覚めの仕組みを変えた人がそこに気づけない。
    /// holding は始めから持っている物（明かりは持っていれば点いた状態から。
    /// needs 持ちの人魂もこの持ち物で退く）。立ちマスが板壁なら立ち位置は動かさない
    /// （fail-open — 誤りは画に見える）。
    pub def stagedAt(spot: { room = String, cell = Grid.Cell, facing = Dir4.Dir4 },
                     holding: List[String], w: World): World =
        let room = Rooms.byIdOrFirst(w#rooms, spot#room);
        let held = holding |> List.foldLeft((acc, name) -> Set.insert(name, acc), w#held);
        let placed = restStage(
            { map = room,
              phase = Phase.Play,
              risen = true, openingSaid = true, wakeClock = 0.0,
              walking = false, walkClock = 0.0, moveT = 1.0, facing = spot#facing,
              held = held,
              torchLit = Set.memberOf(lightItem(), held),
              soul = soulOf(room, w#kind, held),
              dialog = UiDialog.closed(), spoken = 0,
              cue = "" | w });
        if (walkable(spot#cell, placed))
            { girl = spot#cell, prev = spot#cell | placed }
        else placed

    /// 主人公の中心（盤の中の px。渡っている途中は渡り具合で補間する）。
    /// カメラ（View.focusCenter）とイベントシーンのパンが**同じ点**を見るための唯一の式 —
    /// ここを変えれば追従もパンの起点も一緒に動く。
    pub def girlBoardCenter(w: World): Vec2.Vec2 =
        let t = tileSize();
        let f = Float64.max(0.0, Float64.min(1.0, w#moveT));
        let x = Int32.toFloat64(w#prev#x) + Int32.toFloat64(w#girl#x - w#prev#x) * f;
        let y = Int32.toFloat64(w#prev#y) + Int32.toFloat64(w#girl#y - w#prev#y) * f;
        { x = (x + 0.5) * t, y = (y + 0.5) * t }

    /// いま画面に出ている Doc（project.json の editor 宣言 id → パス）。
    /// Studio の「表示中」バッジの材料（ActiveDocs.step が debug/ に名乗る）。
    /// 表紙と落下の幕でも廊下は幕の下に見えているので map / theme / sprite / terrain は常に表示中。
    /// 手触り（kind: 移動速度・闇の濃さ）は歩いている間だけ — 全部を常時 active にしない
    /// （バッジの意味が死ぬ）。
    pub def activeDocs(w: World): List[(String, List[String])] =
        let base = ("map", Rooms.paths())
            :: ("game", GameDoc.path() :: Nil)
            :: ("theme", ThemeDoc.path() :: Nil)
            :: ("floor", FloorDoc.path() :: Nil)
            :: ("sprite", Sprites.paths())
            :: ("terrain", terrainPath() :: Nil)
            :: ("sfxtune", SfxTuneDoc.path() :: Nil)
            :: Nil;
        match w#phase {
            case Phase.Play => List.append(base, ("kind", KindDoc.path() :: Nil) :: Nil)
            case _          => base
        }

    // ── ツクールの数え方（秒への読み替えは KindDoc） ──

    /// 1 マス渡るのにかかる秒数。
    pub def secondsPerTile(w: World): Float64 =
        KindDoc.secondsPerTile(w#kind)

    // ── 歩ける・落ちるの規則 ──

    /// cell へ足を出せるか。盤の中で、板壁でなく、机が置かれていないこと。
    /// 穴は「歩けるが落ちる」マス — ここで止めない（止めたら穴が壁と同じになる）。
    pub def walkable(cell: Grid.Cell, w: World): Bool =
        Grid.inRectOf(cell, MapDoc.cols(w#map), MapDoc.rowCount(w#map))
            and not MapDoc.solidAt(cell, w#map)
            and not blockedByProp(cell, w)
            and not soulAt(cell, w)
            and not lockedAt(cell, w)

    /// 置いてある物が行き止まりになるか。床に置いた物は通れず、壁の掛け物・引き戸・階段は
    /// 床をふさがない（踏んで抜けるマス）。どの kind が通れないかは規則なので
    /// Doc でなくここで決める。
    /// もう手に入れて、床から消えた物か（拾える宣言があり、その名前を持っている）。
    /// **絵を消すのも足止めを解くのもこの 1 つの答えで決める** — 見えないのに通れない
    /// 「透明な壁」を残さない（View.props も同じ門を通る）。
    pub def takenAway(p: MapDoc.Prop, w: World): Bool =
        MapDoc.takeOf(p) != "" and holds(MapDoc.heldName(p), w)

    pub def blockedByProp(cell: Grid.Cell, w: World): Bool =
        w#map#props |> List.exists(p ->
            not takenAway(p, w)
                and cell#y <= p#cell#y and cell#y >= p#cell#y - blockRise(p#kind)
                and Int32.abs(cell#x - p#cell#x) <= blockSpan(p#kind))

    /// 置く物が足を止める幅（中心のマスから左右に何マスぶんか。-1 = 通れる）。
    /// 絵が 1 マスより広い物（ロッカー・棚・ピアノ）は、見えている胴のぶんだけ止める
    /// — 絵の中を通り抜けられると、置いてあるのではなく描いてあるだけに見える。
    /// 置く物が足を止める高さ（置いたマスから上へ何マスぶんか。0 = 足元の 1 行だけ）。
    /// 絵が背高い物は、天板や胴の見えているところも通れないようにする
    /// — 実験台の天板の上を歩けると、置いてあるのではなく描いてあるだけに見える。
    def blockRise(kind: String): Int32 =
        match kind {
            case "bench"    => 2      // 実験台は 56px（天板が 2 マスぶん上に出る）
            case "piano"    => 2      // グランドピアノは 62px
            case "chemShelf" => 2     // 薬品棚は 44px（胴が 2 マスぶん上に出る）
            case "bookshelf" => 2     // 本棚も 44px（背表紙の見えているところは通れない）
            case "bookshelf2" => 2
            case "cabinet"  => 0      // 棚は 24px（上に物が載るぶんは通れてよい）
            case _          => 0
        }

    def blockSpan(kind: String): Int32 =
        match kind {
            case "desk"   => 0
            case "chair"  => 0
            case "pianoChair" => 0
            case "vase"   => 0
            case "podium" => 1
            case "cabinet" => 1
            case "bench"    => 4
            case "chemShelf" => 1
            case "bookshelf" => 1
            case "bookshelf2" => 1
            case "anatomy"  => 0
            case "piano"  => 2
            case _        => -1
        }

    /// 人魂が漂えるか。盤の中で板壁でないこと — 机の上も、床がぬけた穴の上も越えていく
    /// （浮いているので床を踏まない）。女の子の居るマスにも入らない（すり抜けさせない）。
    pub def soulCanDrift(cell: Grid.Cell, w: World): Bool =
        Grid.inRectOf(cell, MapDoc.cols(w#map), MapDoc.rowCount(w#map))
            and not MapDoc.solidAt(cell, w#map)
            and not MapDoc.sameCell(cell, w#girl)

    /// この部屋に振り子時計がかかっているか（静かな部屋で刻みを鳴らすかの判断に使う）。
    pub def hasClock(w: World): Bool =
        List.exists(p -> p#kind == "clock" and not takenAway(p, w), w#map#props)

    /// いま言葉が出ているか（出ている間は女の子も人魂も動かない）。
    pub def talking(w: World): Bool =
        UiDialog.isOpen(w#dialog)

    // ── 音楽室から漏れてくるピアノ ──
    //
    // 誰も居ないはずの音楽室から月光が聞こえ、扉を開けた瞬間に鍵盤を叩きつけて止む。
    // 「音楽室」は名前ではなく**ピアノの置いてある部屋**として引く（部屋の id を
    // コードに焼かない — 部屋を増やしても足す所が無い）。

    /// ピアノの置いてある部屋か。
    pub def hasPiano(room: MapDoc.Doc): Bool =
        List.exists(p -> p#kind == "piano", room#props)

    /// ピアノの音が聞こえ出す距離（入口のマスから何マスぶん歩いた所か）。
    pub def pianoHearing(): Int32 = 10

    /// いま居る部屋から、ピアノの部屋へ通じる出口のマス（無ければ None）。
    def pianoDoorOf(w: World): Option[Grid.Cell] =
        w#map#exits
            |> List.filter(e -> Rooms.byId(w#rooms, e#toRoom)
                                    |> Option.map(hasPiano) |> Option.getWithDefault(false))
            |> List.map(e -> e#cell)
            |> List.head

    /// いま月光が流れているか。ピアノの部屋の入口に近づいた廊下にいる間だけ流れ、
    /// 部屋そのものに入った拍で止まる（止まる拍に鍵盤が叩きつけられる）。
    /// 表紙と落下の幕では鳴らさない。
    pub def pianoHeard(w: World): Bool =
        w#phase == Phase.Play and not hasPiano(w#map)
            and (match pianoDoorOf(w) {
                case None       => false
                case Some(door) =>
                    pianoDistance(door, w) <= pianoHearing()
            })

    def pianoDistance(door: Grid.Cell, w: World): Int32 =
        Int32.abs(door#x - w#girl#x) + Int32.abs(door#y - w#girl#y)

    /// 壁ごしの漏れ具合（扉ぎわで 1、聞こえる縁で 0）。距離だけで決まる。
    /// **音の大きさが歩いた距離に連れて動く**ので、遠ざかれば自然に聞こえなくなる —
    /// 縁で切るのではなく、縁に着く前にもう聞こえていない。
    pub def pianoLeak(w: World): Float64 =
        match (pianoHeard(w), pianoDoorOf(w)) {
            case (true, Some(door)) =>
                clamp01(1.0 - Int32.toFloat64(pianoDistance(door, w))
                                  / Int32.toFloat64(pianoHearing()))
            case _ => 0.0
        }

    /// 近づいた時、音量が漏れ具合に追いつくまでの秒（歩みより速い＝ほぼ距離どおり）。
    pub def pianoFadeIn(): Float64 = 0.4

    /// 離れた時、鳴り止むまでにかける秒。**急に切ると音のほうが消えたように聞こえる** —
    /// 部屋を変わって漏れ具合が一気に 0 になる時も、この速さより速くは消えない。
    pub def pianoFadeOut(): Float64 = 2.0

    /// 月光の音量を漏れ具合へ寄せる（毎フレーム。上がるのは速く、下がるのはゆっくり）。
    /// 音楽室に入った拍だけは 0 へ叩き落とす — その拍に鍵盤を叩きつける音が鳴るので、
    /// 余韻が残っていると「叩きつけて止んだ」に聞こえない。
    def fadePiano(dt: Float64, w: World): World =
        let target = pianoLeak(w);
        let rising = target > w#pianoVolume;
        let stride = dt / Float64.max(0.001, if (rising) pianoFadeIn() else pianoFadeOut());
        let v =
            if (hasPiano(w#map)) 0.0
            else if (rising) Float64.min(target, w#pianoVolume + stride)
            else Float64.max(target, w#pianoVolume - stride);
        { pianoVolume = clamp01(v) | w }

    // ── 誰の声か（字と色を分ける唯一の手がかり） ──

    /// 女の子の声の印。UiDialog.Line#speaker に入れて、View がこれで字を選ぶ。
    pub def girlVoice(): String = "girl"

    /// 人魂の声の印（地の文と同じ扱い = 血の赤・毛筆で出る）。
    /// 空文字が規約であることをここに閉じ込める — 呼ぶ側に "" を書かせない。
    pub def soulVoice(): String = ""

    /// いま出ている言葉が女の子の物か（人魂の声なら false）。
    pub def girlTalking(w: World): Bool =
        UiDialog.currentLine(w#dialog)
            |> Option.map(line -> line#speaker == girlVoice())
            |> Option.getWithDefault(false)

    /// 女の子のひとりごとを開く（1 行 = 1 回の送り）。空なら開かない。
    def girlSays(lines: List[String], w: World): World =
        if (List.isEmpty(lines)) w
        else { dialog = UiDialog.openWith(lines |> List.map(line ->
                   { speaker = girlVoice(), body = RichText.plain(line) :: Nil })) | w }

    // ── 目覚めの振り付け（倒れている → しゃがむ → 首を振る → 喋り出す） ──
    // 間（ため）を取るために、姿勢の変わり目を秒で決め打ちする。演出の振り付けなので
    // Doc へは出さない（View のコマ選びもこの表を見る）。

    /// 倒れたまま動かない時間の終わり。
    pub def wakeLieUntil(): Float64 = 1.2

    /// しゃがみ込んで、じっとしている時間の終わり。
    pub def wakeCrouchUntil(): Float64 = 2.1

    /// 首を振り終える時刻（コマ数 × 拍 × 2 巡）。
    /// 振り続けると目を覚ました人ではなく、こわれた人形に見えるので 2 巡で止める。
    pub def wakeShakeUntil(): Float64 =
        wakeCrouchUntil() + wakeShakeBeat() * Int32.toFloat64(wakeShakeFrames()) * 2.0

    /// 首振りのコマ数（素材は座り込んで首を振る 3 コマ）。
    pub def wakeShakeFrames(): Int32 = 3

    /// 首振りの 1 コマぶんの拍。
    pub def wakeShakeBeat(): Float64 = 0.2

    /// 喋り出す時刻（振り終えてからもうひと呼吸おく）。
    pub def wakeSpeakAt(): Float64 = wakeShakeUntil() + 0.75

    /// 振り付けが喋り出す時刻まで来たら、倒れたままのひとりごとを開く。
    def wakeUp(w: World): World =
        if (w#risen or w#openingSaid or w#wakeClock < wakeSpeakAt()) w
        else { openingSaid = true | w } |> girlSays(w#game#opening)

    /// いま 1 マスを渡っている途中か（渡り終えていれば止まっている）。
    pub def moving(w: World): Bool =
        w#moveT < 1.0

    /// 一歩を踏み出す。まず向きを変え、行き先に足を出せれば渡り始める。
    /// 足を出せなければ向きだけ変わる（壁の前で足踏みしない）。
    pub def beginStep(direction: Dir4.Dir4, w: World): World =
        if (not w#risen) w
        else {
        let faced = { facing = direction | w };
        let target = Grid.neighborOf(w#girl, direction);
        if (walkable(target, faced))
            { prev = w#girl, girl = target, moveT = 0.0,
              steps = w#steps + 1, walking = true | faced }
        else
            // 足を出せない先が閉まった扉なら、押した手つきになる（鍵があれば回る）。
            pushDoor(target, faced)
        }

    /// 渡り終えたマスで起きること。穴なら落ちる［遷移: Play→Fallen］、
    /// 出口なら別の部屋へ移る。どちらでもなければ、ただ立つ。
    /// 錠のかかった出口は**踏めるが移らない** — 板壁にすると扉があることに気づけないので、
    /// 扉の前まで行けて、そこで鍵が無いと分かるようにする。
    /// **出口マスに置いた物と仕掛けは移りが勝つ** — 移る拍に言葉は出せないので、そこには置かない
    /// （通れない出口＝錠や暗がりのマスでは、まだ移らないので今までどおり拾えるし起きる）。
    def arrive(w: World): World =
        let stood = { prev = w#girl, moveT = 1.0 | w };
        if (MapDoc.pitAt(stood#girl, stood#map))
            { phase = Phase.Fallen, walking = false | stood }
        else
            match MapDoc.exitAt(stood#girl, stood#map) {
                case Some(exit) if passable(exit, stood) => enterRoom(exit, stood)
                case _                                   => landOn(stood)
            }

    /// 立ったマスで起きること。**同じマスに拾い物と仕掛けを置いたら拾い物が勝つ** —
    /// 拾った言葉を仕掛けの言葉で上書きさせない（一歩に出る言葉は 1 つ）。
    def landOn(w: World): World =
        if (Option.isEmpty(takableBy("step", w#girl, w))) stepTrigger(w) else pickupUnderfoot(w)

    /// 立ったマスに「踏んで拾う」物が落ちていれば拾う（懐中電灯がこれにあたる）。
    /// 一度拾えば部屋を移っても持ったまま。
    /// 拾った拍に喜びのひとりごとが出て、言い終えてからひと呼吸おいて明かりが点く。
    pub def pickupUnderfoot(w: World): World =
        match takableBy("step", w#girl, w) {
            case None        => w
            case Some(found) => give(found, w)
        }

    /// 立ったマスの仕掛けを踏んで起こす（起きられる行が無ければ何も起きない）。
    def stepTrigger(w: World): World =
        readyTrigger("step", w#girl, w)
            |> Option.map(t -> fire(t, w))
            |> Option.getWithDefault(w)

    // ── 持ち物と錠と仕掛け（探索の筋） ──
    //
    // 鍵も懐中電灯も「持ち物の名前」でしかなく、held という 1 つの袋に入る
    // — 懐中電灯だけの特別な欄は持たない（"torch" という名前の持ち物が明かり、が唯一の規約）。
    // どこに落ちていて何が開くかは部屋の Doc が決め（Prop#name / Prop#take /
    // Exit#needs / Soul#needs）、ここには「名前が揃えば開く」規則だけを置く。
    // マスの仕掛け（MapDoc#triggers）も同じ袋を通る — needs で読み、gives で足すだけの表で、
    // 分岐も順序も書けない。物をくれる行は「もう起きたか」を持ち物から導き
    // （取った印を Doc に書き戻さない・導出できる値は World に置かない）、
    // 言葉だけの行にかぎって fired に名札を残す。
    // 校舎を何階まで広げても、足すのは JSON だけで済む。

    /// 明かりになる持ち物の名前（規約）。2 本目のゲームでもこの名前で明かりを作る。
    pub def lightItem(): String = "torch"

    /// その名前の物を持っているか。
    pub def holds(name: String, w: World): Bool =
        Set.memberOf(name, w#held)

    /// 手に明かりがあるか（"torch" という名前の持ち物を持っているか）。
    pub def hasLight(w: World): Bool =
        holds(lightItem(), w)

    /// 仕掛け 1 行の名札。JSON に書かせず場所から導く
    /// — 書かせると id を付け忘れた行どうしがぶつかる。
    def triggerId(t: MapDoc.Trigger, w: World): String =
        "${w#map#id}:${t#cell#x},${t#cell#y}"

    /// その仕掛けがもう起きているか。物をくれる行は持ち物から導き（鍵と同じ規則）、
    /// 言葉だけの行は名札が残っているかで見る。
    def firedAlready(t: MapDoc.Trigger, w: World): Bool =
        if (t#gives != "") holds(t#gives, w)
        else Set.memberOf(triggerId(t, w), w#fired)

    /// いまその行を起こせるか。一度きりの行がもう起きていれば起きず、
    /// needs の名前を持っていなければ黙ったまま（起きるかどうかの判断はここだけ）。
    def canFire(t: MapDoc.Trigger, w: World): Bool =
        not (t#once and firedAlready(t, w)) and opened(t#needs, w#held)

    /// そのマスの、いま起きられる仕掛けの行（起きられない行は**無いのと同じ**に見せる —
    /// 使い切った行のマスに立っていても、正面の人魂には話しかけられる）。
    def readyTrigger(on: String, cell: Grid.Cell, w: World): Option[MapDoc.Trigger] =
        MapDoc.triggerAt(on, cell, w#map) |> Option.filter(t -> canFire(t, w))

    /// 仕掛けの 1 行を起こす。物をくれる行は持ち物に足して番人を見直し、
    /// 言葉だけの行は名札を残すだけ — **持ち物が変わらないなら人魂には触らない**
    /// （漂っている途中の人魂が、踏んだ拍に生まれた場所へ跳ぶのを防ぐ）。
    def fire(t: MapDoc.Trigger, w: World): World =
        if (not canFire(t, w)) w
        else if (t#gives == "")
            { fired = Set.insert(triggerId(t, w), w#fired) | w } |> girlSays(t#says)
        else
            { held = Set.insert(t#gives, w#held) | w } |> refreshSoul |> girlSays(t#says)

    /// 持ち物が増えた拍に番人を見直す。**退くかどうかの答えが変わった時だけ**手を入れる —
    /// ただ漂っている人魂は持ち物と関わりが無いので、渡っている途中の一歩を巻き戻さない。
    def refreshSoul(w: World): World =
        if (Option.isEmpty(soulOf(w#map, w#kind, w#held))) { soul = None | w } else w

    /// needs の錠が開いているか。needs が空なら錠そのものが無い（鍵いらず）。
    def opened(needs: String, held: Set[String]): Bool =
        needs == "" or Set.memberOf(needs, held)

    /// 道をふさぐ人魂が退くか。**needs を書いていない人魂はただの人魂**なので、
    /// 持ち物に関わらずそこに居続ける（錠と逆で、空は「開いている」ではない）。
    def stepsAside(needs: String, held: Set[String]): Bool =
        needs != "" and Set.memberOf(needs, held)

    /// その名前の鍵を持っているか。**鍵も持ち物の一つ**なので、規則は holds と同じ。
    pub def hasKey(name: String, w: World): Bool =
        holds(name, w)

    /// そのマスに（まだ取っていない）鍵が落ちているか。
    /// 取ったかどうかは持ち物から導く — 取った印を部屋の Doc に書き戻さない。
    pub def keyAt(cell: Grid.Cell, w: World): Bool =
        not Option.isEmpty(takableBy("inspect", cell, w))

    /// そのマスに落ちている、その拾い方で、まだ取っていない物（無ければ None）。
    def takableBy(how: String, cell: Grid.Cell, w: World): Option[MapDoc.Prop] =
        w#map#props
            |> List.find(p -> MapDoc.takeOf(p) == how and MapDoc.sameCell(p#cell, cell)
                              and not holds(MapDoc.heldName(p), w))

    /// 物を手に入れる。**言葉はその物が持っている**（無ければ GameDoc の既定）—
    /// 物ごとに違う一言が出るので、新しいものを手に入れたことが分かる。
    /// 明かりを手にした拍からは、点くまでのためを数え直す。
    /// 手にした拍に人魂を起こし直す — 同じ部屋の番人なら、その場で道が空く
    /// （部屋を出入りするまで待たせない）。
    def give(found: MapDoc.Prop, w: World): World =
        let name = MapDoc.heldName(found);
        { held = Set.insert(name, w#held),
          torchClock = if (name == lightItem()) 0.0 else w#torchClock | w }
            |> refreshSoul
            |> girlSays(foundLines(found, w#game))

    /// 手に入れた拍の言葉。物が持っていればそれ、持っていなければ
    /// 明かりは GameDoc#found・それ以外は GameDoc#keyFound に倒す。
    def foundLines(found: MapDoc.Prop, game: GameDoc.Doc): List[String] =
        if (not List.isEmpty(found#lines)) found#lines
        else if (MapDoc.heldName(found) == lightItem()) game#found
        else game#keyFound

    /// その出口を通れるか（錠がかかっていない、または鍵で開けたあと）。
    /// **鍵を持っているだけでは通れない** — 開ける一拍を挟むので、
    /// 「はじめから開いていた」のか「自分が開けた」のかが混ざらない。
    pub def passable(exit: MapDoc.Exit, w: World): Bool =
        lit(exit, w) and (exit#needs == "" or Set.memberOf(exit#needs, w#unlocked))

    /// 明かりの要る出口を通れる明るさがあるか（要らない出口はいつでも真）。
    def lit(exit: MapDoc.Exit, w: World): Bool =
        not exit#needsLight or hasLight(w)

    /// まだ開けていない錠のマスか（開くまでは板壁と同じで足を出せない）。
    def lockedAt(cell: Grid.Cell, w: World): Bool =
        MapDoc.exitAt(cell, w#map)
            |> Option.map(exit -> not passable(exit, w))
            |> Option.getWithDefault(false)

    /// 閉まった扉を押したときに起きること。鍵を持っていれば**その場で鍵を回す** —
    /// 開いた拍に言葉と音が出て、扉をくぐるのは次の一歩（自分で開けたことが伝わる）。
    /// 持っていなければ、かかっていることだけが分かる。
    def pushDoor(cell: Grid.Cell, w: World): World =
        match MapDoc.exitAt(cell, w#map) {
            case None       => w
            case Some(exit) =>
                if (passable(exit, w)) w
                else if (not lit(exit, w)) girlSays(w#game#needLight, w)
                else if (opened(exit#needs, w#held))
                    { unlocked = Set.insert(exit#needs, w#unlocked) | w }
                        |> girlSays(w#game#unlocking)
                else
                    girlSays(w#game#locked, w)
        }

    /// いま鍵を回した拍か（音を鳴らす合図。前後の World の差から導けるので状態を持たない）。
    pub def unlockedCount(w: World): Int32 = Set.size(w#unlocked)

        /// 拾ってから明かりが点くまでの間（秒）。スイッチを探す手つきぶんの、ため。
    pub def torchClickAt(): Float64 = 0.85

    /// ためが済んだら明かりを点ける。点いた拍は AudioView がスイッチの音を鳴らす。
    def lightTorch(w: World): World =
        if (not hasLight(w) or w#torchLit or w#torchClock < torchClickAt()) w
        else { torchLit = true | w }

    /// 出口の行き先へ移る。行き先の部屋が無ければ動かない（fail-open）。
    /// 入った拍に、その部屋の "enter" の仕掛けが起きる — 言葉は入室の口上なので、
    /// **前の部屋の言葉を閉じてから**開く（同じ拍に 2 つの言葉が重ならない）。
    /// はじまりの部屋には入室が無いので起きない（begin は enterRoom を通らない）。
    def enterRoom(exit: MapDoc.Exit, w: World): World =
        match Rooms.byId(w#rooms, exit#toRoom) {
            case None       => w
            case Some(room) =>
                { map = room, girl = exit#entry, prev = exit#entry, moveT = 1.0,
                  walking = false, soul = soulOf(room, w#kind, w#held),
                  dialog = UiDialog.closed(), spoken = 0 | w }
                    |> enterTrigger
        }

    /// 入った部屋の "enter" の仕掛けを起こす（起きられる行が無ければ何も起きない）。
    def enterTrigger(w: World): World =
        MapDoc.enterTriggerOf(w#map)
            |> Option.filter(t -> canFire(t, w))
            |> Option.map(t -> fire(t, w))
            |> Option.getWithDefault(w)

    /// 一歩を渡り終えるまで進める（テストと bake の脚本用。実機は step が拍ごとに進める）。
    pub def stepOnce(direction: Dir4.Dir4, w: World): World =
        let started = beginStep(direction, w);
        if (moving(started)) arrive(started) else started

    /// 毎フレーム: 時計を進め、歩いている場面なら渡りを進める。
    /// 炎の揺らぎと壁の時計は表紙でも落下画面でも動くので、時計はどの場面でも進む。
    /// 目覚めの時計だけは歩き出してから進める — 表紙で進めてしまうと、
    /// 決定を押す前に演出が済んでしまい、はじめてからもう一度流れる（二度流れて見える）。
    pub def step(direction: Option[Dir4.Dir4], dt: Float64, w: World): World =
        let waking = match w#phase {
            case Phase.Play => not w#risen
            case _          => false
        };
        let ticked = { elapsed = w#elapsed + dt,
                       wakeClock = if (waking) w#wakeClock + dt else w#wakeClock,
                       flash = Clock.countdown(w#flash, dt),
                       quake = Clock.countdown(w#quake, dt),
                       torchClock =
                           if (hasLight(w) and not w#torchLit and not talking(w))
                               w#torchClock + dt
                           else w#torchClock | w };
        let moved = match ticked#phase {
            case Phase.Play =>
                let woken = wakeUp(ticked) |> lightTorch;
                if (talking(woken))
                    // 言葉が出ているあいだは足も人魂も止まる（読ませるのがルール）。
                    { dialog = UiDialog.step({ cps = woken#kind#cps }, dt, woken#dialog) | woken }
                else {
                    let walked = woken |> advance(dt) |> settleHeading;
                    walked |> startNext(steer(direction, walked)) |> animate(direction, dt)
                        |> driftSoul(dt)
                }
            case _ => ticked
        };
        // 月光の音量は動いたあとの立ち位置から追う（表紙や落下の幕でも消え際は続く）。
        fadePiano(dt, moved)

    /// 渡りを dt ぶん進める。渡り切ったらそのマスで起きることを済ませる。
    def advance(dt: Float64, w: World): World =
        if (not moving(w)) w
        else {
            let t = w#moveT + dt / Float64.max(0.001, secondsPerTile(w));
            if (t >= 1.0) arrive({ moveT = 1.0 | w }) else { moveT = t | w }
        }

    /// 向かい先（heading）に着いていたら意図を消す（advance で渡り切った拍に呼ぶ）。
    def settleHeading(w: World): World =
        match w#heading {
            case Some(target) if MapDoc.sameCell(w#girl, target) and not moving(w) =>
                { heading = None | w }
            case _ => w
        }

    /// 今この拍に踏み出すべき向き。入力が押されていればそれが勝ち、
    /// 押されていなければ向かい先（heading）への最短の 1 歩（Steering.chase）を選ぶ。
    /// 道がふさがっていれば踏み出さない（盤面が変われば次の拍でまた考える）。
    def steer(direction: Option[Dir4.Dir4], w: World): Option[Dir4.Dir4] =
        match (direction, w#heading) {
            case (Some(_), _)       => direction
            case (None, None)       => None
            case (None, Some(goal)) =>
                Steering.chase(c -> { let (cx, cy) = c; walkable({ x = cx, y = cy }, w) },
                               (w#girl#x, w#girl#y), (goal#x, goal#y),
                               MapDoc.cols(w#map) * MapDoc.rowCount(w#map))
                    |> Option.map(cell -> {
                        let (cx, cy) = cell;
                        if (cx < w#girl#x) Dir4.Left
                        else if (cx > w#girl#x) Dir4.Right
                        else if (cy < w#girl#y) Dir4.Up
                        else Dir4.Down
                    })
        }

    /// 止まっていて向きが押されていれば、次の一歩を踏み出す。
    /// 渡り終えた拍でそのまま次へ続くので、押しっぱなしでは止まらずに歩き続ける
    /// — 部屋を移った直後も同じ（足踏みさせない）。階段を押しっぱなしで往復しないのは、
    /// 上った先では階段の口が背中側に来るように出口を置いてあるから（間取りの仕事）。
    def startNext(direction: Option[Dir4.Dir4], w: World): World =
        match (direction, moving(w), w#phase) {
            case (Some(d), false, Phase.Play) => beginStep(d, w)
            case _                            => w
        }

    /// 足を動かしているあいだだけ、移動とは別の時計を進める。
    /// 止まったら中央コマへ戻すので、次の一歩も必ず立ち姿から始まる。
    def animate(_direction: Option[Dir4.Dir4], dt: Float64, w: World): World =
        let active = moving(w);
        { walking = active,
          walkClock = if (active) w#walkClock + dt else 0.0 | w }

    // ── 人魂の漂い（ゆっくり 1 マスずつ・向きは種から決まるので毎回同じ道をたどる） ──

    /// 人魂を dt ぶん進める。渡っている途中なら渡りを進め、留まっているなら
    /// 次の一歩までの残り秒を減らし、0 になったら next の向きへ踏み出す。
    /// 道をふさぐ人魂（needs）は漂わない — 守っている物の前を離れたら通せんぼにならない。
    def guarding(w: World): Bool =
        w#map#soul |> Option.map(declared -> declared#needs != "") |> Option.getWithDefault(false)

    /// 向かい先（heading）を持つ人魂は休まず 1 歩ずつ向かい、着いたら意図が消える。
    /// 気の向くままの漂い（linger）は道をふさぐ人魂（needs）はしないが、
    /// **脚本の向かい先は番人でも従う** — イベントシーンの指示は宣言より強い。
    def driftSoul(dt: Float64, w: World): World =
        match w#soul {
            case None    => w
            case Some(s) =>
                if (s#moveT < 1.0)
                    { soul = Some(glide(dt, w, s)) | w }
                else match s#heading {
                    case Some(target) => { soul = Some(pursue(target, w, s)) | w }
                    case None         =>
                        if (guarding(w)) w
                        else { soul = Some(linger(dt, w, s)) | w }
                }
        }

    /// 向かい先への 1 歩。最短の隣（Steering.chase）へ踏み出し、着いたら意図を消す。
    /// 道が無ければその拍は留まる（盤面が変われば次の拍でまた考える）。
    def pursue(target: Grid.Cell, w: World, s: Soul): Soul =
        if (MapDoc.sameCell(s#cell, target)) { heading = None | s }
        else
            match Steering.chase(c -> { let (cx, cy) = c; soulCanDrift({ x = cx, y = cy }, w) },
                                 (s#cell#x, s#cell#y), (target#x, target#y),
                                 MapDoc.cols(w#map) * MapDoc.rowCount(w#map)) {
                case None       => s
                case Some(cell) =>
                    { cell = { x = fst(cell), y = snd(cell) }, prev = s#cell,
                      moveT = 0.0 | s }
            }

    def glide(dt: Float64, w: World, s: Soul): Soul =
        let t = s#moveT + dt / Float64.max(0.001, KindDoc.soulSecondsPerTile(w#kind));
        if (t >= 1.0) { moveT = 1.0, prev = s#cell, restGauge = w#kind#soulRest | s }
        else { moveT = t | s }

    /// 留まっている人魂。残り秒が尽きたら次の一歩へ。行けない向きを引いたらもう一度留まる
    /// （種は 1 つ進むので、次の拍では違う向きを引く — 壁の隅で固まらない）。
    def linger(dt: Float64, w: World, s: Soul): Soul =
        let rest = Clock.countdown(s#restGauge, dt);
        if (rest > 0.0) { restGauge = rest | s }
        else {
            let hops = s#hops + 1;
            let target = Grid.neighborOf(s#cell, driftDir(hops));
            if (soulCanDrift(target, w))
                { cell = target, prev = s#cell, moveT = 0.0, hops = hops,
                  restGauge = w#kind#soulRest | s }
            else
                { hops = hops, restGauge = w#kind#soulRest | s }
        }

    /// 何度目の一歩かから向きを決める。乱数の種を持たず座標のばらつき（Hash01）で引くので、
    /// 同じ場面を焼けば同じ道をたどる（golden が効く）。
    def driftDir(hops: Int32): Dir4.Dir4 =
        let r = Hash01.at(hops, 977);
        if (r < 0.25) Dir4.Up
        else if (r < 0.5) Dir4.Down
        else if (r < 0.75) Dir4.Left
        else Dir4.Right

    /// 人魂がそのマスに居るか（渡っている途中は行き先のマスに居るとみなす）。
    pub def soulAt(cell: Grid.Cell, w: World): Bool =
        match w#soul {
            case None    => false
            case Some(s) => MapDoc.sameCell(s#cell, cell)
        }

    // ── 決定（はじめる・やり直す・話しかける）の規則 ──

    /// 決定 1 回分。表紙では歩き出し［遷移: Title→Play］、
    /// 落ちたあとははじめからやり直す［遷移: Fallen→Play］。
    /// 廊下では、言葉が出ていれば送り（途中なら全部出す・出し終えていれば閉じる）、
    /// 出ていなければ目の前の人魂に話しかける。
    pub def confirm(w: World): World =
        match w#phase {
            case Phase.Title  => begin(w)
            case Phase.Fallen => begin(w)
            case Phase.Play   =>
                if (talking(w)) advanceTalk(w)
                else inspect(w)
        }

    /// 決定キーで「調べる」。目の前のマス → 足元 の順に、調べて取る物 → マスの仕掛け と探し、
    /// どちらも無ければ目の前の人魂に話しかける。
    /// **落ちている鍵は踏んでも手に入らない** — 拾う動きを決定キーに寄せると、
    /// 通りすがりに拾ってしまわず、見つけて取った手ごたえが残る。
    /// 足元も調べるのは、鍵のマスに立ってしまった人が詰まらないため。
    /// 仕掛けの行があるマスでは人魂に話しかけない — 調べた先はその仕掛けだから
    /// （もう起きた一度きりの行でも、黙って何も起きないのが正しい）。
    def inspect(w: World): World =
        let ahead = Grid.neighborOf(w#girl, w#facing);
        match (takableBy("inspect", ahead, w), takableBy("inspect", w#girl, w)) {
            case (Some(found), _) => give(found, w)
            case (_, Some(found)) => give(found, w)
            case _                =>
                match (readyTrigger("inspect", ahead, w), readyTrigger("inspect", w#girl, w)) {
                    case (Some(t), _) => fire(t, w)
                    case (_, Some(t)) => fire(t, w)
                    case _            => speakTo(ahead, w)
                }
        }

    /// 言葉を 1 つ送る。人魂の言葉を**はじめて**聞き終えて閉じた拍だけ、女の子が返す
    /// （部屋の soul#reply）。2 度目からは黙る — 同じ驚きを毎回繰り返すと嘘くさいので。
    def advanceTalk(w: World): World =
        let stepped = { dialog = UiDialog.advance(w#dialog) | w } |> rise;
        if (talking(stepped) or girlTalking(w) or w#spoken != 1) stepped
        else match w#map#soul {
            case None           => stepped
            case Some(declared) => girlSays(declared#reply, stepped)
        }

    /// 倒れたままのひとりごとを言い終えた拍で起き上がり、続けて起き上がりの言葉を言う。
    /// [遷移: 倒れている→歩ける]
    def rise(w: World): World =
        if (w#risen or talking(w) or not w#openingSaid) w
        else { risen = true | w } |> girlSays(w#game#rising)

    /// 目の前のマスに人魂が居れば話しかける。居なければ何も起きない。
    /// 言葉は宣言してある順に 1 つずつ出て、最後まで行ったら先頭へ戻る。
    def speakTo(cell: Grid.Cell, w: World): World =
        match (w#soul, w#map#soul) {
            case (Some(_), Some(declared)) =>
                if (not soulAt(cell, w) or List.isEmpty(declared#lines)) w
                else {
                    let index = Int32.modulo(w#spoken, List.length(declared#lines));
                    let line = List.nth(index, declared#lines) |> Option.getWithDefault("");
                    { dialog = UiDialog.openWith(
                          { speaker = soulVoice(), body = RichText.plain(line) :: Nil } :: Nil),
                      spoken = w#spoken + 1 | w }
                }
            case _ => w
        }

    // ── Doc の差し替え（保存即反映） ──

    /// 部屋の差し替え。いま居る部屋を同じ id で引き直し、立っているマスが板壁に
    /// なってしまったら出発点へ戻す（編集がその場で画面に出て、はまらない）。
    pub def withRooms(rooms: List[MapDoc.Doc], w: World): World =
        let w1 = { rooms = rooms, map = Rooms.byIdOrFirst(rooms, w#map#id) | w };
        let stopped = { girl = w1#girl, prev = w1#girl, moveT = 1.0,
                        soul = soulOf(w1#map, w1#kind, w1#held) | w1 };
        if (walkable(stopped#girl, stopped)) stopped else begin(stopped)

    pub def withGame(game: GameDoc.Doc, w: World): World = { game = game | w }

    pub def withKind(kind: KindDoc.Doc, w: World): World = { kind = kind | w }

    /// 色票の差し替え。アトラスはテーマの色で焼いてあるので、**絵に効く色が変わったときだけ**
    /// 焼き直す（焼きは全スプライトを敷き直すので 1 フレームでは終わらない — 幕の濃さのような
    /// 絵に関わらない欄を触るたびに画面が止まるのは、保存即反映の気持ちよさを損なう）。
    /// 重さは make reload-cost で測れる。
    pub def withTheme(theme: ThemeDoc.Doc, w: World): World =
        if (atlasTint(w#sprites, theme) == atlasTint(w#sprites, w#theme))
            { theme = theme | w }
        else
            { theme = theme, pxAtlas = bakeAtlas(w#sprites, theme),
              pxAtlasGen = w#pxAtlasGen + 1 | w }

    /// 色票のうち**ドット絵が実際に使う色**だけの指紋。ここが同じなら、焼き直しても
    /// 同じ画素になる（絵が使う意味色キーは sprite の legend が持っている）。
    def atlasTint(sprites: PxSpriteDoc.Doc, theme: ThemeDoc.Doc): String =
        Map.valuesOf(sprites#legend)
            |> List.sort
            |> List.map(key -> {
                let c = ThemeDoc.resolver(theme, key);
                "${key}:${c#r},${c#g},${c#b}"
            })
            |> String.unlines

    pub def withFloor(floor: FloorDoc.Doc, w: World): World = { floor = floor | w }

    pub def withSprites(sprites: PxSpriteDoc.Doc, w: World): World =
        { sprites = sprites, pxAtlas = bakeAtlas(sprites, w#theme),
          pxAtlasGen = w#pxAtlasGen + 1 | w }

    pub def withTerrain(terrain: TerrainDoc.Doc, w: World): World = { terrain = terrain | w }

    /// イベントシーンの束の差し替え（保存即反映）。演じている最中のシーンは打ち切る —
    /// 古い脚本の続きを演じても、保存した人が見たいのは新しい脚本だから。
    pub def withScenes(scenes: List[CutsceneDoc.Doc], w: World): World =
        restStage({ scenes = scenes, scene = None | w })

    /// 効果音のつまみの差し替え。音量（volume / master）は次のフレームから実行中の音に効く
    /// — 焼き直しも再起動も要らない（Audio.setVolume に渡すだけなので）。
    /// 高さや速さなど音そのものを作り替えるつまみは、焼き直して起動し直すまで変わらない。
    pub def withSfxTune(tune: { master = Float64, sounds = Map[String, SfxTuneDoc.Tune] },
                        w: World): World = { sfxTune = tune | w }

    /// 効果音の名前（project.json の sounds と同じ並び）。
    pub def soundNames(): List[String] =
        "step1" :: "step2" :: "tick" :: "tock" :: "click" :: Nil

    /// 焼いた WAV のありか（実行中の読み直しに渡すパス）。
    pub def soundPath(name: String): String = "assets/sfx/${name}.wav"

    /// 音を作り替えるつまみ（音量以外）の指紋。これが変わったら焼き直しが要る、と分かる。
    /// 音量は実行中に効くので指紋に入れない — 音量を触っただけで焼き直さないため。
    pub def sfxShapeFingerprint(w: World): String =
        soundNames() |> List.map(name -> {
            let t = SfxTuneDoc.tuneOf(w#sfxTune#sounds, name);
            "${name}:${t#pitch},${t#speed},${t#bright},${t#attack},${t#release},"
                + "${t#room},${t#grain},${t#balance}"
        }) |> List.join("|")

    /// いま鳴らすべき音量の表（音の名前 → gain）。project.json の sounds と同じ名前で引く。
    pub def volumes(w: World): List[(String, Float64)] =
        soundNames()
            |> List.map(name -> {
                let tune = SfxTuneDoc.tuneOf(w#sfxTune#sounds, name);
                (name, clamp01(tune#volume))
            })

    pub def masterVolume(w: World): Float64 = clamp01(w#sfxTune#master)

    def clamp01(v: Float64): Float64 = Float64.max(0.0, Float64.min(1.0, v))
}
