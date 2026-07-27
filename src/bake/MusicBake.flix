// MusicBake — 楽譜（assets/kaidan.music.json）から、音楽室のピアノの WAV を assets/sfx/ へ焼く。
// 録音素材は持たない。ピアノらしさは 3 つで出す（どれか 1 つでも欠けるとオルガンになる）:
//
//   打鍵    ハンマーが弦を叩く一瞬の雑音。音の頭に「コッ」が無いと、鳴り始めが息を吹き込んだ
//           ような立ち上がりになり、鍵盤ではなく笛の仲間に聞こえる。
//   二段の減衰  弾いた直後にすとんと落ち、そのあと長く尾を引く。一定の速さで減らすと
//           「ずっと同じ強さで鳴っている」=オルガンの持続音になる。
//   倍音の寿命差  高い倍音ほど速く死ぬ。だから鳴り始めは硬く、伸びるほど丸くなる。
//           倍音を同じ速さで減らすと、最後まで硬いままの電子オルガンになる。
//
// 弦の張りで倍音は整数倍より少し高くつり上がる（inharmonicity）。この僅かなずれが
// ピアノ特有のうねりを生む — 整数倍ちょうどで足すと、澄みすぎて機械の音になる。
//
// 効果音（SfxBake）と分けてあるのは焼く時間の都合 — こちらは 1 曲で十数万サンプルあり、
// つまみを動かすたびに焼き直していたら手が止まる。焼くのは make music のときだけ。
mod MusicBake {

    /// 繰り返す曲は端で切ると「プツッ」と鳴るので、頭と尻に短い出入りを付ける（秒）。
    def edgeFade(): Float64 = 0.03

    /// 倍音をどこまで並べるか（Hz）。**本数でなく上の端で決める** —
    /// 本数を固定すると低い音ほど倍音が足りず（低い C# なら 8 本で 550Hz 止まり）、
    /// 芯だけの丸い音＝オルガンに寄る。ピアノの低音は高い倍音まで詰まっている。
    def topHz(): Float64 = 6500.0

    /// 1 音に並べる倍音の本数（多すぎると焼くのが遅いだけなので上限を置く）。
    def partialsFor(freq: Float64): Int32 =
        Float64.tryToInt32(topHz() / Float64.max(20.0, freq))
            |> Option.getWithDefault(8)
            |> Int32.min(28) |> Int32.max(4)

    /// 倍音の弱まり方。**等比でなく冪** — 等比（bright の k 乗）だと 4 本目で 1/20 になり、
    /// いくら本数を並べても高い所が消えて丸い音のままになる。実際の弦は 1/k^p で減る。
    /// bright 0 → 4.0（芯だけ・丸い）、bright 1 → 0.8（倍音だらけ・硬い）。
    def rolloffOf(bright: Float64): Float64 =
        4.0 - 3.2 * Float64.max(0.0, Float64.min(1.0, bright))

    /// 高い倍音がどれだけ速く死ぬか（1 本上がるごとに減衰がこの割合ずつ増える）。
    def partialDecay(): Float64 = 0.55

    /// 弦の張りによる倍音のつり上がり。低音側ほど大きいが、ここは 1 つの値で足りる。
    def inharmonic(): Float64 = 0.0004

    /// 打鍵の当たりの長さ（秒）。これより長いと雑音が音色として聞こえてしまう。
    def knockMs(): Float64 = 0.008

    /// 二段の減衰のうち、速く落ちるほうの取り分と、その速さの倍率。
    def fastShare(): Float64 = 0.62
    def fastRate(): Float64 = 5.0

