// SfxResynth — 音の記述（SfxDoc）から波形を組み立てる再合成器（バンド・ボコーダ方式）。
// 分析器 tools/sfx-analyze.py と対になっている: バンド表・biquad（RBJ 型）の係数式・
// ハッシュ雑音の式は向こうと同じに保つこと。片方だけ変えると、答え合わせに使う
// debug/sfx-resynth/*.resynth.wav（Python が焼いた正解）とサンプル単位で食い違う。
//
// 1 バンド = 決定的なハッシュ雑音 → biquad バンドパス → RMS を 1 に正規化
//          → 包絡（hop サンプル刻みの折れ線を階段展開）× gain を乗算。
// 全バンドを足し、最後に最大振幅を peak へ揃える。
//
// 64 バンド × 数千サンプルの逐次フィルタなので List でなく Region + Array で回す
// （List の fold だと分オーダーになる。Array なら全音で 1 秒未満）。
mod SfxResynth {

    def tau(): Float64 = 6.283185307179586

    /// 分析器と同じ 64 バンド（70〜9500Hz を対数間隔）。
    def nbands(): Int32 = 64

    /// 各音を組み立てる。長さはいちばん長い包絡から導く（フレーム数 × hop サンプル）を
    /// つまみの speed で伸び縮みさせた物。包絡が 1 つも無い記述は無音 0 サンプル（Nil）。
    ///
    /// つまみ（SfxTuneDoc）は「記述に掛ける変換」として効かせる — 記述そのものは
    /// 録音から測った生成物なので触らない。こうしておくと、録音を測り直さずに
    /// 別の床・別の時計を作れる（Studio のスライダーで焼き直すだけ）。
    pub def render(sr: Int32, hop: Int32, tune: SfxTuneDoc.Tune, sound: SfxDoc.Sound): List[Float64] =
        let hopN = Int32.max(1, hop);
        let frames = sound#bands
            |> List.foldLeft((acc, b) -> Int32.max(acc, Vector.length(b#env)), 0);
        // speed は「鳴りの速さ」なので、大きいほど短くなる（時間軸を縮める）。
        let stretch = 1.0 / Float64.max(0.05, tune#speed);
        let n = Float64.round(Int32.toFloat64(frames * hopN) * stretch)
            |> Float64.tryToInt32 |> Option.getWithDefault(0);
        if (n <= 0) Nil
        else region rc {
            let acc = Array.repeat(rc, n, 0.0);
            let table = bandTable();
            sound#bands |> List.forEach(band -> addBand(rc, acc, table, sr, hopN, tune, band));
            shapeAll(rc, acc, sr, tune);
            let loudest = Array.foldLeft((m, v) -> Float64.max(m, Float64.abs(v)), 0.0, acc);
            // 音量（volume）はここで掛けない — 実行中に OpenAL の gain で効かせるので、
            // 焼き込むと二重になる。焼くのは「録音の大きさ」まで。
            let scale = sound#peak / (loudest + 0.000000000001);
            Array.toList(acc) |> List.map(v -> v * scale)
        }

    /// ミリ秒をサンプル数へ。
    def msToSamples(sr: Int32, ms: Float64): Int32 =
        Float64.tryToInt32(ms * Int32.toFloat64(sr) / 1000.0) |> Option.getWithDefault(0)

    /// 音の全体に掛ける整形（アタック・リリース・部屋の響き）。
    /// どれも「時間の関数を掛ける」だけなので、バンドをまたいで最後にまとめて掛けられる。
    def shapeAll(rc: Region[r], acc: Array[Float64, r], sr: Int32,
                 tune: SfxTuneDoc.Tune): Unit \ r =
        let n = Array.length(acc);
        // アタック（ms）= 頭が最大へ届くまでの時間。0 なら録音のまま（いちばん鋭い）。
        //   音を扱う道具の共通語のとおり「立ち上がりにかける時間」そのもの。
        // リリース（ms）= 頭が立ってから消えるまでの時間。0 なら録音のまま（削らない）。
        //   時間の指定なので、値を上げれば必ず長く・下げれば必ず短くなる（向きが直感と一致する）。
        let atkN = Int32.max(0, msToSamples(sr, tune#attack));
        let relN = Int32.max(0, msToSamples(sr, tune#release));
        if (atkN > 0 or relN > 0) {
            def envLoop(i: Int32): Unit \ r =
                if (i >= n) ()
                else {
                    let atk =
                        if (atkN <= 0 or i >= atkN) 1.0
                        else Int32.toFloat64(i) / Int32.toFloat64(atkN);
                    let rel =
                        if (relN <= 0 or i <= atkN) 1.0
                        else {
                            let past = Int32.toFloat64(i - atkN) / Int32.toFloat64(relN);
                            if (past >= 1.0) 0.0 else (1.0 - past) * (1.0 - past)
                        };
                    Array.put(Array.get(i, acc) * atk * rel, i, acc);
                    envLoop(i + 1)
                };
            envLoop(0)
        } else ();
        // room: 部屋の響き。遅れて弱く返る反射を 3 回重ねる（返るたび丸くする）。
        if (tune#room > 0.001) {
            let delay = Int32.max(1, sr * 37 / 1000);
            let src = Array.repeat(rc, n, 0.0);
            def copyLoop(i: Int32): Unit \ r =
                if (i >= n) () else { Array.put(Array.get(i, acc), i, src); copyLoop(i + 1) };
            copyLoop(0);
            def echoLoop(k: Int32): Unit \ r =
                if (k > 3) ()
                else {
                    let gain = Float64.pow(base = tune#room, Int32.toFloat64(k));
                    let shift = delay * k;
                    def addLoop(i: Int32, prev: Float64): Unit \ r =
                        if (i >= n) ()
                        else {
                            // 反射は高い成分から先に失われるので、返るたび一次のローパスで丸める。
                            let x = Array.get(i - shift, src);
                            let y = prev + 0.45 * (x - prev);
                            Array.put(Array.get(i, acc) + y * gain, i, acc);
                            addLoop(i + 1, y)
                        };
                    addLoop(shift, 0.0);
                    echoLoop(k + 1)
                };
            echoLoop(1)
        } else ()

    /// バンド 1 本ぶんを acc へ足し込む。
    def addBand(rc: Region[r], acc: Array[Float64, r], table: Vector[(Float64, Float64)],
                sr: Int32, hop: Int32, tune: SfxTuneDoc.Tune, band: SfxDoc.Band): Unit \ r =
        let envLen = Vector.length(band#env);
        if (envLen <= 0) ()
        else {
            let n = Array.length(acc);
            let k = nearestBand(band#freq, table);
            // JSON の freq / q は丸めた写し（表示・突き合わせ用）なので、フィルタ係数には
            // 使わず、分析器と同じ式で引き直した丸め前の表を使う — 丸めた値で濾すと
            // Python の正解 WAV から数サンプル値ぶんずれる。
            let (f0Base, q) = Vector.get(k, table);
            // pitch: バンドの中心をまとめてずらす = 物の大きさが変わる（小さい物ほど高い）。
            // ナイキストの少し下で頭打ちにする（超えると折り返して別の音が混じる）。
            let f0 = Float64.min(Int32.toFloat64(sr) * 0.45,
                                 f0Base * Float64.max(0.05, tune#pitch));
            let w0 = tau() * f0 / Int32.toFloat64(sr);
            let al = RenderUtil.sinF(w0) / (2.0 * q);
            let a0 = 1.0 + al;
            let b0 = al / a0;
            let b2 = 0.0 - b0;
            let a1 = (0.0 - 2.0 * RenderUtil.cosF(w0)) / a0;
            let a2 = (1.0 - al) / a0;
            // 雑音の種はバンドの通し番号から決まる（7 + k。分析器の resynth と同じ）。
            // 記述から脱落した無音バンドの分も番号は飛ばさない — freq から番号を
            // 引き直すのはそのため。
            // grain を変えると雑音の列が丸ごと入れ替わる = 同じ物の「別のテイク」になる。
            let seed = 7 + k + tune#grain * 131;
            let y = Array.repeat(rc, n, 0.0);
            def filterLoop(i: Int32, x1: Float64, x2: Float64,
                           y1: Float64, y2: Float64, sumsq: Float64): Float64 \ r =
                if (i >= n) sumsq
                else {
                    let x0 = noiseAt(seed, i);
                    let y0 = b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2;
                    Array.put(y0, i, y);
                    filterLoop(i + 1, x0, x1, y0, y1, sumsq + y0 * y0)
                };
            let sumsq = filterLoop(0, 0.0, 0.0, 0.0, 0.0, 0.0);
            let denom = RenderUtil.sqrtF(sumsq / Int32.toFloat64(n)) + 0.000000000001;
            // bright: 高いバンドほど重みを変える（1 なら素通し）。基準は 800Hz。
            // balance: 低い側と高い側の釣り合い。0.5 が素通しで、時計なら
            // 0 = 木のケース寄り / 1 = 金属の刃寄り、足音なら 0 = 踏み込み / 1 = 軋み。
            let ratio = f0Base / 800.0;
            let tilt = Float64.pow(base = ratio, logOf(Float64.max(0.05, tune#bright)));
            let mix = if (f0Base < 800.0) 2.0 * (1.0 - tune#balance) else 2.0 * tune#balance;
            let weight = band#gain * tilt * Float64.max(0.0, mix);
            // 時間軸の伸び縮み（speed）: 出力の位置 i から、記述側のフレームを引き直す。
            let back = Float64.max(0.05, tune#speed);
            def addLoop(i: Int32): Unit \ r =
                if (i >= n) ()
                else {
                    let srcPos = Float64.round(Int32.toFloat64(i) * back)
                        |> Float64.tryToInt32 |> Option.getWithDefault(0);
                    let f = Int32.min(srcPos / hop, envLen - 1);
                    let envv = Vector.get(f, band#env);
                    let v = Array.get(i, acc) + (Array.get(i, y) / denom) * (weight * envv);
                    Array.put(v, i, acc);
                    addLoop(i + 1)
                };
            addLoop(0)
        }

    /// bright を「高い側の傾き」に写すための対数（底 2）。標準の対数関数が無いので、
    /// v = m × 2^e に分けて e + log2(m) をニュートン法 4 回で詰める。
    /// つまみの感触を決める数なので、この精度で足りる。
    def logOf(v: Float64): Float64 =
        if (v <= 0.0) 0.0
        else {
            def norm(x: Float64, e: Float64): (Float64, Float64) =
                if (x >= 2.0) norm(x / 2.0, e + 1.0)
                else if (x < 1.0) norm(x * 2.0, e - 1.0)
                else (x, e);
            let (m, e) = norm(v, 0.0);
            // 1 ≤ m < 2 での log2(m) を、2 分法 20 回で求める（誤差 2^-20 未満）。
            def bisect(lo: Float64, hi: Float64, k: Int32): Float64 =
                if (k <= 0) (lo + hi) / 2.0
                else {
                    let mid = (lo + hi) / 2.0;
                    if (Float64.pow(base = 2.0, mid) < m) bisect(mid, hi, k - 1)
                    else bisect(lo, mid, k - 1)
                };
            e + bisect(0.0, 1.0, 20)
        }

    /// 決定的なハッシュ雑音。tools/sfx-analyze.py の hash_noise と同じ uint32 演算を
    /// Int64 でなぞる（積が 2^63 を超えないので、掛けて 32bit へ畳むだけで一致する）。
    def noiseAt(seed: Int32, i: Int32): Float64 =
        let mask = 4294967295i64;
        let idx = Int32.toInt64(i) + Int32.toInt64(seed) * 1000003i64;
        let h1 = Int64.bitwiseAnd(idx * 374761393i64 + 668265263i64, mask);
        let h2 = Int64.bitwiseAnd(
            Int64.bitwiseXor(h1, Int64.rightShift(h1, 13)) * 1274126177i64, mask);
        Int64.toFloat64(Int64.bitwiseAnd(h2, 65535i64)) / 32768.0 - 1.0

    /// 分析器の band_table と同じ表: 対数間隔の縁 edges から、
    /// 中心 = 隣り合う縁の相乗平均、Q = 中心 / 幅。
    def bandTable(): Vector[(Float64, Float64)] =
        List.range(0, nbands()) |> List.map(k -> {
            let lo = edge(k);
            let hi = edge(k + 1);
            let f0 = RenderUtil.sqrtF(lo * hi);
            (f0, f0 / (hi - lo))
        }) |> List.toVector

    def edge(i: Int32): Float64 =
        70.0 * Float64.pow(base = 9500.0 / 70.0, Int32.toFloat64(i) / Int32.toFloat64(nbands()))

    /// 記述の freq（丸めた写し）に一番近い表の番号。
    def nearestBand(freq: Float64, table: Vector[(Float64, Float64)]): Int32 =
        let (best, _) = List.range(0, Vector.length(table))
            |> List.foldLeft((acc, k) -> {
                let (bestK, bestD) = acc;
                let (f0, _) = Vector.get(k, table);
                let d = Float64.abs(f0 - freq);
                if (d < bestD) (k, d) else (bestK, bestD)
            }, (0, Float64.maxValue()));
        best
}
