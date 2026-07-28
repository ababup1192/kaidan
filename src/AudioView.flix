// AudioView — 1 フレームの前後の World から「いま鳴らす音の名前」を導く（純粋）。
// ゲームの規則は音の API を知らないままでいられる（World は音を鳴らさない）。
// 名前は project.json の sounds と同じ。
mod AudioView {

    /// 前後の World から鳴らす音を並べる（App.withAudio に渡す唯一の入口）。
    pub def cues(worlds: { before = World.World, after = World.World }): List[String] =
        List.append(footstep(worlds),
            List.append(torchClick(worlds),
                List.append(clockTick(worlds), piano(worlds))))

    /// 音楽室のピアノ。入口へ近づいた拍に月光が流れ出し（moonlight は繰り返す音）、
    /// 扉をくぐった拍に鍵盤を叩きつける音が鳴る。
    /// **止めるのはここではない** — 鳴らす名前しか返せない口なので、
    /// 流れているかどうかは World が持ち、止めるのは Controls.applyPiano が受け持つ。
    def piano(worlds: { before = World.World, after = World.World }): List[String] =
        let began = World.pianoHeard(worlds#after) and not World.pianoHeard(worlds#before);
        let entered = World.hasPiano(worlds#after#map) and not World.hasPiano(worlds#before#map);
        List.append(if (began) "moonlight" :: Nil else Nil,
                    if (entered) "slam" :: Nil else Nil)

    /// 足音。**stride マスにつき 1 打**だけ鳴らし、打数の偶奇で 2 種を交互に使う。
    /// マスは足の一歩より細かいので、1 マスごとに鳴らすと駆け足の音になる。
    /// **左足と右足**のつもりで 2 種に分けている — 同じ音が続くと足音でなく機械の音に聞こえる。
    /// （参考録音の 9 打も速い型と遅い型に分かれていたが、録音の中で交互だったわけではない。
    ///   交互にするのは「歩き」の作り方の側の決めごと。）
    /// 一打目は歩き出しの拍（1 マス目）に置き、step1（短いほう）から始める
    /// — 歩き出しが無音だったり、いちばん長い音だったりすると重い。
    def footstep(worlds: { before = World.World, after = World.World }): List[String] =
        if (worlds#after#steps > worlds#before#steps and
                Int32.modulo(worlds#after#steps - 1, stride()) == 0)
            (if (Int32.modulo(beatOfStep(worlds#after#steps), 2) == 1) "step1" else "step2") :: Nil
        else
            Nil

    /// 何マス渡るごとに 1 打鳴らすか。
    def stride(): Int32 = 3

    /// 何打目の足音か（1 マス目が 1 打目）。
    def beatOfStep(steps: Int32): Int32 = (steps - 1) / stride() + 1

    /// 懐中電灯のスイッチと、錠を回す音。どちらも「カチッ」の 1 打なので同じ音を使う
    /// （鍵は回した拍に鳴り、開いたことが耳でも分かる）。
    def torchClick(worlds: { before = World.World, after = World.World }): List[String] =
        let switched = worlds#after#torchLit and not worlds#before#torchLit;
        let turned = World.unlockedCount(worlds#after) > World.unlockedCount(worlds#before);
        if (switched or turned) "click" :: Nil else Nil

    /// 振り子時計の刻み。時計がかかっている部屋にいる間だけ鳴る。
    /// **0.5 秒ごとに 1 打** — 実物の振り子時計を測ったらこの間隔だった（振り子は 1 秒で
    /// 往復し、両端で 1 打ずつ鳴る）。絵の振り子も同じ 1 秒で往復させてある。
    /// 鳴らすかどうかは「半秒の目盛りを越えた拍か」で決める — 前後の時刻から導くだけなので、
    /// World に音のための状態を足さずに済む。
    /// **拍の偶奇で 2 種を交互に鳴らす** — 実物は 1 打おきに音が違い、振り子が右に振れた時と
    /// 左に振れた時で頭の金属の高さが入れ替わる（tick が低め・tock が高め）。
    /// 1 種だけで鳴らすと振り子でなく機械の刻みに聞こえる。
    def clockTick(worlds: { before = World.World, after = World.World }): List[String] =
        if (World.hasClock(worlds#after) and crossedBeat(worlds))
            // 何打目かの偶奇で選ぶ。奇数打が tick（参考録音でも奇数打が低いほう）。
            (if (Int32.modulo(beatOf(worlds#after#elapsed), 2) == 1) "tick" else "tock") :: Nil
        else
            Nil

    /// 刻みの間隔（秒）。絵の振り子の往復（1 秒）の半分。
    def beat(): Float64 = 0.5

    /// 何打目か。**振り子が端に来る拍で数える** — `View.clock` の振れは sin(2πt) なので
    /// 端に来るのは t = 0.25・0.75・1.25… であって、0.5 の倍数ではない。
    /// 間隔だけ合わせて位相を合わせないと、絵はまん中を通っているのに音が鳴る。
    /// 半拍ぶん進めてから数えることで、目盛りを越える時刻が振り子の端と一致する。
    def beatOf(elapsed: Float64): Int32 =
        Float64.floor((elapsed + beat() / 2.0) / beat())
            |> Float64.tryToInt32 |> Option.getWithDefault(0)

    def crossedBeat(worlds: { before = World.World, after = World.World }): Bool =
        beatOf(worlds#before#elapsed) != beatOf(worlds#after#elapsed)
}
