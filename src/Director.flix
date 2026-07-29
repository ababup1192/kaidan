// Director — 実機でイベントシーンを演じる係（ゲーム側・すべて純粋）。
// World の合図（cue = 始めたいシーンの id）を拾ってシーンを演じ始め、
// 演じている間はプレイヤーの入力を預かり、終わったら片付けて操作を返す。
// 進行そのものは SceneSeq（骨格）と Cutscene.perform（動詞）の仕事 —
// **bake と同じ道具を実機で回すだけ**なので、GIF で目視した動きがそのままゲームに出る。
mod Director {

    /// 毎フレームのシステム（Controls.step の代わりに Main が呼ぶ）。
    /// シーンの最中・合図あり → シーンを 1 コマ進める（入力は預かる）。
    /// どちらも無ければ、ふつうの歩み（Controls.step）。
    pub def step(frame: App.Frame, w: World.World): World.World =
        if (not Option.isEmpty(w#scene) or w#cue != "")
            tick(frame#dt, w)
        else
            Controls.step(frame, w)

    /// 決定キーの解釈。演じている間は預かる（言葉の送りはシーンが自分で進める）。
    pub def confirm(frame: App.Frame, w: World.World): World.World =
        if (not Option.isEmpty(w#scene) or w#cue != "") w
        else Controls.confirm(frame, w)

    /// シーンを 1 コマ進める（Frame を持たないのはテストから回すため）。
    /// 合図が立っていれば演じ始め、進行中なら 1 コマ演じ、終わったら片付ける。
    pub def tick(dt: Float64, w: World.World): World.World =
        match w#scene {
            case Some(s) => {
                let (s2, w2) = SceneSeq.tick(Cutscene.perform, idle, dt, s, w);
                if (SceneSeq.done(s2)) settle(s2#notes, w2)
                else { scene = Some(s2) | w2 }
            }
            case None => if (w#cue != "") start(w) else w
        }

    /// 合図のシーンを束から探して演じ始める。無ければ合図だけ消して遊びへ戻る
    /// （fail-open — 脚本を消しても遊びは止まらない）。
    def start(w: World.World): World.World =
        match List.find(doc -> doc#id == w#cue, w#scenes) {
            case None      => { cue = "" | w }
            case Some(doc) => begin(doc, w)
        }

    /// 脚本を直に（合図を経由せず）頭から演じ始める。
    /// 進行中のシーンがあれば、その場で捨てて差し替わる。
    pub def begin(doc: CutsceneDoc.Doc, w: World.World): World.World =
        beginAt(doc, 1, w)

    /// 脚本をカット at（1 始まり・脚本の JSON と同じ数え方）から演じ始める。
    /// そこまでの道のりは**同じシーケンサを裏で速回しして**通る — 決定的な進行なので、
    /// 頭から見たときとまったく同じ状態でカット at の実時間に入れる
    /// （歩きや持ち物の結果が置き去りにならない）。速回しの間に飛ばしたカットの報せは
    /// そのまま持ち越し、シーンの終わりに settle が World へ渡す。
    /// 範囲外の番号は端へ寄せ、寄せたことを報せに残す（fail-open だが無音にしない）。
    /// （at という名前なのは from が Flix の予約語だから — 脚本の数え方は SceneSeq#at と同じ。）
    pub def beginAt(doc: CutsceneDoc.Doc, at: Int32, w: World.World): World.World =
        let total = List.length(doc#cuts);
        let wanted = if (at < 1) 1 else if (at > total and total > 0) total else at;
        let (fastForwarded, staged) =
            forward(wanted, Cutscene.maxFrames(),
                    SceneSeq.start(doc#cuts), Cutscene.stage(doc, w));
        let noted =
            if (wanted == at) fastForwarded
            else { notes = "カット${at} から頼まれたが、脚本のカットは ${total} 本"
                           + " — カット${wanted} から始めた" :: fastForwarded#notes
                   | fastForwarded };
        { scene = Some(noted), cue = "" | staged }

    /// 目当てのカットに着くまで、実時間に出さずにシーンを進める（速回し）。
    /// fuel は暴走の安全弁（終われないカットが居ても必ず戻る。Cutscene と同じ上限）。
    def forward(target: Int32, fuel: Int32,
                s: SceneSeq.State[CutsceneDoc.Guarded, Cutscene.Progress],
                w: World.World): (SceneSeq.State[CutsceneDoc.Guarded, Cutscene.Progress],
                                  World.World) =
        if (fuel <= 0 or s#at >= target or SceneSeq.done(s)) (s, w)
        else {
            let (s2, w2) = SceneSeq.tick(Cutscene.perform, idle, Cutscene.dt(), s, w);
            forward(target, fuel - 1, s2, w2)
        }

    /// シーンの合間の 1 コマ（SceneSeq へ渡す時間の流し方）。
    def idle(dt: Float64, w: World.World): World.World =
        World.step(None, dt, w)

    /// 演じ終わりの片付け: シーンの口を仕舞い（幕を上げ、注視と意図を消し）、
    /// 操作をプレイヤーへ返す。演じながら残した報せ（飛ばしたカット）は World に
    /// 格納する — 実機でも脚本の誤りが無音で消えない（SceneNotes.step が debug/ に書く）。
    /// （幕やカメラを残したまま終わる脚本を書いても、遊びが閉じ込められない。）
    def settle(notes: List[String], w: World.World): World.World =
        World.restStage({ scene = None, sceneNotes = List.reverse(notes) | w })
}
