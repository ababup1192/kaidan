// FloorDoc — kaidan.floor.json（床板の質感）の宣言ドキュメント層。
// 置くのは「何度も見比べて決め直す数値」だけ — 板の太さ・長さと、溝や木目の濃さ。
// 段違い張りの並べ方や木目の走らせ方（描き方そのもの）は View に置く（ロジックは Doc に書かない）。
// 色は theme の floor から導くので、ここには濃さ（0〜1）だけ置く。
// fail-open: 読めない・壊れているときは defaults() へ倒す。
mod FloorDoc {
    use Util.Json.Json

    /// 床板の質感。plankWidth = 板 1 枚の幅（横に走る細板の太さ px）、
    /// plankMin / plankVar = 板 1 枚の長さ px（plankMin 以上 plankMin+plankVar 未満）、
    /// tone = 板ごとの色みのばらつき（0 で全部同じ色）、
    /// seam = 板と板の間の溝の暗さ、butt = 木口（板の端の縦線）の暗さ、
    /// grainDark / grainLight = 木目の筋の濃さ（暗い筋・明るい筋）。どれも 0〜1。
    pub type alias Doc = {
        version = Int32,
        plankWidth = Float64,
        plankMin = Float64,
        plankVar = Float64,
        tone = Float64,
        seam = Float64,
        butt = Float64,
        grainDark = Float64,
        grainLight = Float64
    }

    pub def path(): String = "assets/kaidan.floor.json"

    /// コード側の既定値（assets/kaidan.floor.json と同じ値から出発する）。
    pub def defaults(): Doc =
        { version = 1,
          plankWidth = 8.0,
          plankMin = 96.0,
          plankVar = 96.0,
          tone = 0.055,
          seam = 0.34,
          butt = 0.22,
          grainDark = 0.10,
          grainLight = 0.06 }

    /// テキストから Doc へ（fail-open）。欠けた欄は既定値。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        // 幅は 2px 未満・マスより太いと床に見えないので詰める。長さは 8px 未満だと
        // 板ではなく点線になるので詰める。濃さは 0〜1（それ以外は絵にならない）。
        { version = JsonCodec.intOr("version", d#version, root),
          plankWidth = clamp(2.0, World.tileSize(),
                             JsonCodec.floatOr("plankWidth", d#plankWidth, root)),
          plankMin = clamp(8.0, 1024.0, JsonCodec.floatOr("plankMin", d#plankMin, root)),
          plankVar = clamp(0.0, 1024.0, JsonCodec.floatOr("plankVar", d#plankVar, root)),
          tone = unit(JsonCodec.floatOr("tone", d#tone, root)),
          seam = unit(JsonCodec.floatOr("seam", d#seam, root)),
          butt = unit(JsonCodec.floatOr("butt", d#butt, root)),
          grainDark = unit(JsonCodec.floatOr("grainDark", d#grainDark, root)),
          grainLight = unit(JsonCodec.floatOr("grainLight", d#grainLight, root)) }

    def clamp(lo: Float64, hi: Float64, v: Float64): Float64 =
        Float64.min(hi, Float64.max(lo, v))

    def unit(v: Float64): Float64 = clamp(0.0, 1.0, v)

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())
}
