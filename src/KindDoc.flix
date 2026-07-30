// KindDoc — kaidan.kind.json（手触りの数値）の宣言ドキュメント層。
// Doc は「初期値の宣言」まで: 規則（歩き方・落ち方）と光の描き方はコード側。
// 移動速度は RPGツクール2000 と同じ 1〜6 の段で持ち、秒への読み替えはここが担う
// （ツクールの数え方をゲームの規則から切り離しておくため）。
// fail-open — 読めない・壊れているときは defaults() へ倒し、ゲームは必ず起動する。
mod KindDoc {
    use Util.Json.Json

    /// 手触りの数値。moveSpeed = 女の子の移動速度（ツクールと同じ 1〜6。4 が標準）、
    /// sight = 見えるまわりの広さ（マス。懐中電灯を拾う前）、
    /// torchSight = 懐中電灯を拾ったあとの広さ（マス。ここを広げると遠くまで見える）、
    /// haze = 見えている円の中にも掛かる夜の暗さ（0〜1）、
    /// darkness = 見える円の外の闇の濃さ（0〜1。1 で真っ暗）、
    /// torchDarkness = 懐中電灯を拾ったあとの外の闇の濃さ、torchGlow = 灯りのにじみの強さ、
    /// soulSpeed = 人魂の移動速度（同じ 1〜6。遅いほど漂って見える）、
    /// soulRest = 人魂が次の一歩まで留まる秒数、cps = 言葉が出る速さ（1 秒あたりの文字数）。
    pub type alias Doc = {
        version = Int32,
        moveSpeed = Int32,
        sight = Float64,
        torchSight = Float64,
        haze = Float64,
        darkness = Float64,
        torchDarkness = Float64,
        torchGlow = Float64,
        soulSpeed = Int32,
        soulRest = Float64,
        cps = Float64
    }

    pub def path(): String = "assets/kaidan.kind.json"

    /// コード側の既定値（assets/kaidan.kind.json と同じ値から出発する）。
    pub def defaults(): Doc =
        { version = 1, moveSpeed = 4, sight = 2.0, torchSight = 5.0, haze = 0.45, darkness = 0.94,
          torchDarkness = 0.90, torchGlow = 0.30,
          soulSpeed = 2, soulRest = 1.4, cps = 12.0 }

    // ── ツクールの数え方 → 秒 ──

    /// ツクールが 1 秒に進めるフレーム数。
    def fps(): Float64 = 60.0

    /// 移動速度の段（1〜6）。範囲外は近いほうへ寄せる。
    def speedStep(step: Int32): Int32 =
        Int32.max(1, Int32.min(6, step))

    /// 1 マス渡るのにかかる秒数。ツクールはマスを 256 に割り、1 フレームに
    /// 4×2^(段-1) だけ進めるので、段が 1 上がるごとに要る時間は半分になる。
    pub def secondsPerStep(step: Int32): Float64 =
        let table = 64.0 :: 32.0 :: 16.0 :: 8.0 :: 4.0 :: 2.0 :: Nil;
        (List.nth(speedStep(step) - 1, table) |> Option.getWithDefault(8.0)) / fps()

    /// 女の子が 1 マス歩くのにかかる秒数（標準の 4 なら 8 フレーム = 0.133 秒）。
    pub def secondsPerTile(doc: Doc): Float64 =
        secondsPerStep(doc#moveSpeed)

    /// 歩行グラフィックを 1 コマ送る間隔。移動速度 1〜6 をツクール2000の
    /// 15 / 12 / 9 / 6 / 3 / 1 フレームへ対応させる。標準の速度4なら0.1秒。
    /// マスを渡る時計とは分けるので、8フレームの着地ごとに同じ足へ戻らない。
    pub def animInterval(doc: Doc): Float64 =
        let table = 15.0 :: 12.0 :: 9.0 :: 6.0 :: 3.0 :: 1.0 :: Nil;
        (List.nth(speedStep(doc#moveSpeed) - 1, table) |> Option.getWithDefault(6.0)) / fps()

    /// 人魂が 1 マス漂うのにかかる秒数。
    pub def soulSecondsPerTile(doc: Doc): Float64 =
        secondsPerStep(doc#soulSpeed)

    // ── JSON からの読み込み ──

    /// テキストから Doc へ（fail-open）。JSON でない・形が違うフィールドは既定へ倒す。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        { version = JsonCodec.intOr("version", d#version, root),
          moveSpeed = JsonCodec.intOr("moveSpeed", d#moveSpeed, root),
          haze = JsonCodec.floatOr("haze", d#haze, root),
          darkness = JsonCodec.floatOr("darkness", d#darkness, root),
          torchDarkness = JsonCodec.floatOr("torchDarkness", d#torchDarkness, root),
          sight = JsonCodec.floatOr("sight", d#sight, root),
          torchSight = JsonCodec.floatOr("torchSight", d#torchSight, root),
          torchGlow = JsonCodec.floatOr("torchGlow", d#torchGlow, root),
          soulSpeed = JsonCodec.intOr("soulSpeed", d#soulSpeed, root),
          soulRest = JsonCodec.floatOr("soulRest", d#soulRest, root),
          cps = JsonCodec.floatOr("cps", d#cps, root) }

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())
}
