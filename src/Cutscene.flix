// Cutscene — イベントシーンを演じる逐次シーケンサ（すべて純粋）。
// 「現在のカット + 進み具合」を持ち、**実際の World の状態**（目的のマスに着いた・
// 言葉が閉じた・秒が経った）を見て次のカットへ進む — フレーム数を先に数えない。
// だから壁で立ち止まっても、渡り切りの拍が半端でも、脚本と画がずれない。
// 歩きの経路は間取りから導き（GridSearch の距離場を下る）、着けない目的地の
// カットは飛ばして続ける（fail-open）— ただし黙らず、番号と理由を報せに残す
//（perform が返し、CutsceneBake が焼いたあとにまとめて出す）。
// 演じている間、人魂の気まぐれな漂いは凍らせる（脚本で指した位置に必ず居るため）。
// 途中で開いた脚本外の言葉（拾い物・仕掛け）は、出し切った拍に送って歩きを続ける。
mod Cutscene {

    /// 現在のカットの進み具合。歩き・人魂の滑りは World 側の状態（マス・moveT）が
    /// そのまま進捗なので、ここに持つのは時間の払い出しだけ。
    pub enum Progress {
        /// カットにまだ手を付けていない（最初の拍で仕度をする）。
        case Fresh
        /// Push: 最初の拍で押し済み（あとは言葉と踏み出しの収まりを待つだけ）。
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

    /// シーンの進行状態。cuts = 残りのカット（先頭が演じている最中の 1 つ）、
    /// at = いま何番目のカットか（1 始まり。脚本の JSON と同じ数え方）、
    /// notes = 演じながら残した報せ（飛ばしたカットとその理由。焼き係が最後にまとめて出す）。
    pub type alias State = { cuts = List[CutsceneDoc.Cut], progress = Progress,
                             at = Int32, notes = List[String] }

    /// 演じる 1 コマの秒（30fps。GIF は 1 コマおきに間引いて 15fps になる）。
    pub def dt(): Float64 = 1.0 / 30.0

    /// 出切った行を読ませる間（秒）。演出の間なので Doc へは出さない。
    def readPause(): Float64 = 0.9

    /// 暴走の安全弁: 1 シーンに許す最大のコマ数（30fps で 2 分）。
    /// 進めないカットは飛ぶ設計なので普通は届かない — 届いたら脚本の誤り。
    def maxFrames(): Int32 = 3600

