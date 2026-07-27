// SfxTuneDoc — kaidan.sfxtune.json（効果音の調整つまみ）の宣言ドキュメント層。
// 音の中身（バンドごとの音量の時間曲線）は kaidan.sfx.json 側の生成物で、こちらは
// それに掛ける変換だけを持つ。だから**録音を測り直さずに音を作り替えられる**
// （Studio でスライダーを動かして焼き直すと、その場で別の床・別の時計になる）。
// fail-open — 読めない・欄が欠けているときは「素通し」（何も変えない）へ倒す。
mod SfxTuneDoc {
    use Util.Json.Json

    /// 1 音ぶんのつまみ。volume = 音量（**焼き直さずに実行中に効く**唯一のつまみ。
    /// OpenAL の音源ごとの gain へそのまま渡す）、pitch = 高さ（バンドの中心をまとめて何倍にするか）、
    /// speed = 鳴りの速さ（時間曲線の伸び縮み）、bright = 明るさ（高い側の重み）、
    /// attack = アタック（頭が最大へ届くまでの ms。0 で録音のまま）、
    /// release = リリース（頭が立ってから消えるまでの ms。0 で削らない）、room = 部屋の響き、
    /// grain = 雑音の種（別のテイクになる）、balance = 2 つの成分の釣り合い。
    pub type alias Tune = {
        volume = Float64,
        pitch = Float64,
        speed = Float64,
        bright = Float64,
        attack = Float64,
        release = Float64,
        room = Float64,
        grain = Int32,
        balance = Float64
    }

    pub def path(): String = "assets/kaidan.sfxtune.json"

    /// 素通し（何も変えない）。読めないとき・宣言の無い音はこれになる。
    pub def neutral(): Tune =
        { volume = 1.0, pitch = 1.0, speed = 1.0, bright = 1.0,
          attack = 0.0, release = 0.0, room = 0.0, grain = 0, balance = 0.5 }

    /// 音の名前 → つまみ。宣言の無い名前は素通し。
    pub def tuneOf(table: Map[String, Tune], name: String): Tune =
        Map.get(name, table) |> Option.getWithDefault(neutral())

    /// 全体の音量（master）。読めないときは 1.0。
    pub def masterOf(text: String): Float64 =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(root -> JsonCodec.floatOr("master", 1.0, root))
            |> Option.getWithDefault(1.0)

    /// 音の名前をトップレベルの欄にする（sounds で 1 段包まない）— Studio の方言では
    /// 入れ子の record が節の中に書けず、音ごとにタブを分けるほうが使いやすいため。
    /// version / note / master は音の名前ではないので読み飛ばす。
    pub def fromJson(text: String): Option[Map[String, Tune]] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(root -> root
                |> Map.filterWithKey((key, _) ->
                    key != "version" and key != "note" and key != "master")
                |> Map.map(tuneFromJson))

    /// つまみ 1 音ぶんの JSON テキスト → Tune。読めなければ素通し。
    /// 常駐の焼き係が「保存を待たずに、渡された値で焼く」ために使う。
    pub def tuneFromText(text: String): Tune =
        JsonCompat.parse(String.trim(text))
            |> Option.map(tuneFromJson)
            |> Option.getWithDefault(neutral())

    def tuneFromJson(json: Json): Tune =
        let d = neutral();
        match JsonCodec.expectObject(json) {
            case None      => d
            case Some(obj) =>
                { volume = JsonCodec.floatOr("volume", d#volume, obj),
                  pitch = JsonCodec.floatOr("pitch", d#pitch, obj),
                  speed = JsonCodec.floatOr("speed", d#speed, obj),
                  bright = JsonCodec.floatOr("bright", d#bright, obj),
                  attack = JsonCodec.floatOr("attack", d#attack, obj),
                  release = JsonCodec.floatOr("release", d#release, obj),
                  room = JsonCodec.floatOr("room", d#room, obj),
                  grain = JsonCodec.intOr("grain", d#grain, obj),
                  balance = JsonCodec.floatOr("balance", d#balance, obj) }
        }

    /// path の Doc を読む。読めない・壊れているときは空の表と全体音量 1.0（＝全部素通し）。
    pub def load(p: String): { master = Float64, sounds = Map[String, Tune] } \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        let text = readResult |> Result.toOption |> Option.getWithDefault("");
        { master = masterOf(text),
          sounds = fromJson(text) |> Option.getWithDefault(Map.empty()) }
}
