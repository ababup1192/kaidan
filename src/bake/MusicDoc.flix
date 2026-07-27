// MusicDoc — assets/kaidan.music.json（音楽室から漏れてくるピアノの楽譜）を読む codec。
// 音符の並びと音色のつまみだけを持ち、波形サンプルは持たない（MusicBake が計算で組み立てる）。
//
// fail-open の向きは SfxDoc と同じで、既定値でなく None へ倒す —
// 楽譜に「無難な既定値」は無く、既定値で焼くと assets/sfx/ の WAV を上書きしてしまう。
// 読めないときは焼かない（焼いてある WAV がそのまま正）。
mod MusicDoc {
    use Util.Json.Json

    /// 音符 1 つ。at = 鳴り出す拍、len = 響いている長さ（拍）、
    /// midi = 音の高さ（60 = 中央のド）、gain = その 1 音の強さ。
    pub type alias Note = { at = Float64, len = Float64, midi = Float64, gain = Float64 }

    /// 曲 1 つ。looping = 繰り返すか（project.json の sounds と合わせる）、
    /// decay = 1 音が消えるまでの速さ、bright = 倍音の強さ、peak = 仕上げの最大振幅、
    /// knock = 打鍵の当たりの強さ（ハンマーが弦を叩く一瞬の雑音。0 にするとオルガンになる）。
    pub type alias Tune = { looping = Bool, decay = Float64, bright = Float64,
                            peak = Float64, knock = Float64, notes = List[Note] }

    /// 楽譜ぜんぶ。tunes は名前順（焼く順が毎回同じになる）。
    pub type alias Doc = { version = Int32, sampleRate = Int32, bpm = Float64,
                           volume = Float64, tunes = List[(String, Tune)] }

    pub def path(): String = "assets/kaidan.music.json"

    pub def load(p: String): Option[Doc] \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult |> Result.toOption |> Option.flatMap(fromJson)

    /// テキストから Doc へ。壊れていたら None（既定値を作らない — 冒頭の理由を参照）。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.flatMap(fromRoot)

    def fromRoot(root: Map[String, Json]): Option[Doc] =
        Map.get("tunes", root)
            |> Option.flatMap(JsonCodec.decodeStringMap(tuneFromJson))
            |> Option.map(tunes ->
                { version = JsonCodec.intOr("version", 1, root),
                  sampleRate = JsonCodec.intOr("sampleRate", 11025, root),
                  bpm = JsonCodec.floatOr("bpm", 60.0, root),
                  volume = JsonCodec.floatOr("volume", 0.55, root),
                  tunes = Map.toList(tunes) })

    def tuneFromJson(json: Json): Option[Tune] =
        JsonCodec.expectObject(json) |> Option.flatMap(obj ->
            Map.get("notes", obj)
                |> Option.flatMap(JsonCodec.decodeList(noteFromJson))
                |> Option.map(notes ->
                    { looping = JsonCodec.boolOr("looping", false, obj),
                      decay = JsonCodec.floatOr("decay", 1.0, obj),
                      bright = JsonCodec.floatOr("bright", 0.4, obj),
                      peak = JsonCodec.floatOr("peak", 0.8, obj),
                      knock = JsonCodec.floatOr("knock", 0.35, obj),
                      notes = notes }))

    def noteFromJson(json: Json): Option[Note] =
        JsonCodec.expectObject(json) |> Option.map(obj ->
            { at = JsonCodec.floatOr("at", 0.0, obj),
              len = JsonCodec.floatOr("len", 1.0, obj),
              midi = JsonCodec.floatOr("midi", 60.0, obj),
              gain = JsonCodec.floatOr("gain", 1.0, obj) })
}
