// MapDoc — 部屋 1 枚（*.map.json）の宣言ドキュメント層。**1 ファイル = 1 部屋**。
// 床板と板壁と穴の rows・置く物（掛け時計・掛け軸・黒板・机）・別の部屋への出口・
// 人魂の居場所と言葉を持つ。
// 部屋の束（どのファイルを読むか・id から引く）は Rooms、始まりの部屋と文言は GameDoc。
// 歩ける・落ちる・移るの規則はコード（World）側。
// マスは 16px、盤は 20×15 マス = 320×240px（RPGツクール2000 と同じ規格）。
// fail-open — 読めない・壊れているときは defaults() へ倒し、ゲームは必ず起動する。
mod MapDoc {
    use Util.Json.Json

    /// 部屋に置く物。cell = 置くマス。kind は
    ///   壁にかける物: "clock"（振り子時計）/ "scroll"（掛け軸）/ "door"（引き戸）/
    ///                 "blackboard" "blackboard2"（黒板。板書ちがい）/ "staffboard"（五線譜の黒板）/
    ///                 "portraitA" "portraitB"（作曲家の肖像画）
    ///   階段:         "stairs"（上り）/ "stairsDown"（下り）。踏めるマスで、移るのは出口の役目
    ///   床に置く物:   "desk"（児童の机）/ "chair"（椅子）/ "pianoChair"（ピアノの黒い椅子）/
    ///                 "podium"（教卓）/
    ///                 "shelf"（ランドセルの棚。上の水槽で小魚が泳ぐ）/ "vase"（花瓶）/
    ///                 "piano"（グランドピアノ）。どれも通れない
    ///   拾える物:     "torch"（懐中電灯。踏んだマスで拾い、以後は手に持つ）
    /// 知らない kind は描かれない（fail-open）。どの kind が通れないかは規則なのでコード（World）側。
    pub type alias Prop = { kind = String, cell = Grid.Cell }

    /// 人魂。cell = 現れるマス、lines = 話しかけたときの言葉（順に出る）、
    /// reply = はじめて言葉を聞いたあとに女の子が返すひとこと（空なら何も言わない）。
    /// 部屋が宣言していなければ居ない。
    pub type alias Soul = { cell = Grid.Cell, lines = List[String], reply = List[String] }

    /// 別の部屋への出口。cell = 踏むと移るマス、toRoom = 行き先の部屋の id、
    /// entry = 行き先で立つマス。
    pub type alias Exit = { cell = Grid.Cell, toRoom = String, entry = Grid.Cell }

    /// 廊下 1 枚。id = 出口の to が指す名前、name = 人が読む呼び名、
    /// rows = マスの文字格子（'#' = 板壁、'o' = 床がぬけた穴、それ以外は床板）。
    pub type alias Doc = {
        version = Int32,
        id = String,
        name = String,
        rows = List[String],
        props = List[Prop],
        exits = List[Exit],
        soul = Option[Soul]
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
          soul = None }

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
          soul = Map.get("soul", root) |> Option.flatMap(soulFromJson) }

    def propFromJson(json: Json): Option[Prop] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { kind = JsonCodec.stringOr("kind", "", obj),
              cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) } })

    def soulFromJson(json: Json): Option[Soul] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) },
              lines = Map.get("lines", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil),
              reply = Map.get("reply", obj)
                  |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                  |> Option.getWithDefault(Nil) })

    def exitFromJson(json: Json): Option[Exit] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { cell = { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) },
              toRoom = JsonCodec.stringOr("to", "", obj),
              entry = { x = JsonCodec.intOr("entryX", 0, obj),
                        y = JsonCodec.intOr("entryY", 0, obj) } })

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())
}
