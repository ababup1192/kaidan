// Cutscene — このゲームの動詞（歩く・言う・人魂・カメラ・幕）の演じ方（すべて純粋）。
//
// 骨格は SceneSeq（進行・報せ・安全弁）と Steering（マス目の 1 歩）が持ち、
// このファイルが書くのは **perform = カット 1 つを 1 コマ演じる関数** だけ
// （cutscene-starter と同じ形 — 骨格はエンジン公式の SceneSeq / Steering を使う）。
// 「歩き終わった」「言葉が閉じた」は実際の World から判定する — フレーム数を先に
// 数えないので、壁で立ち止まっても、渡り切りの拍が半端でも、脚本と画がずれない。
// 演じている間、人魂の気まぐれな漂いは凍らせる（脚本で指した位置に必ず居るため）。
// 途中で開いた脚本外の言葉（拾い物・仕掛け）は、出し切った拍に送って歩きを続ける。
mod Cutscene {
    use SceneSeq.Status

    /// 現在のカットの進み具合。歩き・人魂の滑りは World 側の状態（マス・moveT）が
    /// そのまま進捗なので、ここに持つのは時間の払い出しと「仕度が済んだ印」だけ。
    pub enum Progress {
        /// 仕度が済んだ印（Push の押し済み・歩きの途中などの、時計の要らない進行中）。
        case Started
        /// Wait: 残りの秒。
        case Waiting(Float64)
        /// Say / SoulSay: いま出ている行を読ませる残りの秒（行が出切ってから数える）。
        case Reading(Float64)
        /// Look / LookBack: カメラの滑り（中身は Pan）。
        case Panning(Pan)
        /// Fade: 幕の滑り（中身は Curtain）。
        case Fading(Curtain)
    }

    /// カメラの滑り 1 回ぶん。origin から goal へ total 秒かけ、spent まで来た。
    /// back = 滑り終えたら追従（gaze = None）へ戻すか。
    /// （from は Flix の予約語なので origin / goal と呼ぶ。）
    pub type alias Pan = { origin = Vec2.Vec2, goal = Vec2.Vec2,
                           spent = Float64, total = Float64, back = Bool }

    /// 幕の滑り 1 回ぶん。origin の濃さから total 秒かけて目標（黒 or 無し）へ寄せる。
    pub type alias Curtain = { origin = Float64, spent = Float64, total = Float64 }

    /// 演じる 1 コマの秒（30fps。GIF は 1 コマおきに間引いて 15fps になる）。
    pub def dt(): Float64 = 1.0 / 30.0

    /// 出切った行を読ませる間（秒）。演出の間なので Doc へは出さない。
    def readPause(): Float64 = 0.9

    /// 暴走の安全弁: 1 シーンに許す最大のコマ数（30fps で 2 分）。
    /// pub なのは常駐の焼き係（CutscenePreview の 1 枚焼き）が同じ上限で回すため。
    pub def maxFrames(): Int32 = 3600