    pub def all(): Unit \ IO =
        match (run { MusicDoc.load(MusicDoc.path()) } with Fs.FileRead.runWithIO) {
            case None      =>
                println("music: ${MusicDoc.path()} が読めないので焼かない（既存の WAV を残す）")
            case Some(doc) =>
                doc#tunes |> List.forEach(entry -> {
                    let (name, tune) = entry;
                    let samples = render(doc, tune);
                    let path = "assets/sfx/${name}.wav";
                    SfxSynth.writeBytes(path,
                        SfxSynth.wavBytes({ sampleRate = doc#sampleRate }, samples));
                    println("baked: ${path}（${List.length(samples)} サンプル）")
                })
        }

    /// 曲 1 つぶんのサンプル列。長さは「最後の音が鳴り終わる拍」で決まる。
    pub def render(doc: MusicDoc.Doc, tune: MusicDoc.Tune): List[Float64] =
        let spb = 60.0 / Float64.max(1.0, doc#bpm);
        let seconds = endBeat(tune) * spb;
        let total = Float64.tryToInt32(seconds * Int32.toFloat64(doc#sampleRate))
                        |> Option.getWithDefault(0);
        let sr = Int32.toFloat64(doc#sampleRate);
        let voices = tune#notes |> List.map(note -> voiceOf(spb, tune, note));
        let raw = List.range(0, total) |> List.map(n -> {
            let t = Int32.toFloat64(n) / sr;
            voices |> List.foldLeft((acc, v) -> acc + sampleOf(v, n, t), 0.0)
        });
        normalized(tune#peak * doc#volume, raw) |> edged(sr, tune#looping)

    /// 最後の音が鳴り終わる拍（曲の長さ）。
    def endBeat(tune: MusicDoc.Tune): Float64 =
        tune#notes |> List.foldLeft((acc, note) -> Float64.max(acc, note#at + note#len), 0.0)

    /// 鳴らす準備の済んだ 1 音（秒の世界へ直した音符）。
    type alias Voice = { start = Float64, len = Float64, freq = Float64,
                         gain = Float64, decay = Float64, bright = Float64,
                         knock = Float64, partials = Int32 }

    def voiceOf(spb: Float64, tune: MusicDoc.Tune, note: MusicDoc.Note): Voice =
        { start = note#at * spb,
          len = note#len * spb,
          freq = freqOf(note#midi),
          gain = note#gain,
          decay = tune#decay,
          bright = tune#bright,
          knock = tune#knock,
          partials = partialsFor(freqOf(note#midi)) }

    /// MIDI 番号 → Hz（69 = A4 = 440Hz、半音で 2 の 12 乗根倍）。
    pub def freqOf(midi: Float64): Float64 =
        440.0 * Float64.pow(base = 2.0, (midi - 69.0) / 12.0)

    /// e^-x（標準の指数関数が無いので 2 の冪で表す。1/ln2 = 1.4426950408889634）。
    def decayOf(x: Float64): Float64 =
        Float64.pow(base = 2.0, -x * 1.4426950408889634)

    /// 1 音の、サンプル番号 n（時刻 t）での波。鳴る前と鳴り終わったあとは 0。
    def sampleOf(v: Voice, n: Int32, t: Float64): Float64 =
        let dt = t - v#start;
        if (dt < 0.0 or dt >= v#len) 0.0
        else v#gain * (tailOf(v, dt) * (stringOf(v, dt) + knockOf(v, n, dt)))

    /// 打鍵。ハンマーが弦に当たる数ミリ秒だけ鳴る雑音。番号から決まるので毎回同じ音になる。
    def knockOf(v: Voice, n: Int32, dt: Float64): Float64 =
        if (dt >= knockMs()) 0.0
        else {
            let shape = 1.0 - dt / knockMs();
            v#knock * shape * shape * hashNoise(n)
        }

    /// -1〜1 の擬似乱数（サンプル番号の純粋な関数 — 焼き直しても同じ波になる）。
    def hashNoise(n: Int32): Float64 =
        let h = n * 374761393 + 668265263;
        Int32.toFloat64(Int32.modulo(h * (h + 30011), 20001) - 10000) / 10000.0

    /// 弦の鳴り。倍音を bright の累乗で重ね、高い倍音ほど速く殺す。
    /// 倍音の高さは整数倍より少し上（弦の張り）— このずれがピアノのうねりになる。
    def stringOf(v: Voice, dt: Float64): Float64 =
        List.range(1, v#partials + 1) |> List.foldLeft((acc, k) -> {
            let kf = Int32.toFloat64(k);
            let stretch = RenderUtil.sqrtF(1.0 + inharmonic() * kf * kf);
            let amp = Float64.pow(base = kf, -rolloffOf(v#bright))
                          * decayOf(v#decay * partialDecay() * (kf - 1.0) * dt);
            acc + amp * RenderUtil.sinF(6.283185307179586 * v#freq * kf * stretch * dt)
        }, 0.0)

    /// 全体の減衰。弾いた直後にすとんと落ちる速い成分と、長く尾を引く遅い成分の重ね。
    /// 最後の 60ms は 0 へ引き落とす — 途中で切ると、そこで「プツッ」と鳴る。
    def tailOf(v: Voice, dt: Float64): Float64 =
        let attack = Float64.min(1.0, dt / 0.001);
        let fast = fastShare() * decayOf(v#decay * fastRate() * dt);
        let slow = (1.0 - fastShare()) * decayOf(v#decay * dt);
        let cut = Float64.min(1.0, Float64.max(0.0, (v#len - dt) / 0.06));
        attack * (fast + slow) * cut

    /// 山が peak に届くように全体を伸ばす（音が小さすぎ・割れるのを防ぐ）。
    def normalized(peak: Float64, samples: List[Float64]): List[Float64] =
        let top = samples |> List.foldLeft((acc, s) -> Float64.max(acc, Float64.abs(s)), 0.0);
        if (top <= 0.0) samples
        else samples |> List.map(s -> s * peak / top)

    /// 頭と尻の出入り。繰り返す曲だけに付ける（1 度きりの音は頭を鈍らせたくない）。
    def edged(sr: Float64, looping: Bool, samples: List[Float64]): List[Float64] =
        if (not looping) samples
        else {
            let n = Float64.max(1.0, edgeFade() * sr);
            let len = Int32.toFloat64(List.length(samples));
            List.zipWith((i, s) -> {
                let fi = Int32.toFloat64(i);
                let inGain = Float64.min(1.0, fi / n);
                let outGain = Float64.min(1.0, (len - fi) / n);
                s * inGain * outGain
            }, List.range(0, List.length(samples)), samples)
        }
}
