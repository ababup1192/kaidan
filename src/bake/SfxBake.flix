// SfxBake — 音の記述（assets/kaidan.sfx.json）と調整つまみ（assets/kaidan.sfxtune.json）から
// 効果音 WAV を assets/sfx/ へ焼く。
// 波形サンプルは持たず、記述（バンドごとの音量曲線）だけから SfxResynth が音を構築する。
// つまみは Studio のフォームで動かせる（保存 → 焼いて → その場で別の床・別の時計になる）。
// 記述が読めない・壊れているときは焼かずにスキップ — 既定値で鳴らすと壊れた記述の音が
// 既存の WAV を上書きしてしまう。残っている WAV がそのまま正になる（fail-open）。
mod SfxBake {

    pub def outDir(): String = "assets/sfx"

    /// 記述を借りて別のつまみで焼く音: (焼く名前, 記述を借りる名前)。
    /// 同じ記述でもつまみが違えば別の物の音になる — 懐中電灯のスイッチは、
    /// 振り子時計の刻みを高く短くして「カチッ」と弾けるようにした物。
    pub def aliases(): List[(String, String)] = ("click", "tick") :: Nil

    pub def all(): Unit \ IO =
        let tunes = (run { SfxTuneDoc.load(SfxTuneDoc.path()) } with Fs.FileRead.runWithIO)#sounds;
        match (run { SfxDoc.load(SfxDoc.path()) } with Fs.FileRead.runWithIO) {
            case None      =>
                println("sfx: ${SfxDoc.path()} が読めないので焼かない（既存の WAV を残す）")
            case Some(doc) => {
                let cfg = { sampleRate = doc#sampleRate };
                let sounds = doc#sounds |> List.map(entry -> {
                    let (name, sound) = entry;
                    (name, SfxResynth.render(doc#sampleRate, doc#hop,
                        SfxTuneDoc.tuneOf(tunes, name), sound))
                });
                let borrowed = aliases() |> List.filterMap(pair -> {
                    let (outName, srcName) = pair;
                    doc#sounds
                        |> List.find(entry -> fst(entry) == srcName)
                        |> Option.map(entry -> (outName, SfxResynth.render(doc#sampleRate,
                            doc#hop, SfxTuneDoc.tuneOf(tunes, outName), snd(entry))))
                });
                let all = List.append(sounds, borrowed);
                SfxSynth.bakeSet(cfg, outDir(), all);
                all |> List.forEach(entry -> {
                    let (name, _) = entry;
                    println("baked: ${outDir()}/${name}.wav")
                })
            }
        }
}