    /// 脚本の始まりの状態に置く。部屋・立ちマス・向き・持ち物の宣言を World に渡し、
    /// **歩ける状態に整えるのは World 自身**（World.stagedAt — 目覚めの旗は World の
    /// 内臓なので、ここからは触らない）。
    pub def stage(doc: CutsceneDoc.Doc, w0: World.World): World.World =
        World.stagedAt({ room = doc#room, cell = doc#start, facing = doc#facing },
                       doc#held, w0)

    /// シーンを最初から最後まで演じ、コマの列と報せを返す（bake の入口）。
    /// 終わりのコマでカメラは必ず追従へ戻る — 脚本が LookBack を書き忘れても、
    /// シーンの外へ注視を持ち出さない。
    pub def framesOf(doc: CutsceneDoc.Doc, w0: World.World): SceneSeq.Played[World.World] =
        let played = SceneSeq.play(perform, idle, maxFrames(), dt(), doc#cuts, stage(doc, w0));
        let closed = match List.last(played#frames) {
            case Some(last) =>
                if (Option.isEmpty(last#gaze)) played#frames
                else List.append(played#frames, ({ gaze = None | last }) :: Nil)
            case None => played#frames
        };
        { frames = closed | played }

    /// 演じ切った終わりの姿だけ（テストの検査用）。
    pub def finalWorld(doc: CutsceneDoc.Doc, w0: World.World): World.World =
        { gaze = None
          | SceneSeq.finalWorld(perform, idle, maxFrames(), dt(), doc#cuts, stage(doc, w0)) }

    /// カットが尽きたあとの 1 コマ（時間だけを流す。人魂は凍らせたまま）。
    /// pub なのは常駐の焼き係（CutscenePreview）が SceneSeq.tick を自前で回すため。
    pub def idle(dtv: Float64, w: World.World): World.World =
        World.step(None, dtv, freezeSoul(w))

    // ── perform: カット 1 つを 1 コマ演じる（SceneSeq へ注入する唯一の関数） ──

    /// 人魂の漂いを凍らせてから、カットに応じて World へ手を入れ、World.step を
    /// **ちょうど 1 回**通す（炎の揺らぎ・文字送り・渡りの進みは全部この 1 回が担う）。
    /// カットの終わりは実際の World から判定する。
    /// 守衛（only / unless）に合わない行は**ただ黙って済む** — 分岐ではなく条件行なので、
    /// 飛ばした報せも出さない（持ち物ちがいの台本が毎回報されるとログが死ぬ）。
    pub def perform(row: CutsceneDoc.Guarded, progress: Option[Progress], dtv: Float64,
                    w0: World.World): (Status[Progress], World.World) =
        let w = freezeSoul(w0);
        if ((row#only != "" and not World.holds(row#only, w))
                or (row#unless != "" and World.holds(row#unless, w)))
            (Status.Done, World.step(None, dtv, w))
        else match row#cut {
            case CutsceneDoc.Cut.Wait(sec)        => tickWait(dtv, sec, progress, w)
            case CutsceneDoc.Cut.WalkTo(walk)     => tickWalk(dtv, walk, w)
            case CutsceneDoc.Cut.Face(d)          =>
                (Status.Done, World.step(None, dtv, { facing = d | w }))
            case CutsceneDoc.Cut.Push(d)          => tickPush(dtv, d, progress, w)
            case CutsceneDoc.Cut.Say(lines)       =>
                tickSay(dtv, World.girlVoice(), lines, progress, w)
            case CutsceneDoc.Cut.SoulSay(lines)   =>
                tickSay(dtv, World.soulVoice(), lines, progress, w)
            case CutsceneDoc.Cut.SoulTo(spec)     => tickSoul(dtv, spec, w)
            case CutsceneDoc.Cut.SoulAppear(cell) =>
                if (World.soulCanDrift(cell, w))
                    (Status.Done, World.step(None, dtv,
                        { soul = Some({ cell = cell, prev = cell, moveT = 1.0,
                                        restGauge = w#kind#soulRest, hops = 0,
                                        heading = None }) | w }))
                else
                    (Status.Skip("(${cell#x},${cell#y}) には人魂を出せない(板壁か、女の子が居る)"),
                     World.step(None, dtv, w))
            case CutsceneDoc.Cut.SoulVanish       =>
                (Status.Done, World.step(None, dtv, { soul = None | w }))
            case CutsceneDoc.Cut.Flash(secs)      =>
                (Status.Done, World.step(None, dtv, { flash = secs | w }))
            case CutsceneDoc.Cut.Shake(secs)      =>
                (Status.Done, World.step(None, dtv, { quake = secs | w }))
            case CutsceneDoc.Cut.Look(cell, pan)  => tickLook(dtv, cell, pan, progress, w)
            case CutsceneDoc.Cut.LookBack(pan)    => tickLookBack(dtv, pan, progress, w)
            case CutsceneDoc.Cut.Fade(shade)      => tickFade(dtv, shade, progress, w)
            case CutsceneDoc.Cut.Jump(to)         => tickJump(dtv, to, w)
            case CutsceneDoc.Cut.Broken           =>
                (Status.Skip("読めないカット(知らない鍵か、形が違う)"),
                 World.step(None, dtv, w))
        }

    /// 演じている間、人魂の気まぐれな漂いを凍らせる（留まりの残り秒を毎コマ積み直す —
    /// 尽きないので linger が一歩を踏み出さない）。脚本で指した位置に必ず居るための規則。
    def freezeSoul(w: World.World): World.World =
        { soul = w#soul |> Option.map(s -> { restGauge = w#kind#soulRest | s }) | w }

    // ── 待つ ──

    /// その場で待つ。時間だけが流れる（炎も人魂の光も生きたまま）。
    /// 脚本外の言葉が開いたままでも待ちは進む — 待ちの絵に言葉が写るのも演出のうち。
    def tickWait(dtv: Float64, sec: Float64, progress: Option[Progress],
                 w: World.World): (Status[Progress], World.World) =
        let remaining = match progress {
            case Some(Progress.Waiting(r)) => r
            case _                         => sec
        };
        let stepped = World.step(None, dtv, w);
        if (remaining - dtv <= 0.0) (Status.Done, stepped)
        else (Status.Running(Progress.Waiting(remaining - dtv)), stepped)

    // ── 歩く（走る・後ずさり） ──

    /// 目的のマスへ移る。毎コマ、目的地への最短の 1 歩（Steering.chase）を引き直して
    /// 踏み出す — 途中で盤面が変わっても、その時の間取りから選び直す。
    /// 途中で言葉が開いたら（拾い物・仕掛け）、出し切った拍に送って歩きを続ける。
    /// 目的地に着けない（壁の中・道が無い）ならこのカットは飛ぶ（fail-open）。
    def tickWalk(dtv: Float64, walk: CutsceneDoc.Stride,
                 w0: World.World): (Status[Progress], World.World) =
        // 意図（向かい先）を World に書き、歩きの規則は World.step に任せる。
        // 待たない歩き（noWait）は意図を書いた拍で済み — 以後のカットと同時に歩く。
        let w = { heading = Some(walk#cell) | w0 };
        if (not walk#waits)
            (Status.Done, World.step(None, dtv, w))
        else if (World.talking(w)) {
            // 脚本外の言葉。文字送りは World.step の talking の枝が進めるので、
            // 出し切った拍に送る（読ませる間は文字送りの速さそのものが担っている）。
            let stepped = strideStep(walk, dtv, w);
            if (UiDialog.lineDone(stepped#dialog))
                (Status.Running(Progress.Started), World.confirm(stepped))
            else (Status.Running(Progress.Started), stepped)
        }
        else if (MapDoc.sameCell(w#girl, walk#cell) and not World.moving(w))
            (Status.Done, World.step(None, dtv, { heading = None | w }))
        else if (not World.moving(w)
                and Option.isEmpty(Steering.chase(
                        c -> { let (cx, cy) = c; World.walkable({ x = cx, y = cy }, w) },
                        (w#girl#x, w#girl#y), (walk#cell#x, walk#cell#y),
                        MapDoc.cols(w#map) * MapDoc.rowCount(w#map))))
            (Status.Skip("(${walk#cell#x},${walk#cell#y}) へ歩いて着けない(壁の中か、道が無い)"),
             World.step(None, dtv, { heading = None | w }))
        else
            (Status.Running(Progress.Started), strideStep(walk, dtv, w))

    /// 歩幅と向きを整えた 1 拍。走り（dash）は移動速度を 1 段上げて通し、済んだら元の
    /// 速さへ戻す（ツクールの段なので 1 段 = 倍速。速さの絶対値は Doc に書かせない）。
    /// 後ずさり（back）は踏み出しで変わった向きを元へ戻す — 恐怖の対象から目を離さない。
    def strideStep(walk: CutsceneDoc.Stride, dtv: Float64,
                   w: World.World): World.World =
        let paced = if (walk#dash)
                        { kind = { moveSpeed = w#kind#moveSpeed + 1 | w#kind } | w }
                    else w;
        let stepped = { kind = w#kind | World.step(None, dtv, paced) };
        if (walk#back) { facing = w#facing | stepped } else stepped

    /// その向きの閉まった扉を押す。鍵があれば回り、無ければ「あかない」— どちらの言葉も
    /// World の既存の規則（pushDoor）がそのまま出す。言葉が閉じたら次のカットへ。
    /// 押した先が開いた床なら一歩歩いてしまう — それは脚本の誤りとして画に見える（fail-open）。
    def tickPush(dtv: Float64, direction: Dir4.Dir4, progress: Option[Progress],
                 w: World.World): (Status[Progress], World.World) =
        match progress {
            case None =>
                (Status.Running(Progress.Started), World.step(Some(direction), dtv, w))
            case Some(_) =>
                if (World.talking(w)) {
                    let stepped = World.step(None, dtv, w);
                    if (UiDialog.lineDone(stepped#dialog))
                        (Status.Running(Progress.Started), World.confirm(stepped))
                    else (Status.Running(Progress.Started), stepped)
                }
                else if (World.moving(w))
                    (Status.Running(Progress.Started), World.step(None, dtv, w))
                else
                    (Status.Done, World.step(None, dtv, w))
        }

    // ── 言葉（女の子・人魂） ──

    /// 言葉を出す。開く → 文字が出切るのを待つ → 読ませる間を置く → 送る、を
    /// 行の数だけ繰り返し、閉じた拍に次のカットへ。行ごとの拍の数は数えない —
    /// 「閉じたかどうか」を World から見るだけなので、行が何行でもずれない。
    def tickSay(dtv: Float64, speaker: String, lines: List[String],
                progress: Option[Progress], w: World.World): (Status[Progress], World.World) =
        match progress {
            case None =>
                if (List.isEmpty(lines)) (Status.Done, World.step(None, dtv, w))
                else {
                    let opened = { dialog = UiDialog.openWith(lines |> List.map(line ->
                        { speaker = speaker, body = RichText.plain(line) :: Nil })) | w };
                    (Status.Running(Progress.Reading(readPause())),
                     World.step(None, dtv, opened))
                }
            case Some(p) =>
                if (not World.talking(w)) (Status.Done, World.step(None, dtv, w))
                else {
                    let stepped = World.step(None, dtv, w);
                    if (not UiDialog.lineDone(stepped#dialog))
                        // まだ文字が出ている途中。読ませる間は出切ってから数え直す。
                        (Status.Running(Progress.Reading(readPause())), stepped)
                    else {
                        let remaining = match p {
                            case Progress.Reading(r) => r
                            case _                   => readPause()
                        };
                        if (remaining - dtv <= 0.0)
                            (Status.Running(Progress.Reading(readPause())),
                             World.confirm(stepped))
                        else
                            (Status.Running(Progress.Reading(remaining - dtv)), stepped)
                    }
                }
        }

    // ── 人魂 ──

    /// 人魂を目的のマスへ滑らせる。意図（heading）を World に書き、滑りの規則は
    /// World.step（driftSoul の pursue）に任せる — 動きの主は常に World。
    /// 待たない滑り（noWait）は意図を書いた拍で済み、以後のカットと同時に滑る。
    /// 居ない・着けないなら飛ぶ（fail-open）。
    def tickSoul(dtv: Float64, spec: { cell = Grid.Cell, waits = Bool },
                 w0: World.World): (Status[Progress], World.World) =
        match w0#soul {
            case None =>
                (Status.Skip("この部屋に人魂が居ない"), World.step(None, dtv, w0))
            case Some(soul) =>
                let w = { soul = Some({ heading = Some(spec#cell) | soul }) | w0 };
                if (not spec#waits)
                    (Status.Done, World.step(None, dtv, w))
                else if (MapDoc.sameCell(soul#cell, spec#cell) and soul#moveT >= 1.0)
                    (Status.Done, World.step(None, dtv, w0))
                else if (soul#moveT >= 1.0
                        and Option.isEmpty(Steering.chase(
                                c -> { let (cx, cy) = c;
                                       World.soulCanDrift({ x = cx, y = cy }, w) },
                                (soul#cell#x, soul#cell#y), (spec#cell#x, spec#cell#y),
                                MapDoc.cols(w#map) * MapDoc.rowCount(w#map))))
                    (Status.Skip("人魂が (${spec#cell#x},${spec#cell#y}) へ滑って行けない"),
                     World.step(None, dtv, w0))
                else
                    (Status.Running(Progress.Started), World.step(None, dtv, w))
        }

    // ── カメラ ──

    /// マスへ注視を滑らせる。滑りの起点はいまの実際の注視点（gaze があればそれ、
    /// なければ主人公の中心）— カットの継ぎ目でカメラが跳ばない。
    def tickLook(dtv: Float64, cell: Grid.Cell, pan: Float64, progress: Option[Progress],
                 w: World.World): (Status[Progress], World.World) =
        match progress {
            case Some(Progress.Panning(p)) => tickPan(dtv, p, w)
            case _ =>
                let goal = Grid.cellCenterOf(World.tileSize(), cell);
                if (pan <= 0.0)
                    (Status.Done, World.step(None, dtv, { gaze = Some(goal) | w }))
                else
                    tickPan(dtv, { origin = focusOf(w), goal = goal,
                                   spent = 0.0, total = pan, back = false }, w)
        }

    /// 注視を主人公追従へ戻す。滑り終えた拍に gaze を外す（以後はカメラが主人公を追う）。
    def tickLookBack(dtv: Float64, pan: Float64, progress: Option[Progress],
                     w: World.World): (Status[Progress], World.World) =
        match progress {
            case Some(Progress.Panning(p)) => tickPan(dtv, p, w)
            case _ =>
                match w#gaze {
                    case None => (Status.Done, World.step(None, dtv, w))
                    case Some(looking) =>
                        if (pan <= 0.0)
                            (Status.Done, World.step(None, dtv, { gaze = None | w }))
                        else
                            tickPan(dtv, { origin = looking, goal = World.girlBoardCenter(w),
                                           spent = 0.0, total = pan, back = true }, w)
                }
        }

    /// 滑りを dt ぶん進める。位置はなめらかな出入り（smoothstep）で刻む。
    /// 滑り切った拍に、戻り（back）なら gaze を外し、行き（look）なら注視を留める。
    def tickPan(dtv: Float64, p: Pan, w: World.World): (Status[Progress], World.World) =
        let spent = p#spent + dtv;
        let u = Float64.min(1.0, spent / Float64.max(0.001, p#total));
        let eased = u * u * (3.0 - 2.0 * u);
        let at = { x = p#origin#x + (p#goal#x - p#origin#x) * eased,
                   y = p#origin#y + (p#goal#y - p#origin#y) * eased };
        if (u >= 1.0) {
            let landed = if (p#back) None else Some(p#goal);
            (Status.Done, World.step(None, dtv, { gaze = landed | w }))
        }
        else
            (Status.Running(Progress.Panning({ spent = spent | p })),
             World.step(None, dtv, { gaze = Some(at) | w }))

    /// いまカメラが見つめている点（盤の中の px。View.focusCenter と同じ答え）。
    def focusOf(w: World.World): Vec2.Vec2 =
        match w#gaze {
            case Some(p) => p
            case None    => World.girlBoardCenter(w)
        }

    // ── 幕 ──

    /// 幕を掛ける・明ける。いまの濃さから目標（黒 or 無し）へ secs 秒かけて滑らかに寄せる。
    /// 起点を「いまの濃さ」から取るので、掛けている途中で明けに切り替えても跳ばない。
    def tickFade(dtv: Float64, shade: { dark = Bool, secs = Float64 },
                 progress: Option[Progress], w: World.World): (Status[Progress], World.World) =
        let target = if (shade#dark) 1.0 else 0.0;
        match progress {
            case Some(Progress.Fading(f)) => fadeOn(dtv, f, target, w)
            case _ =>
                if (shade#secs <= 0.0)
                    (Status.Done, World.step(None, dtv, { curtain = target | w }))
                else
                    fadeOn(dtv, { origin = w#curtain, spent = 0.0, total = shade#secs },
                           target, w)
        }

    /// 幕の滑りを dt ぶん進める（なめらかな出入り。パンと同じ smoothstep）。
    def fadeOn(dtv: Float64, f: Curtain, target: Float64,
               w: World.World): (Status[Progress], World.World) =
        let spent = f#spent + dtv;
        let u = Float64.min(1.0, spent / Float64.max(0.001, f#total));
        let eased = u * u * (3.0 - 2.0 * u);
        let level = f#origin + (target - f#origin) * eased;
        if (u >= 1.0)
            (Status.Done, World.step(None, dtv, { curtain = target | w }))
        else
            (Status.Running(Progress.Fading({ spent = spent | f })),
             World.step(None, dtv, { curtain = level | w }))

    // ── 場面ごと移す ──

    /// 別の部屋のマスへ移す。部屋が無い・立てないマスならこのカットは飛ぶ（fail-open —
    /// 半端に移して見当違いの場所に立たせない）。言葉は閉じ、人魂は新しい部屋の宣言から起こす。
    def tickJump(dtv: Float64, to: { room = String, cell = Grid.Cell, facing = Dir4.Dir4 },
                 w: World.World): (Status[Progress], World.World) =
        match Rooms.byId(w#rooms, to#room) {
            case None =>
                (Status.Skip("部屋 \"${to#room}\" が無い"), World.step(None, dtv, w))
            case Some(room) =>
                let entered = { map = room, girl = to#cell, prev = to#cell,
                                moveT = 1.0, walking = false, facing = to#facing,
                                soul = World.soulOf(room, w#kind, w#held),
                                dialog = UiDialog.closed(), spoken = 0 | w };
                if (World.walkable(to#cell, entered))
                    (Status.Done, World.step(None, dtv, entered))
                else
                    (Status.Skip("\"${to#room}\" の (${to#cell#x},${to#cell#y}) には立てない"),
                     World.step(None, dtv, w))
        }
}
