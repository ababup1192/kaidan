// MapDoc — 部屋 1 枚（*.map.json）の宣言ドキュメント層。**1 ファイル = 1 部屋**。
// 床板と板壁と穴の rows・置く物（掛け時計・黒板・机）・別の部屋への出口・
// 人魂の居場所と言葉を持つ。
// 探索の筋（どこに何が落ち、どう拾い、どの扉と人魂がその名前で開き、どのマスで何が起きるか）も、
// この Doc の name / take / needs と triggers だけで書ける — 筋を変えるのに Flix を触らなくてよい。
// 部屋の束（どのファイルを読むか・id から引く）は Rooms、始まりの部屋と文言は GameDoc。
// 歩ける・落ちる・移るの規則はコード（World）側。
// マスは 16px、盤は 20×15 マス = 320×240px（RPGツクール2000 と同じ規格）。
// fail-open — 読めない・壊れているときは defaults() へ倒し、ゲームは必ず起動する。
mod MapDoc {
    use Util.Json.Json

    /// 部屋に置く物。cell = 置くマス。kind は
    ///   壁にかける物: "clock"（振り子時計）/ "door"（引き戸）/
    ///                 "blackboard" "blackboard2"（黒板。板書ちがい）/ "staffboard"（五線譜の黒板）/
    ///                 "portraitA" "portraitB"（作曲家の肖像画）
    ///   階段:         "stairs"（上り）/ "stairsDown"（下り）。踏めるマスで、移るのは出口の役目
    ///   床に置く物:   "desk"（児童の机）/ "chair"（椅子）/ "pianoChair"（ピアノの黒い椅子）/
    ///                 "podium"（教卓）/
    ///                 "shelf"（ランドセルの棚。上の水槽で小魚が泳ぐ）/ "vase"（花瓶）/
    ///                 "piano"（グランドピアノ）。どれも通れない
    ///   拾える物:     "torch"（懐中電灯。踏んだマスで拾い、以後は手に持つ）/
    ///                 "key"（鍵。**目の前か足元を決定キーで調べて**取る。
    ///                        name がその鍵の名前で、絵も lines もこの名前で引く）
    /// 知らない kind は描かれない（fail-open）。どの kind が通れないかは規則なのでコード（World）側。
    ///
    /// take = 拾い方（"step" = 踏んで拾う / "inspect" = 決定キーで調べて拾う / 空 = 拾えない）。
    /// **書けば kind の既定を上書きする** — take を書いた物はどんな kind でも拾えるようになり、
    /// 逆に torch / key は take を書かなければ上の既定（踏む / 調べる）に倒れる。
    /// 書いていない Doc は今までどおり動く（fail-open）。
    ///
    /// name は「持ち物の名前」— 錠のかかった出口（Exit#needs）と
    /// 階段をふさぐ人魂（Soul#needs）が同じ名前で開く相手を指す。
    /// **name を書かなければ kind そのものが持ち物の名前になる**（heldName）—
    /// 懐中電灯は "torch" という名前の持ち物として手に入る。
    /// 逆に言うと、**明かりになるのは "torch" という名前の持ち物だけ** — 懐中電灯に別の name を
    /// 書くとただの持ち物になり、暗い出口は開かない（明かりにするなら name は空か "torch"）。
    /// 名前は校舎の中で一意にする（同じ名前の物を 2 つ置くと、片方が拾えないまま残る）。
    /// **絵も name で引く** — 同じ名前のドット絵があればそれを、無ければ "key" を描く
    /// （鍵ごとに姿が違うと、新しいものを手に入れたことが一目で分かる）。
    /// lines = その物を手に入れた拍の言葉（空なら明かりは GameDoc#found、
    /// それ以外は GameDoc#keyFound に倒す）。
    pub type alias Prop = { kind = String, name = String, lines = List[String],
                            take = String, cell = Grid.Cell }

    /// この物の拾い方。書いてなければ kind の既定に倒す —
    /// 懐中電灯は踏んで拾い、鍵は調べて取り、それ以外は拾えない（空）。
    pub def takeOf(p: Prop): String =
        if (p#take != "") p#take
        else match p#kind {
            case "torch" => "step"
            case "key"   => "inspect"
            case _       => ""
        }