    /// シーンがもう終わっているか。
    pub def done(s: State): Bool =
        List.isEmpty(s#cuts)

    // ── 開始 ──

    /// 脚本の始まりの状態に置く。部屋・立ちマス・向き・持ち物の宣言を World に渡し、
    /// **歩ける状態に整えるのは World 自身**（World.stagedAt — 目覚めの旗は World の内臓
    /// なので、ここからは触らない）。
    pub def stage(doc: CutsceneDoc.Doc, w0: World.World): (State, World.World) =
        let stood = World.stagedAt(
            { room = doc#room, cell = doc#start, facing = doc#facing }, doc#held, w0);
        ({ cuts = doc#cuts, progress = Progress.Fresh, at = 1, notes = Nil }, stood)

    // ── 1 コマ進める ──

    /// シーンを 1 コマ演じる。人魂の漂いを凍らせてから、現在のカットに応じて World へ
    /// 手を入れ、World.step を**ちょうど 1 回**通す（炎の揺らぎ・文字送り・渡りの進みは
    /// 全部この 1 回が担う）。カットの終わりは実際の World から判定する。
    pub def tick(dtv: Float64, s: State, w0: World.World): (State, World.World) =
        let w = freezeSoul(w0);
        match s#cuts {
            case Nil => (s, { gaze = None | World.step(None, dtv, w) })
            case cut :: rest => match cut {
                case CutsceneDoc.Cut.Wait(sec)        => tickWait(dtv, sec, rest, s, w)
                case CutsceneDoc.Cut.WalkTo(walk)     => tickWalk(dtv, walk, rest, s, w)
                case CutsceneDoc.Cut.Face(d)          =>
                    (next(rest, s), World.step(None, dtv, { facing = d | w }))
                case CutsceneDoc.Cut.Push(d)          => tickPush(dtv, d, rest, s, w)
                case CutsceneDoc.Cut.Say(lines)       =>
                    tickSay(dtv, World.girlVoice(), lines, rest, s, w)
                case CutsceneDoc.Cut.SoulSay(lines)   =>
                    tickSay(dtv, World.soulVoice(), lines, rest, s, w)
                case CutsceneDoc.Cut.SoulTo(target)   => tickSoul(dtv, target, rest, s, w)
                case CutsceneDoc.Cut.SoulAppear(cell) => tickSoulAppear(dtv, cell, rest, s, w)
                case CutsceneDoc.Cut.SoulVanish       =>
                    (next(rest, s), World.step(None, dtv, { soul = None | w }))
                case CutsceneDoc.Cut.Look(cell, pan)  => tickLook(dtv, cell, pan, rest, s, w)
                case CutsceneDoc.Cut.LookBack(pan)    => tickLookBack(dtv, pan, rest, s, w)
                case CutsceneDoc.Cut.Fade(shade)      => tickFade(dtv, shade, rest, s, w)
                case CutsceneDoc.Cut.Jump(to)         => tickJump(dtv, to, rest, s, w)
                case CutsceneDoc.Cut.Broken           =>
                    (skip("読めないカット(知らない鍵か、形が違う)", rest, s),
                     World.step(None, dtv, w))
            }
        }

    /// 次のカットへ（仕度からやり直し、通し番号を進める）。
    def next(rest: List[CutsceneDoc.Cut], s: State): State =
        { cuts = rest, progress = Progress.Fresh, at = s#at + 1 | s }

    /// このカットを飛ばして次へ。理由を報せに残す — fail-open（止まらない）は守ったまま、
    /// どのカットが・なぜ飛んだかを焼き係が最後に言えるようにする。
    def skip(reason: String, rest: List[CutsceneDoc.Cut], s: State): State =
        let told = "カット${s#at} を飛ばした: ${reason}";
        { notes = told :: s#notes | next(rest, s) }

    /// このカットを続ける。
    def stay(p: Progress, s: State): State =
        { progress = p | s }

    // ── 待つ ──

    /// その場で待つ。時間だけが流れる（炎も人魂の光も生きたまま）。
    /// 脚本外の言葉が開いたままでも待ちは進む — 待ちの絵に言葉が写るのも演出のうち。
    def tickWait(dtv: Float64, sec: Float64, rest: List[CutsceneDoc.Cut],
                 s: State, w: World.World): (State, World.World) =
        let remaining = match s#progress {
            case Progress.Waiting(r) => r
            case _                   => sec
        };
        let stepped = World.step(None, dtv, w);
        if (remaining - dtv <= 0.0) (next(rest, s), stepped)
        else (stay(Progress.Waiting(remaining - dtv), s), stepped)

    // ── 歩く ──

    /// 目的のマスへ移る。毎コマ、目的地からの距離場を間取りから引き直し、
    /// 距離の減る隣へ一歩ずつ踏み出す（フレーム数もマス数も先に数えない）。
    /// 走り（run）と後ずさり（back）は strideStep が歩幅と向きを整える。
    /// 途中で言葉が開いたら（拾い物・仕掛け）、出し切った拍に送って歩きを続ける。
    /// 目的地に着けない（壁の中・道が無い）ならこのカットは飛ぶ（fail-open）。
    def tickWalk(dtv: Float64, walk: CutsceneDoc.Stride,
                 rest: List[CutsceneDoc.Cut],
                 s: State, w: World.World): (State, World.World) =
        if (World.talking(w)) {
            // 脚本外の言葉。文字送りは World.step の talking の枝が進めるので、
            // 出し切った拍に送る（読ませる間は文字送りの速さそのものが担っている）。
            let stepped = World.step(None, dtv, w);
            if (UiDialog.lineDone(stepped#dialog)) (stay(s#progress, s), World.confirm(stepped))
            else (stay(s#progress, s), stepped)
        }
        else if (World.moving(w))
            (stay(s#progress, s), strideStep(walk, None, dtv, w))
        else if (MapDoc.sameCell(w#girl, walk#cell))
            (next(rest, s), World.step(None, dtv, w))
        else
            match walkDir(walk#cell, w) {
                case Some(d) => (stay(s#progress, s), strideStep(walk, Some(d), dtv, w))
                case None    =>
                    (skip("(${walk#cell#x},${walk#cell#y}) へ歩いて着けない(壁の中か、道が無い)",
                          rest, s),
                     World.step(None, dtv, w))
            }

    /// 歩幅と向きを整えた 1 拍。走り（run）は移動速度を 1 段上げて通し、済んだら元の速さへ
    /// 戻す（ツクールの段なので 1 段 = 倍速。速さの絶対値は Doc に書かせない）。
    /// 後ずさり（back）は踏み出しで変わった向きを元へ戻す — 恐怖の対象から目を離さずに下がる。
    def strideStep(walk: CutsceneDoc.Stride,
                   direction: Option[Dir4.Dir4], dtv: Float64, w: World.World): World.World =
        let paced = if (walk#dash)
                        { kind = { moveSpeed = w#kind#moveSpeed + 1 | w#kind } | w }
                    else w;
        let stepped = { kind = w#kind | World.step(direction, dtv, paced) };
        if (walk#back) { facing = w#facing | stepped } else stepped

    /// その向きの閉まった扉を押す。鍵があれば回り、無ければ「あかない」— どちらの言葉も
    /// World の既存の規則（pushDoor）がそのまま出す。言葉が閉じたら次のカットへ。
    /// 押した先が開いた床なら一歩歩いてしまう — それは脚本の誤りとして画に見える（fail-open）。
    def tickPush(dtv: Float64, direction: Dir4.Dir4, rest: List[CutsceneDoc.Cut],
                 s: State, w: World.World): (State, World.World) =
        match s#progress {
            case Progress.Fresh => (stay(Progress.Started, s), World.step(Some(direction), dtv, w))
            case _ =>
                if (World.talking(w)) {
                    let stepped = World.step(None, dtv, w);
                    if (UiDialog.lineDone(stepped#dialog))
                        (stay(s#progress, s), World.confirm(stepped))
                    else (stay(s#progress, s), stepped)
                }
                else if (World.moving(w))
                    (stay(s#progress, s), World.step(None, dtv, w))
                else
                    (next(rest, s), World.step(None, dtv, w))
        }

    /// いま踏み出すべき向き。目的地から歩けるマスだけを流した距離場で、
    /// 距離が減る隣のうち一番近いものを選ぶ（同着は 上→下→左→右 の固定順 — 決定的）。
    /// 立っているマスが場に載っていなければ None = そこへは行けない。
    def walkDir(target: Grid.Cell, w: World.World): Option[Dir4.Dir4] =
        let field = GridSearch.distances(
            c -> { let (cx, cy) = c; World.walkable({ x = cx, y = cy }, w) },
            (target#x, target#y) :: Nil,
            MapDoc.cols(w#map) * MapDoc.rowCount(w#map));
        Map.get((w#girl#x, w#girl#y), field) |> Option.flatMap(here ->
            (Dir4.Up :: Dir4.Down :: Dir4.Left :: Dir4.Right :: Nil)
                |> List.filterMap(d -> {
                    let n = Grid.neighborOf(w#girl, d);
                    Map.get((n#x, n#y), field) |> Option.map(dist -> (dist, d))
                })
                |> List.filter(entry -> fst(entry) < here)
                |> List.sortBy(fst)
                |> List.head
                |> Option.map(snd))

    // ── 言葉（女の子・人魂） ──

    /// 言葉を出す。開く → 文字が出切るのを待つ → 読ませる間を置く → 送る、を
    /// 行の数だけ繰り返し、閉じた拍に次のカットへ。行ごとの拍の数は数えない —
    /// 「閉じたかどうか」を World から見るだけなので、行が何行でもずれない。
    def tickSay(dtv: Float64, speaker: String, lines: List[String],
                rest: List[CutsceneDoc.Cut], s: State, w: World.World): (State, World.World) =
        match s#progress {
            case Progress.Fresh =>
                if (List.isEmpty(lines))
                    (next(rest, s), World.step(None, dtv, w))
                else {
                    let opened = { dialog = UiDialog.openWith(lines |> List.map(line ->
                        { speaker = speaker, body = RichText.plain(line) :: Nil })) | w };
                    (stay(Progress.Reading(readPause()), s), World.step(None, dtv, opened))
                }
            case _ =>
                if (not World.talking(w))
                    (next(rest, s), World.step(None, dtv, w))
                else {
                    let stepped = World.step(None, dtv, w);
                    if (not UiDialog.lineDone(stepped#dialog))
                        // まだ文字が出ている途中。読ませる間は出切ってから数え直す。
                        (stay(Progress.Reading(readPause()), s), stepped)
                    else {
                        let remaining = match s#progress {
                            case Progress.Reading(r) => r
                            case _                   => readPause()
                        };
                        if (remaining - dtv <= 0.0)
                            (stay(Progress.Reading(readPause()), s), World.confirm(stepped))
                        else
                            (stay(Progress.Reading(remaining - dtv), s), stepped)
                    }
                }
        }

    // ── 人魂 ──

    /// 演じている間、人魂の気まぐれな漂いを凍らせる（留まりの残り秒を毎コマ積み直す —
    /// 尽きないので linger が一歩を踏み出さない）。脚本で指した位置に必ず居るための規則。
    def freezeSoul(w: World.World): World.World =
        { soul = w#soul |> Option.map(s -> { restGauge = w#kind#soulRest | s }) | w }

    /// 人魂を目的のマスへ滑らせる。滑りはこちらの手で進め、World.step には
    /// 「止まっている人魂」を見せる（driftSoul と二重に進めない）。
    /// 経路は人魂の規則（板壁だけが行き止まり）の距離場から。居ない・着けないなら飛ぶ。
    def tickSoul(dtv: Float64, target: Grid.Cell, rest: List[CutsceneDoc.Cut],
                 s: State, w: World.World): (State, World.World) =
        match w#soul {
            case None =>
                (skip("この部屋に人魂が居ない", rest, s), World.step(None, dtv, w))
            case Some(soul) =>
                if (soul#moveT < 1.0)
                    (stay(s#progress, s), slideSoul(dtv, soul, w))
                else if (MapDoc.sameCell(soul#cell, target))
                    (next(rest, s), World.step(None, dtv, w))
                else
                    match soulDir(soul#cell, target, w) {
                        case Some(cell) =>
                            let sliding = { cell = cell, prev = soul#cell, moveT = 0.0 | soul };
                            (stay(s#progress, s), slideSoul(dtv, sliding, w))
                        case None =>
                            (skip("人魂が (${target#x},${target#y}) へ滑って行けない",
                                  rest, s),
                             World.step(None, dtv, w))
                    }
        }

    /// そのマスに人魂をふっと現す。板壁の中・女の子の立つマスには出せない（飛ぶ）。
    /// 部屋の宣言に無い人魂なので、needs の通せんぼ規則は持たないただの人魂として現れる。
    def tickSoulAppear(dtv: Float64, cell: Grid.Cell, rest: List[CutsceneDoc.Cut],
                       s: State, w: World.World): (State, World.World) =
        if (World.soulCanDrift(cell, w))
            (next(rest, s), World.step(None, dtv,
                { soul = Some({ cell = cell, prev = cell, moveT = 1.0,
                                restGauge = w#kind#soulRest, hops = 0 }) | w }))
        else
            (skip("(${cell#x},${cell#y}) には人魂を出せない(板壁か、女の子が居る)", rest, s),
             World.step(None, dtv, w))

    /// 滑っている人魂を dt ぶん進める。World.step には止まった姿（moveT = 1）を見せて
    /// 通し、返ってきた World に進めた姿を書き戻す。
    def slideSoul(dtv: Float64, soul: World.Soul, w: World.World): World.World =
        let t = soul#moveT + dtv / Float64.max(0.001, KindDoc.soulSecondsPerTile(w#kind));
        let advanced = if (t >= 1.0) { moveT = 1.0, prev = soul#cell | soul }
                       else { moveT = t | soul };
        let parked = { soul = Some({ moveT = 1.0 | soul }) | w };
        { soul = Some(advanced) | World.step(None, dtv, parked) }

    /// 人魂がいま滑り出すべき隣のマス。目的地から「漂えるマス」だけを流した距離場を下る。
    def soulDir(at: Grid.Cell, target: Grid.Cell, w: World.World): Option[Grid.Cell] =
        let field = GridSearch.distances(
            c -> { let (cx, cy) = c; World.soulCanDrift({ x = cx, y = cy }, w) },
            (target#x, target#y) :: Nil,
            MapDoc.cols(w#map) * MapDoc.rowCount(w#map));
        Map.get((at#x, at#y), field) |> Option.flatMap(here ->
            (Dir4.Up :: Dir4.Down :: Dir4.Left :: Dir4.Right :: Nil)
                |> List.filterMap(d -> {
                    let n = Grid.neighborOf(at, d);
                    Map.get((n#x, n#y), field) |> Option.map(dist -> (dist, n))
                })
                |> List.filter(entry -> fst(entry) < here)
                |> List.sortBy(fst)
                |> List.head
                |> Option.map(snd))

    // ── カメラ ──

    /// マスへ注視を滑らせる。滑りの起点はいまの実際の注視点（gaze があればそれ、
    /// なければ主人公の中心）— カットの継ぎ目でカメラが跳ばない。
    def tickLook(dtv: Float64, cell: Grid.Cell, pan: Float64, rest: List[CutsceneDoc.Cut],
                 s: State, w: World.World): (State, World.World) =
        match s#progress {
            case Progress.Fresh =>
                let goal = boardCenterOf(cell);
                if (pan <= 0.0)
                    (next(rest, s), World.step(None, dtv, { gaze = Some(goal) | w }))
                else
                    tickPan(dtv, { origin = focusOf(w), goal = goal,
                                   spent = 0.0, total = pan, back = false }, rest, s, w)
            case Progress.Panning(p) => tickPan(dtv, p, rest, s, w)
            case _                   => (next(rest, s), World.step(None, dtv, w))
        }

    /// 注視を主人公追従へ戻す。滑り終えた拍に gaze を外す（以後はカメラが主人公を追う）。
    def tickLookBack(dtv: Float64, pan: Float64, rest: List[CutsceneDoc.Cut],
                     s: State, w: World.World): (State, World.World) =
        match s#progress {
            case Progress.Fresh =>
                match w#gaze {
                    case None => (next(rest, s), World.step(None, dtv, w))
                    case Some(looking) =>
                        if (pan <= 0.0)
                            (next(rest, s), World.step(None, dtv, { gaze = None | w }))
                        else
                            tickPan(dtv, { origin = looking, goal = World.girlBoardCenter(w),
                                           spent = 0.0, total = pan, back = true }, rest, s, w)
                }
            case Progress.Panning(p) => tickPan(dtv, p, rest, s, w)
            case _                   => (next(rest, s), World.step(None, dtv, w))
        }

    /// 滑りを dt ぶん進める。位置はなめらかな出入り（smoothstep）で刻む。
    /// 滑り切った拍に、戻り（back）なら gaze を外し、行き（look）なら注視を留める。
    def tickPan(dtv: Float64, p: Pan,
                rest: List[CutsceneDoc.Cut], s: State, w: World.World): (State, World.World) =
        let spent = p#spent + dtv;
        let u = Float64.min(1.0, spent / Float64.max(0.001, p#total));
        let eased = u * u * (3.0 - 2.0 * u);
        let at = { x = p#origin#x + (p#goal#x - p#origin#x) * eased,
                   y = p#origin#y + (p#goal#y - p#origin#y) * eased };
        if (u >= 1.0) {
            let landed = if (p#back) None else Some(p#goal);
            (next(rest, s), World.step(None, dtv, { gaze = landed | w }))
        }
        else
            (stay(Progress.Panning({ spent = spent | p }), s),
             World.step(None, dtv, { gaze = Some(at) | w }))

    /// 幕を掛ける・明ける。いまの濃さから目標（黒 or 無し）へ secs 秒かけて滑らかに寄せる。
    /// 起点を「いまの濃さ」から取るので、掛けている途中で明けに切り替えても跳ばない。
    def tickFade(dtv: Float64, shade: { dark = Bool, secs = Float64 },
                 rest: List[CutsceneDoc.Cut], s: State, w: World.World): (State, World.World) =
        let target = if (shade#dark) 1.0 else 0.0;
        match s#progress {
            case Progress.Fading(f) => fadeOn(dtv, f, target, rest, s, w)
            case _ =>
                if (shade#secs <= 0.0)
                    (next(rest, s), World.step(None, dtv, { curtain = target | w }))
                else
                    fadeOn(dtv, { origin = w#curtain, spent = 0.0, total = shade#secs },
                           target, rest, s, w)
        }

    /// 幕の滑りを dt ぶん進める（なめらかな出入り。パンと同じ smoothstep）。
    def fadeOn(dtv: Float64, f: Curtain, target: Float64, rest: List[CutsceneDoc.Cut],
               s: State, w: World.World): (State, World.World) =
        let spent = f#spent + dtv;
        let u = Float64.min(1.0, spent / Float64.max(0.001, f#total));
        let eased = u * u * (3.0 - 2.0 * u);
        let level = f#origin + (target - f#origin) * eased;
        if (u >= 1.0)
            (next(rest, s), World.step(None, dtv, { curtain = target | w }))
        else
            (stay(Progress.Fading({ spent = spent | f }), s),
             World.step(None, dtv, { curtain = level | w }))

    /// いまカメラが見つめている点（盤の中の px。View.focusCenter と同じ答え）。
    def focusOf(w: World.World): Vec2.Vec2 =
        match w#gaze {
            case Some(p) => p
            case None    => World.girlBoardCenter(w)
        }

    /// マスの中心（盤の中の px）。
    def boardCenterOf(cell: Grid.Cell): Vec2.Vec2 =
        Grid.cellCenterOf(World.tileSize(), cell)

    // ── 場面ごと移す ──

    /// 別の部屋のマスへ移す。部屋が無い・立てないマスならこのカットは飛ぶ（fail-open —
    /// 半端に移して見当違いの場所に立たせない）。言葉は閉じ、人魂は新しい部屋の宣言から起こす。
    def tickJump(dtv: Float64, to: { room = String, cell = Grid.Cell, facing = Dir4.Dir4 },
                 rest: List[CutsceneDoc.Cut], s: State, w: World.World): (State, World.World) =
        match Rooms.byId(w#rooms, to#room) {
            case None =>
                (skip("部屋 \"${to#room}\" が無い", rest, s), World.step(None, dtv, w))
            case Some(room) =>
                let entered = { map = room, girl = to#cell, prev = to#cell,
                                moveT = 1.0, walking = false, facing = to#facing,
                                soul = World.soulOf(room, w#kind, w#held),
                                dialog = UiDialog.closed(), spoken = 0 | w };
                if (World.walkable(to#cell, entered))
                    (next(rest, s), World.step(None, dtv, entered))
                else
                    (skip("\"${to#room}\" の (${to#cell#x},${to#cell#y}) には立てない",
                          rest, s),
                     World.step(None, dtv, w))
        }

    // ── 演じ切る（bake とテストの入口） ──

    /// 演じ切った結果。frames = コマの列（先頭 = 始まりの姿）、
    /// notes = 演じながら残した報せ（飛ばしたカット・打ち切り。無ければ空）。
    pub type alias Played = { frames = List[World.World], notes = List[String] }

    /// シーンを最初から最後まで演じ、コマの列と報せを返す。
    /// 終わりのコマでカメラは必ず追従へ戻る — 脚本が LookBack を書き忘れても、
    /// シーンの外へ注視を持ち出さない。
    pub def perform(doc: CutsceneDoc.Doc, w0: World.World): Played =
        let (s0, staged) = stage(doc, w0);
        let (ended, played) = play(maxFrames(), s0, staged, staged :: Nil);
        // 上限で切れたのか、演じ切ったのかを画からは区別できないので、言葉で残す。
        let notes = if (done(ended)) ended#notes
                    else "カット${ended#at} の途中、${maxFrames()} コマで打ち切った"
                         + "(脚本が長すぎるか、終われないカットがある)" :: ended#notes;
        let closed = match played {
            case last :: earlier =>
                if (Option.isEmpty(last#gaze)) played
                else ({ gaze = None | last }) :: last :: earlier
            case Nil => played
        };
        { frames = closed |> List.reverse, notes = notes |> List.reverse }

    /// コマの列だけ（報せを見ない呼び出し向け）。
    pub def frames(doc: CutsceneDoc.Doc, w0: World.World): List[World.World] =
        perform(doc, w0)#frames

    def play(remaining: Int32, s: State, w: World.World,
             acc: List[World.World]): (State, List[World.World]) =
        if (remaining <= 0 or done(s)) (s, acc)
        else {
            let (s2, w2) = tick(dt(), s, w);
            play(remaining - 1, s2, w2, w2 :: acc)
        }

    /// 演じ切った終わりの姿だけ（テストの検査用）。
    pub def finalWorld(doc: CutsceneDoc.Doc, w0: World.World): World.World =
        let (s0, staged) = stage(doc, w0);
        settle(maxFrames(), s0, staged)

    def settle(remaining: Int32, s: State, w: World.World): World.World =
        if (remaining <= 0 or done(s)) { gaze = None | w }
        else {
            let (s2, w2) = tick(dt(), s, w);
            settle(remaining - 1, s2, w2)
        }
}
