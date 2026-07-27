// SfxDoc — assets/kaidan.sfx.json（音の記述: バンドごとの音量の時間曲線）を読む codec。
// この Doc は生成物（tools/sfx-analyze.py が録音を分析して書く）で、
// エンジンはこの記述だけから音を計算で構築する（SfxResynth）。波形サンプルは持たない。
//
// fail-open の向きが他の Doc と逆で、既定値でなく None へ倒す —
// 音の記述に「無難な既定値」は存在せず、既定値で焼くと壊れた記述の音が
// assets/sfx/ の WAV を上書きしてしまう。読めないときは焼かない（既存の WAV が残る）が正しい。
mod SfxDoc {
    use Util.Json.Json

    /// 1 バンド = 山の位置 freq(Hz)・鋭さ q・振幅 gain と、0〜1 の包絡 env
    /// （hop サンプル刻みの折れ線。バンド内最大で 1 に正規化済み。実際の振幅 = gain × env）。
    pub type alias Band = { freq = Float64, q = Float64, gain = Float64,
                            env = Vector[Float64] }

    /// 1 音 = 仕上げのピーク peak（WAV の最大振幅をここへ揃える）と、鳴るバンドの束。
    pub type alias Sound = { peak = Float64, bands = List[Band] }

    /// 記述ぜんぶ。sounds は名前順に並べる（焼く順が Map の並びで決まり、毎回同じになる）。
    pub type alias Doc = { version = Int32, sampleRate = Int32, hop = Int32,
                           sounds = List[(String, Sound)] }

    pub def path(): String = "assets/kaidan.sfx.json"

    /// テキストから Doc へ。壊れていたら None（既定値を作らない — 冒頭の理由を参照）。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.flatMap(fromRoot)

    def fromRoot(root: Map[String, Json]): Option[Doc] =
        Map.get("sounds", root)
            |> Option.flatMap(JsonCodec.decodeStringMap(soundFromJson))
            |> Option.map(sounds ->
                { version = JsonCodec.intOr("version", 1, root),
                  sampleRate = JsonCodec.intOr("sampleRate", 22050, root),
                  hop = JsonCodec.intOr("hop", 32, root),
                  sounds = Map.toList(sounds) })

    def soundFromJson(json: Json): Option[Sound] =
        JsonCodec.expectObject(json) |> Option.flatMap(obj ->
            Map.get("bands", obj)
                |> Option.flatMap(JsonCodec.decodeList(bandFromJson))
                |> Option.map(bands ->
                    { peak = JsonCodec.floatOr("peak", 0.0, obj), bands = bands }))

    def bandFromJson(json: Json): Option[Band] =
        JsonCodec.expectObject(json) |> Option.flatMap(obj ->
            Map.get("env", obj)
                |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectFloat))
                |> Option.map(env ->
                    { freq = JsonCodec.floatOr("freq", 0.0, obj),
                      q = JsonCodec.floatOr("q", 1.0, obj),
                      gain = JsonCodec.floatOr("gain", 0.0, obj),
                      env = List.toVector(env) }))

    /// path の Doc を読む。読めない・壊れているときは None（呼び側は焼かずスキップ）。
    pub def load(p: String): Option[Doc] \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult |> Result.toOption |> Option.flatMap(fromJson)
}