    /// 手に入れたときに持ち物へ入る名前。name を書いていなければ kind そのものが名前になる
    /// — 懐中電灯は "torch" という名前の持ち物になる。
    pub def heldName(p: Prop): String =
        if (p#name != "") p#name else p#kind

    /// マスの仕掛け 1 行。表であってスクリプトではない — 分岐・順序・変数は書けない。
    /// cell = 仕掛けのあるマス、on = 発火のしかた（"step" = 踏む / "inspect" = 決定キーで調べる /
    /// "enter" = 部屋に入った拍に起きる）、
    /// needs = この名前を持っていなければ何も起きない（空なら誰でも）、
    /// says = 発火した拍の女の子の言葉、gives = 持ち物に入る名前（空なら何も渡さない）、
    /// once = 一度きりか（既定 true）。
    /// **needs と gives に同じ名前を書くと決して起きない** — 持つ前は needs で止まり、
    /// 持ったあとは「もう起きた」と導かれるので、書いた行がまるごと死ぬ。
    /// **"step" で起きるのは歩いて渡り切った拍だけ** — 部屋に入って立った最初のマスでは起きない
    /// （入室のひとことは on = "enter" の仕事）。
    /// **"enter" は部屋に入った拍に起きる**（マスはどこでもよい — x / y は書かなくてよい）。
    /// 1 部屋に "enter" の行は 1 つまで — 言葉だけの行は名札を場所から導くので、
    /// 2 行置くと区別できない。
    /// はじまりの部屋と、落ちてやり直した立ち上がりでは起きない（目覚めのひとりごとの仕事）。
    pub type alias Trigger = { cell = Grid.Cell, on = String, needs = String,
                               says = List[String], gives = String, once = Bool }

    /// 人魂。cell = 現れるマス、lines = 話しかけたときの言葉（順に出る）、
    /// reply = はじめて言葉を聞いたあとに女の子が返すひとこと（空なら何も言わない）、
    /// needs = この名前の鍵を持つと道を空ける（空なら通せんぼしない ただの人魂）。
    /// 部屋が宣言していなければ居ない。
    pub type alias Soul = { cell = Grid.Cell, lines = List[String], reply = List[String],
                            needs = String }

    /// 別の部屋への出口。cell = 踏むと移るマス、toRoom = 行き先の部屋の id、
    /// entry = 行き先で立つマス、needs = この名前の鍵が要る（空なら鍵いらず）、
    /// needsLight = 明かりが要る（真なら懐中電灯を持つまで先へ行けない。
    /// 手ぶらで校舎の奥へ行かせないための堰き止め）。
    pub type alias Exit = { cell = Grid.Cell, toRoom = String, entry = Grid.Cell,
                            needs = String, needsLight = Bool }

    /// 廊下 1 枚。id = 出口の to が指す名前、name = 人が読む呼び名、
    /// rows = マスの文字格子（'#' = 板壁、'o' = 床がぬけた穴、それ以外は床板）。
    pub type alias Doc = {
        version = Int32,
        id = String,
        name = String,
        rows = List[String],
        props = List[Prop],
        exits = List[Exit],
        soul = Option[Soul],
        triggers = List[Trigger]
    }

    /// コード側の既定値。部屋が読めなくても短い廊下でゲームは必ず起動する。
    ///
    ///   ############
    ///   ############      o = 床がぬけた穴
    ///   #..........#      @ = 女の子のはじまり
    ///   #.@...oo...#
    ///   #.....oo...#
    ///   ############
    pub def defaults(): Doc =
        { version = 1,
          id = "hall1",
          name = "廊下",
          rows =
                 "############"
              :: "############"
              :: "#..........#"
              :: "#.....oo...#"
              :: "#.....oo...#"
              :: "############"
              :: Nil,
          props = Nil,
          exits = Nil,
          soul = None,
          triggers = Nil }

    // ── マスの中身の読み取り（歩ける・落ちるの判断は World 側） ──

    /// 同じマスか（レコードは == で比べられないので、成分で比べる唯一の入口）。
    pub def sameCell(a: Grid.Cell, b: Grid.Cell): Bool =
        a#x == b#x and a#y == b#y

    /// 盤の列数（一番長い行に合わせる。短い行の足りない分は板壁とみなす）。
    pub def cols(doc: Doc): Int32 =
        doc#rows |> List.map(String.length) |> List.foldLeft(Int32.max, 0)

    /// 盤の行数。
    pub def rowCount(doc: Doc): Int32 =
        List.length(doc#rows)

    /// cell のマスの文字。盤の外・短い行の外は '#'（板壁）に倒す。
    pub def tileAt(cell: Grid.Cell, doc: Doc): Char =
        List.nth(cell#y, doc#rows)
            |> Option.flatMap(row -> List.nth(cell#x, String.toList(row)))
            |> Option.getWithDefault('#')

    /// cell が板壁（通れないマス）か。知らない文字は床板に倒す（fail-open）。
    pub def solidAt(cell: Grid.Cell, doc: Doc): Bool =
        tileAt(cell, doc) == '#'

    /// cell が床のぬけた穴か。板壁と違って、入ってしまえるマス。
    pub def pitAt(cell: Grid.Cell, doc: Doc): Bool =
        tileAt(cell, doc) == 'o'

    /// cell にある出口（無ければ None）。
    pub def exitAt(cell: Grid.Cell, doc: Doc): Option[Exit] =
        List.find(e -> sameCell(e#cell, cell), doc#exits)

    /// cell に置いてある物（無ければ None）。
    pub def propAt(cell: Grid.Cell, doc: Doc): Option[Prop] =
        List.find(p -> sameCell(p#cell, cell), doc#props)

    /// その発火のしかたで、そのマスにある仕掛けの 1 行（無ければ None）。
    /// 同じマスに 2 行書いてあれば先に書いたほうが効く — 順序を書けない表なので、
    /// 上から最初に見つかった 1 行だけを使う。
    pub def triggerAt(on: String, cell: Grid.Cell, doc: Doc): Option[Trigger] =
        List.find(t -> t#on == on and sameCell(t#cell, cell), doc#triggers)

    /// この部屋に入った拍の仕掛け（無ければ None）。マスを見ないので x / y は書かなくてよい。
    /// 2 行書いてあれば先に書いたほうが効く（1 部屋 1 行の約束）。
    pub def enterTriggerOf(doc: Doc): Option[Trigger] =
        List.find(t -> t#on == "enter", doc#triggers)

    // ── JSON からの読み込み ──

    /// テキストから Doc へ（fail-open）。JSON でない・形が違うフィールドは既定へ倒す。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        { version = JsonCodec.intOr("version", d#version, root),
          id = JsonCodec.stringOr("id", d#id, root),
          name = JsonCodec.stringOr("name", d#name, root),
          rows = Map.get("rows", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#rows),
          props = Map.get("props", root)
              |> Option.flatMap(JsonCodec.decodeList(propFromJson))
              |> Option.getWithDefault(d#props),
          exits = Map.get("exits", root)
              |> Option.flatMap(JsonCodec.decodeList(exitFromJson))
              |> Option.getWithDefault(d#exits),
          soul = Map.get("soul", root) |> Option.flatMap(soulFromJson),
          triggers = Map.get("triggers", root)
              |> Option.flatMap(JsonCodec.decodeList(triggerFromJson))
              |> Option.getWithDefault(d#triggers) }

    def propFromJson(json: Json): Option[Prop] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { kind = JsonCodec.stringOr("kind", "", obj),
              name = JsonCodec.stringOr("name", "", obj),
              lines = Map.get("lines", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil),
              take = JsonCodec.stringOr("take", "", obj),
              cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) } })

    def triggerFromJson(json: Json): Option[Trigger] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) },
              // 知らない発火のしかたは「踏む」に倒す（打ち間違えても遊びは止まらない）。
              on = match JsonCodec.stringOr("on", "step", obj) {
                  case "inspect" => "inspect"
                  case "enter"   => "enter"
                  case _         => "step"
              },
              needs = JsonCodec.stringOr("needs", "", obj),
              says = Map.get("says", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil),
              gives = JsonCodec.stringOr("gives", "", obj),
              once = JsonCodec.boolOr("once", true, obj) })

    def soulFromJson(json: Json): Option[Soul] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) },
              lines = Map.get("lines", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil),
              reply = Map.get("reply", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil),
              needs = JsonCodec.stringOr("needs", "", obj) })

    def exitFromJson(json: Json): Option[Exit] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) },
              toRoom = JsonCodec.stringOr("to", "", obj),
              entry = { x = JsonCodec.intOr("entryX", 0, obj),
                        y = JsonCodec.intOr("entryY", 0, obj) },
              needs = JsonCodec.stringOr("needs", "", obj),
              needsLight = JsonCodec.boolOr("needsLight", false, obj) })

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())
}
