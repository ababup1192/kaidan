// GameDoc — kaidan.game.json（ゲーム全体の始まりと、画面に出る文言）の宣言ドキュメント層。
// 「どの廊下のどのマスから始めるか」と表紙・落下画面の言葉だけを持つ。
// 廊下そのものの形は部屋ごとの *.map.json（MapDoc）側 — 文言を部屋ごとに写さないための分け方。
// fail-open — 読めない・壊れているときは defaults() へ倒し、ゲームは必ず起動する。
mod GameDoc {
    use Util.Json.Json

    /// title / subtitle / hint は表紙の文言、fallen / fallenHint は落ちたときの文言、
    /// startRoom = はじめの部屋の id、start = はじめに倒れているマス、
    /// opening = 倒れたまま言う言葉、rising = 起き上がってから言う言葉、
    /// found = 懐中電灯を拾った拍に言う言葉（言い終えてから明かりが点く）
    /// （どちらも 1 つ = 1 回の送り。opening が空なら倒れずにすぐ立っている）、
    /// keyFound = 鍵を手に入れた拍の言葉（鍵そのものが言葉を持たないときの受け皿）、
    /// locked = 錠のかかった扉を押した拍の言葉（どの鍵が要るかは言わない — 探すのは遊ぶ人の仕事）、
    /// unlocking = 持っている鍵で錠を開ける拍の言葉（開けたことが分かるように、
    /// この一言が済んでから扉をくぐる）、
    /// needLight = 明かりの要る出口を、手ぶらで押した拍の言葉。
    pub type alias Doc = {
        version = Int32,
        title = String,
        subtitle = String,
        hint = String,
        fallen = String,
        fallenHint = String,
        startRoom = String,
        // 歩き出した拍に勝手に演じるイベントシーンの id(空なら無し)。
        prologue = String,
        start = Grid.Cell,
        opening = List[String],
        rising = List[String],
        found = List[String],
        keyFound = List[String],
        locked = List[String],
        unlocking = List[String],
        needLight = List[String]
    }

    pub def path(): String = "assets/kaidan.game.json"

    pub def defaults(): Doc =
        { version = 1,
          title = "夜の廊下",
          subtitle = "床がぬけている。灯りは手のなかの一本だけ",
          hint = "Zキーではじめる",
          fallen = "床がぬけた",
          fallenHint = "Zキーでもう一度",
          startRoom = "hall1",
          prologue = "",
          start = { x = 2, y = 3 },
          opening = "……ここ どこ" :: "わたし 何して いたんだっけ……" :: Nil,
          rising = "うす暗いけど 歩いてみよう" :: "灯りに なる物 ないかな" :: Nil,
          found = "よかったぁ……" :: "懐中電灯だ 電池も ありそう" :: Nil,
          keyFound = "かぎだ……" :: "どこかの とびらの ものかな" :: Nil,
          locked = "かぎが かかってる" :: Nil,
          unlocking = "……あいた" :: Nil,
          needLight = "まっくらで さきへ すすめない" :: "あかりに なる ものを さがそう" :: Nil }

    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        { version = JsonCodec.intOr("version", d#version, root),
          title = JsonCodec.stringOr("title", d#title, root),
          subtitle = JsonCodec.stringOr("subtitle", d#subtitle, root),
          hint = JsonCodec.stringOr("hint", d#hint, root),
          fallen = JsonCodec.stringOr("fallen", d#fallen, root),
          fallenHint = JsonCodec.stringOr("fallenHint", d#fallenHint, root),
          startRoom = JsonCodec.stringOr("startRoom", d#startRoom, root),
          prologue = JsonCodec.stringOr("prologue", d#prologue, root),
          start = Map.get("start", root)
              |> Option.flatMap(cellFromJson)
              |> Option.getWithDefault(d#start),
          opening = Map.get("opening", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#opening),
          rising = Map.get("rising", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#rising),
          found = Map.get("found", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#found),
          keyFound = Map.get("keyFound", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#keyFound),
          locked = Map.get("locked", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#locked),
          unlocking = Map.get("unlocking", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#unlocking),
          needLight = Map.get("needLight", root)
              |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
              |> Option.getWithDefault(d#needLight) }

    def cellFromJson(json: Json): Option[Grid.Cell] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { x = JsonCodec.intOr("x", 0, obj), y = JsonCodec.intOr("y", 0, obj) })

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())
}
