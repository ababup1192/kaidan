// ルールと進行だけをテストする(方針どおり)。座標の写経や描画・歩きコマ・明かりの
// 見た目はテストしない。期待値はリテラルでなく Doc(間取りの rows・既定値)から導く。
// このゲームのルールは 3 つ: 板壁は通れない・穴は入れて落ちる・出口は別の部屋へ移す。
// 「1 マスにかける時間」はツクールの規格そのものなので、そこだけは数を留める。
mod TestRules {

    // ══════════════════════════════════════════════════════
    // fixture: 2 部屋。部屋 a の上の通りの右端が部屋 b への出口。
    //
    //   部屋 a            部屋 b
    //   #########         #########
    //   #......E#         #E..N...#   @ = 女の子のはじまり
    //   #.@.o...#         #.......#   o = 床がぬけた穴
    //   #########         #########   E = 出口   N = 行き先が無い出口
    // ══════════════════════════════════════════════════════

    def roomA(): MapDoc.Doc =
        { version = 1, id = "a", name = "部屋a",
          rows =
                 "#########"
              :: "#.......#"
              :: "#...o...#"
              :: "#########"
              :: Nil,
          props = Nil,
          exits = { cell = { x = 7, y = 1 }, toRoom = "b", entry = { x = 1, y = 1 }, needs = "", needsLight = false } :: Nil,
          soul = None, triggers = Nil }

    def roomB(): MapDoc.Doc =
        { version = 1, id = "b", name = "部屋b",
          rows =
                 "#########"
              :: "#.......#"
              :: "#.......#"
              :: "#########"
              :: Nil,
          props = Nil,
          exits =
                 { cell = { x = 1, y = 1 }, toRoom = "a", entry = { x = 7, y = 1 }, needs = "", needsLight = false }
              :: { cell = { x = 4, y = 1 }, toRoom = "どこでもない", entry = { x = 1, y = 1 }, needs = "", needsLight = false }
              :: Nil,
          soul = None, triggers = Nil }

    /// 歩き・落下の脚本で使う Doc。ひとりごとは黙らせる（歩けるかどうかの試験に
    /// 言葉の送りを混ぜない）。ひとりごと自体は testGirlSpeaksBeforeWalking で試す。
    def game(): GameDoc.Doc =
        { startRoom = "a", start = { x = 2, y = 2 }, opening = Nil | GameDoc.defaults() }

    // ══════════════════════════════════════════════════════
    // fixture: 教室（机が 1 つ・人魂が 1 つ・床に穴）
    //
    //   #########
    //   #.D.@.SE#    @ = 女の子のはじまり  D = 机（通れない）  E = 引き戸（通れる）
    //   #.C.o...#    C = 椅子（通れない）  S = 人魂   o = 床がぬけた穴
    //   #########
    // ══════════════════════════════════════════════════════

    def roomC(): MapDoc.Doc =
        { version = 1, id = "c", name = "教室",
          rows =
                 "#########"
              :: "#.......#"
              :: "#..o....#"
              :: "#########"
              :: Nil,
          props = { kind = "desk", name = "", lines = Nil, take = "", cell = { x = 2, y = 1 } }
              :: { kind = "chair", name = "", lines = Nil, take = "", cell = { x = 2, y = 2 } }
              :: { kind = "door", name = "", lines = Nil, take = "", cell = { x = 7, y = 1 } }
              :: Nil,
          exits = Nil,
          soul = Some({ cell = { x = 6, y = 1 },
                        lines = "……ここに いた" :: "‥‥まだ かえらないの" :: Nil,
                        reply = Nil, needs = "" }), triggers = Nil }

    def deskCell(): Grid.Cell = { x = 2, y = 1 }

    /// 教室で歩き出した直後（人魂の右隣ではなく 1 マス空けた左に立つ）。
    def atClassroom(): World.World =
        World.confirm(World.initial({
            game = { startRoom = "c", start = { x = 4, y = 1 }, opening = Nil
                     | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: roomC() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    /// 穴のマス(fixture の rows から導く — 間取りを書き換えてもテストが追随する)。
    def pitCell(): Grid.Cell = { x = 4, y = 2 }

    def w0(): World.World =
        World.initial({ game = game(), rooms = roomA() :: roomB() :: roomC() :: Nil,
                        kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
                        sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
                        sfxTune = neutralTune(), scenes = Nil })

    /// 表紙から歩き出した直後の状態。
    def atStart(): World.World = World.confirm(w0())

    /// 1 歩ずつ渡り終えながら direction の列を歩く(テストの脚本)。
    def go(w: World.World, directions: List[Dir4.Dir4]): World.World =
        directions |> List.foldLeft((acc, d) -> World.stepOnce(d, acc), w)

    def rightTimes(n: Int32): List[Dir4.Dir4] =
        List.range(0, n) |> List.map(_ -> Dir4.Right)

    /// 部屋 a の出口（行き先で立つマスの期待値をここから導く）。
    def gateOfA(): MapDoc.Exit =
        List.head(roomA()#exits)
            |> Option.getWithDefault({ cell = { x = 0, y = 0 }, toRoom = "", needs = "", needsLight = false,
                                       entry = { x = 0, y = 0 } })

    /// 効果音のつまみは素通し（音のテストはここでは書かない — 鳴らす判断は AudioView の担当）。
    def neutralTune(): { master = Float64, sounds = Map[String, SfxTuneDoc.Tune] } =
        { master = 1.0, sounds = Map.empty() }

    /// マスを (x, y) に写す(レコードは == で比べられないので、assert は tuple で比べる)。
    def at(cell: Grid.Cell): (Int32, Int32) = (cell#x, cell#y)

    // ══════════════════════════════════════════════════════
    // 進行(表紙 → 廊下 → 落下 → 廊下)
    // ══════════════════════════════════════════════════════

    @Test
    def testTitleConfirmStartsWalk(): Unit \ Assert =
        // 表紙で決定すると、はじめの部屋のはじめのマスから歩き出す。
        let w = atStart();
        Assert.assertEq(expected = (World.Phase.Play, at(game()#start), game()#startRoom),
            (w#phase, at(w#girl), w#map#id))

    @Test
    def testTitleIgnoresWalk(): Unit \ Assert =
        // 表紙では向きキーを押しても動かない(歩き出すのは決定キーだけ)。
        let w = World.step(Some(Dir4.Right), 1.0, w0());
        Assert.assertEq(expected = (World.Phase.Title, at(game()#start)), (w#phase, at(w#girl)))

    @Test
    def testFallenConfirmRestartsFromStart(): Unit \ Assert =
        // 落ちたあと決定すると、はじめの部屋のはじめのマスから仕切り直す。
        let fell = go(atStart(), rightTimes(2));
        let again = World.confirm(fell);
        Assert.assertEq(expected = (World.Phase.Play, at(game()#start), 0),
            (again#phase, at(again#girl), again#steps))

    // ══════════════════════════════════════════════════════
    // 歩ける・ぶつかる・落ちる
    // ══════════════════════════════════════════════════════

    @Test
    def testWallBlocksButFloorPasses(): Unit \ Assert =
        // 板壁へは進めず向きだけ変わる。床板へは進める。
        let blocked = go(atStart(), Dir4.Down :: Nil);
        let moved = go(atStart(), Dir4.Left :: Nil);
        Assert.assertEq(expected = (at(game()#start), Dir4.Down, (1, 2)),
            (at(blocked#girl), blocked#facing, at(moved#girl)))

    @Test
    def testPitIsEnterableUnlikeWall(): Unit \ Assert =
        // 穴は「歩ける」判定では通れる — 壁と同じ扱いにすると落ちる目がなくなる。
        let w = atStart();
        Assert.assertEq(expected = (true, false),
            (World.walkable(pitCell(), w), World.walkable({ x = 0, y = 2 }, w)))

    @Test
    def testSteppingIntoPitFalls(): Unit \ Assert =
        // 穴を踏んだら落ちる(そのマスに立った状態で Fallen になる)。
        let fell = go(atStart(), rightTimes(2));
        Assert.assertEq(expected = (World.Phase.Fallen, at(pitCell())),
            (fell#phase, at(fell#girl)))

    @Test
    def testFallenStopsWalking(): Unit \ Assert =
        // 落ちたあとは向きキーで動かない(やり直すまで廊下は進まない)。
        let fell = go(atStart(), rightTimes(2));
        let pushed = World.step(Some(Dir4.Right), 1.0, fell);
        Assert.assertEq(expected = (World.Phase.Fallen, at(pitCell())),
            (pushed#phase, at(pushed#girl)))

    @Test
    def testStepsCountOnlyWhenMoved(): Unit \ Assert =
        // 歩数は実際に進んだときだけ増える(壁の前の足踏みは数えない)。
        let walked = go(atStart(), Dir4.Left :: Nil);
        let bumped = go(atStart(), Dir4.Down :: Dir4.Down :: Nil);
        Assert.assertEq(expected = (1, 0), (walked#steps, bumped#steps))

    // ══════════════════════════════════════════════════════
    // 1 マスにかける時間と、押しっぱなし
    // ══════════════════════════════════════════════════════

    @Test
    def testTileTakesMoveSpeedTime(): Unit \ Assert =
        // 1 マスは Doc の移動速度が決めた時間をかけて渡る。半分では着かない。
        let w = atStart();
        let full = World.secondsPerTile(w);
        let half = World.step(None, full / 2.0, World.beginStep(Dir4.Left, w));
        let done = World.step(None, full / 2.0, half);
        Assert.assertEq(expected = (true, false), (World.moving(half), World.moving(done)))

    @Test
    def testHeldDirectionKeepsWalking(): Unit \ Assert =
        // 押しっぱなしなら、1 マス渡り終えた拍でそのまま次の一歩へ入る(立ち止まらない)。
        // 離していれば着いたところで止まる。
        // 舞台は上の通り（右へ何マスも続いているので、次の一歩が壁で止まらない）。
        let w = go(atStart(), Dir4.Up :: Nil);
        let full = World.secondsPerTile(w);
        let held = World.step(Some(Dir4.Right), full, World.beginStep(Dir4.Right, w));
        let released = World.step(None, full, World.beginStep(Dir4.Right, w));
        Assert.assertEq(expected = ((4, 1), true, (3, 1), false),
            (at(held#girl), World.moving(held), at(released#girl), World.moving(released)))

    // ══════════════════════════════════════════════════════
    // 場所移動(出口)
    // ══════════════════════════════════════════════════════

    @Test
    def testExitMovesToOtherRoom(): Unit \ Assert =
        // 出口のマスを踏むと、行き先の部屋の entry に立つ。
        let w = go(go(atStart(), Dir4.Up :: Nil), rightTimes(5));
        Assert.assertEq(expected = (gateOfA()#toRoom, at(gateOfA()#entry)),
            (w#map#id, at(w#girl)))

    @Test
    def testWakeAnimationWaitsForTheTitleToBeDismissed(): Unit \ Assert =
        // 目覚めの演出は決定を押してから始まる。表紙で時計を進めてしまうと、
        // はじめる前に演出が済んでしまい、歩き出したときにもう一度流れる（二度流れて見える）。
        // ひとりごとを持つ間取りで見る（opening が空だと最初から立っていて演出が無い）。
        let lying = World.initial({ game = { opening = "……ここ どこ" :: Nil | game() },
                                    rooms = roomA() :: roomB() :: roomC() :: Nil,
                                    kind = KindDoc.defaults(), theme = ThemeDoc.defaults(),
                                    floor = FloorDoc.defaults(), sprites = PxSpriteDoc.empty(),
                                    terrain = TerrainDoc.defaults(), sfxTune = neutralTune(), scenes = Nil });
        let waited = World.step(None, 3.0, lying);
        let started = World.step(None, 0.2, World.confirm(waited));
        Assert.assertEq(expected = (0.0, true),
            (waited#wakeClock, started#wakeClock > 0.0 and started#wakeClock < 1.0))

    @Test
    def testHeldDirectionKeepsWalkingAfterAnExit(): Unit \ Assert =
        // 部屋を移った直後も、押しっぱなしならそのまま歩き続ける（場面転換で足踏みしない）。
        // 階段を押しっぱなしで往復しないのは入力を止めるからではなく、上った先では階段の口が
        // 背中側に来るように出口を置いてあるから — そこは間取り（Doc）の仕事。
        let entered = go(go(atStart(), Dir4.Up :: Nil), rightTimes(5));
        let stepped = World.step(Some(Dir4.Right), World.secondsPerTile(entered), entered);
        Assert.assertEq(expected = true,
            at(stepped#girl) != at(gateOfA()#entry) or World.moving(stepped))

    @Test
    def testExitToUnknownRoomStaysPut(): Unit \ Assert =
        // 行き先の部屋が無い出口では動かない(編集ミスでゲームが壊れない)。
        let inB = go(go(atStart(), Dir4.Up :: Nil), rightTimes(5));
        let onto = go(inB, rightTimes(3));
        Assert.assertEq(expected = ("b", (4, 1)), (onto#map#id, at(onto#girl)))

    // ══════════════════════════════════════════════════════
    // 教室（机・人魂・話しかける）
    // ══════════════════════════════════════════════════════

    @Test
    def testDeskBlocksTheGirl(): Unit \ Assert =
        // 机は板壁と同じで通れない（床に置いた物なので rows でなく props で決まる）。
        let w = go(atClassroom(), Dir4.Left :: Dir4.Left :: Nil);
        Assert.assertEq(expected = ((3, 1), true),
            (at(w#girl), World.blockedByProp(deskCell(), w)))

    @Test
    def testChairBlocksButDoorDoesNot(): Unit \ Assert =
        // 椅子は机と同じで通れない。引き戸は踏んで抜けるマスなのでふさがない。
        let w = atClassroom();
        Assert.assertEq(expected = (true, false, true),
            (World.blockedByProp({ x = 2, y = 2 }, w),
             World.blockedByProp({ x = 7, y = 1 }, w),
             World.walkable({ x = 7, y = 1 }, w)))

    @Test
    def testGirlAndSoulDoNotPassThroughEachOther(): Unit \ Assert =
        // 女の子は人魂のマスへ踏み込めず、人魂も女の子のマスへは漂ってこない。
        let beside = go(atClassroom(), Dir4.Right :: Nil);
        let pushed = go(beside, Dir4.Right :: Nil);
        Assert.assertEq(expected = (at(beside#girl), false, false),
            (at(pushed#girl),
             World.walkable({ x = 6, y = 1 }, beside),
             World.soulCanDrift(beside#girl, beside)))

    @Test
    def testSoulDriftsOverDeskAndPit(): Unit \ Assert =
        // 人魂は浮いているので机の上も穴の上も越える。板壁だけは越えない。
        let w = atClassroom();
        Assert.assertEq(expected = (true, true, false),
            (World.soulCanDrift(deskCell(), w),
             World.soulCanDrift({ x = 3, y = 2 }, w),
             World.soulCanDrift({ x = 0, y = 1 }, w)))

    @Test
    def testSoulKeepsOffWalls(): Unit \ Assert =
        // しばらく漂わせても板壁の中には入らない（行けない向きを引いたら留まる）。
        // 400 拍 = 60 分の 1 秒 × 400 ≒ 6.7 秒。留まる秒と 1 マスの秒からして数歩は動く。
        let w = List.range(0, 400)
            |> List.foldLeft((acc, _i) -> World.step(None, 1.0 / 60.0, acc), atClassroom());
        let onWall = w#soul
            |> Option.map(s -> MapDoc.solidAt(s#cell, w#map))
            |> Option.getWithDefault(true);
        let hopped = w#soul |> Option.map(s -> s#hops > 0) |> Option.getWithDefault(false);
        Assert.assertEq(expected = (false, true), (onWall, hopped))

    @Test
    def testTalkNeedsFacingTheSoul(): Unit \ Assert =
        // 人魂の真ん前を向いて決定したときだけ言葉が出る。
        let beside = go(atClassroom(), Dir4.Right :: Nil);
        let facing = World.confirm({ facing = Dir4.Right | beside });
        let away = World.confirm({ facing = Dir4.Left | beside });
        Assert.assertEq(expected = (true, false),
            (World.talking(facing), World.talking(away)))

    @Test
    def testTalkingStopsTheGirl(): Unit \ Assert =
        // 言葉が出ているあいだは歩けない（読ませるのがルール）。
        let talking = World.confirm({ facing = Dir4.Right | go(atClassroom(), Dir4.Right :: Nil) });
        let pushed = World.step(Some(Dir4.Left), 1.0, talking);
        Assert.assertEq(expected = (at(talking#girl), true),
            (at(pushed#girl), World.talking(pushed)))

    @Test
    def testTalkClosesAfterReadingThrough(): Unit \ Assert =
        // 読み終えてから決定すると閉じる。もう一度話しかけると次の言葉が出る。
        let talking = World.confirm({ facing = Dir4.Right | go(atClassroom(), Dir4.Right :: Nil) });
        let read = World.step(None, 20.0, talking);
        let closed = World.confirm(read);
        let again = World.confirm(closed);
        Assert.assertEq(expected = (false, true, 2),
            (World.talking(closed), World.talking(again), again#spoken))

    // ══════════════════════════════════════════════════════
    // 女の子の言葉（人魂とは別の話し手）
    // ══════════════════════════════════════════════════════

    @Test
    def testGirlSpeaksBeforeWalking(): Unit \ Assert =
        // 目覚めの振り付け（倒れている → しゃがむ → 首を振る）を終えると、歩き出す前に
        // 女の子がひとりごとを言う（GameDoc#opening）。
        // 言うか黙るかは Doc の中身で決まるので、期待値も Doc から導く。
        let doc = GameDoc.defaults();
        let started = World.confirm(World.initial({
            game = { startRoom = "a", start = { x = 2, y = 2 } | doc },
            rooms = roomA() :: roomB() :: roomC() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }));
        let woken = World.step(None, World.wakeSpeakAt(), started);
        let speaks = not List.isEmpty(doc#opening);
        Assert.assertEq(expected = (speaks, speaks, false),
            (World.talking(woken), World.girlTalking(woken), World.talking(started)))

    @Test
    def testGirlAnswersTheSoulOnlyOnce(): Unit \ Assert =
        // 人魂の言葉をはじめて聞き終えた拍だけ、女の子が返す。2 度目は黙る
        //（同じ驚きを毎回繰り返さない）。
        let facing = { facing = Dir4.Right | go(atClassroomWithReply(), Dir4.Right :: Nil) };
        let replied = World.confirm(readOut(World.confirm(facing)));
        let closed = dismiss(replied);
        let again = World.confirm(readOut(World.confirm(closed)));
        Assert.assertEq(expected = (true, false),
            (World.girlTalking(replied), World.talking(again)))

    /// 人魂に返しを宣言した教室で歩き出した直後。
    def atClassroomWithReply(): World.World =
        let room = { soul = roomC()#soul |> Option.map(s ->
                        { reply = "……いま しゃべった" :: Nil | s }) | roomC() };
        World.confirm(World.initial({
            game = { startRoom = "c", start = { x = 4, y = 1 }, opening = Nil
                     | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: room :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    /// いま出ている言葉を最後まで出す（文字送りを使い切る）。
    def readOut(w: World.World): World.World = World.step(None, 20.0, w)

    /// 出ている言葉を送り切って閉じる。
    def dismiss(w: World.World): World.World =
        if (World.talking(w)) dismiss(World.confirm(readOut(w))) else w

    // ══════════════════════════════════════════════════════
    // 鍵と錠(探索の筋)
    //
    //   部屋 k                    部屋 b へ
    //   #########
    //   #.@....E#   @ = はじまり  E = 錠のかかった出口
    //   #.k..G..#   k = 落ちている鍵  G = 道をふさぐ人魂
    //   #########   （どちらも開く鍵の名前は "silver"）
    // ══════════════════════════════════════════════════════

    /// 鍵の名前（fixture と期待値をこの 1 か所から導く）。
    def silver(): String = "silver"

    def keyCell(): Grid.Cell = { x = 2, y = 2 }
    def guardCell(): Grid.Cell = { x = 5, y = 2 }
    def lockedCell(): Grid.Cell = { x = 7, y = 1 }

    def roomK(): MapDoc.Doc =
        { version = 1, id = "k", name = "錠の間",
          rows = "#########" :: "#.......#" :: "#.......#" :: "#########" :: Nil,
          props = { kind = "key", name = silver(), lines = Nil, take = "", cell = keyCell() } :: Nil,
          exits = { cell = lockedCell(), toRoom = "b", entry = { x = 1, y = 1 },
                    needs = silver(), needsLight = false } :: Nil,
          soul = Some({ cell = guardCell(), lines = "……とおさない" :: Nil,
                        reply = Nil, needs = silver() }), triggers = Nil }

    /// 錠の間で歩き出した直後（鍵の 1 マス上に立つ）。
    def atLocked(): World.World =
        World.confirm(World.initial({
            game = { startRoom = "k", start = { x = 2, y = 1 }, opening = Nil
                     | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: roomK() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    /// 鍵の上に立って調べ、手に入れた拍のひとりごとを閉じたところ。
    def withKey(): World.World =
        dismiss(World.confirm(go(atLocked(), Dir4.Down :: Nil)))

    /// 鍵を持ったまま扉を押して回し、言葉を閉じたところ（まだくぐっていない）。
    def atOpenedDoor(): World.World =
        dismiss(go(withKey(), Dir4.Up :: rightTimes(5)))

    @Test
    def testKeyIsTakenByInspecting(): Unit \ Assert =
        // 鍵は踏んだだけでは手に入らない。足元（か目の前）を決定キーで調べて取る。
        let stoodOn = go(atLocked(), Dir4.Down :: Nil);
        let taken = withKey();
        Assert.assertEq(expected = (false, true, true, false),
            (World.hasKey(silver(), stoodOn), World.keyAt(keyCell(), stoodOn),
             World.hasKey(silver(), taken), World.keyAt(keyCell(), taken)))

    @Test
    def testKeyIsTakenFromTheCellAhead(): Unit \ Assert =
        // 目の前のマスの鍵も調べて取れる（鍵を踏まずに立ち止まった人が詰まらない）。
        let facing = { facing = Dir4.Down | atLocked() };
        Assert.assertEq(expected = true, World.hasKey(silver(), World.confirm(facing)))

    @Test
    def testLockedDoorOpensOnlyAfterTurningTheKey(): Unit \ Assert =
        // 閉まった扉には足を出せない（押すと「かぎが かかってる」）。
        // 鍵を持って押すと、その場で鍵を回して言葉が出る — くぐるのは次の一歩。
        let without = go(atLocked(), rightTimes(5));
        let turning = go(withKey(), Dir4.Up :: rightTimes(5));
        let through = go(atOpenedDoor(), Dir4.Right :: Nil);
        let stopped = { x = lockedCell()#x - 1, y = lockedCell()#y };
        Assert.assertEq(
            expected = ("k", at(stopped), true, "k", true, "b"),
            (without#map#id, at(without#girl), World.talking(without),
             turning#map#id, World.talking(turning), through#map#id))

    @Test
    def testTurningTheKeyIsHeard(): Unit \ Assert =
        // 鍵を回した拍にカチッと鳴る（開いたことが耳でも分かる）。
        let before = go(withKey(), Dir4.Up :: rightTimes(4));
        let turned = World.stepOnce(Dir4.Right, before);
        Assert.assertEq(expected = ("click" :: Nil, silent()),
            (AudioView.cues({ before = before, after = turned }),
             AudioView.cues({ before = turned, after = turned })))

    /// 明かりの要る出口を持つ部屋（懐中電灯は roomK に置かず、持ち物だけで試す）。
    /// 懐中電灯の落ちているマス（出口へ向かう通りから 1 段はずれた所に置く
    /// — 手ぶらの脚本が通りすがりに拾ってしまわないため）。
    def torchCell(): Grid.Cell = { x = 4, y = 2 }

    /// 明かりの要る出口を持つ部屋。懐中電灯は **take を書かずに** 置く
    /// — 「torch は踏んで拾う」という kind の既定をこの 1 本で通す。
    def roomLit(): MapDoc.Doc =
        { props = { kind = "torch", name = "", lines = Nil, take = "", cell = torchCell() }
                      :: roomK()#props,
          exits = { cell = lockedCell(), toRoom = "b", entry = { x = 1, y = 1 },
                    needs = "", needsLight = true } :: Nil | roomK() }

    def atDarkHall(): World.World =
        World.confirm(World.initial({
            game = { startRoom = "k", start = { x = 2, y = 1 }, opening = Nil
                     | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: roomLit() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    @Test
    def testDarkExitNeedsTheTorch(): Unit \ Assert =
        // 明かりの要る出口は、手ぶらでは押しても通れず「あかりを さがそう」と言う。
        // 懐中電灯は take を書かなくても踏んだだけで手に入り（kind の既定）、
        // 持てば通れる（鍵と違って回す一拍は要らない）。
        let empty = go(atDarkHall(), rightTimes(5));
        let picked = dismiss(go(atDarkHall(), Dir4.Down :: Dir4.Right :: Dir4.Right :: Nil));
        let holding = go(picked, Dir4.Up :: rightTimes(3));
        Assert.assertEq(expected = ("k", true, true, "b"),
            (empty#map#id, World.talking(empty),
             World.hasLight(picked), holding#map#id))

    @Test
    def testGuardSoulStepsAsideWhenTheKeyIsFound(): Unit \ Assert =
        // 道をふさぐ人魂は、鍵を手にした拍にその場で退く（部屋を出入りするまで待たせない）。
        let before = atLocked();
        Assert.assertEq(expected = (false, true),
            (World.walkable(guardCell(), before), World.walkable(guardCell(), withKey())))

    @Test
    def testGuardSoulDoesNotDrift(): Unit \ Assert =
        // 守っている人魂は漂わない（持ち場を離れたら通せんぼにならない）。
        let waited = World.step(None, KindDoc.defaults()#soulRest * 20.0, atLocked());
        Assert.assertEq(expected = true, World.soulAt(guardCell(), waited))

    // ══════════════════════════════════════════════════════
    // 宣言で決まる拾い方と、マスの仕掛け(triggers)
    //
    // 仕掛けは**表であってスクリプトではない** — 1 行が「どのマスで・どう起こすと・
    // 何を言い・何をくれるか」だけを書く(分岐も順序も変数も書けない)。
    // ここで確かめるのは、その表が鍵と同じ 1 つの袋(held)を通ること。
    //
    //   部屋 t          x= 1 2 3 4 5 6 7
    //   #########   y=1    . . I . . . G     I = 調べると起きる仕掛け(on="inspect")
    //   #..I...G#   y=2    T . W . N . V     G = 道をふさぐ人魂(V の gives で退く)
    //   #T.W.N.V#
    //   #########       T = 踏んで拾える物(take="step" の宣言だけで拾える)
    //                   W = 踏むと言葉が出る一度きりの仕掛け(gives なし)
    //                   N = needs 付きの仕掛け   V = 物をくれる仕掛け
    // ══════════════════════════════════════════════════════

    /// 踏んで拾う物の名前と、それを needs に持つ仕掛けの錠(fixture の唯一の出どころ)。
    def amulet(): String = "amulet"

    /// 仕掛けが渡す物の名前（人魂の needs と同じ名前 = 同じ規則を通る証拠）。
    def charm(): String = "charm"

    def amuletCell(): Grid.Cell = { x = 1, y = 2 }
    def whisperCell(): Grid.Cell = { x = 3, y = 2 }
    def needsCell(): Grid.Cell = { x = 5, y = 2 }
    def givesCell(): Grid.Cell = { x = 7, y = 2 }
    def inspectCell(): Grid.Cell = { x = 3, y = 1 }
    def gateSoulCell(): Grid.Cell = { x = 7, y = 1 }
    /// 人魂の隣にある、調べると言葉の出る一度きりの行（使い切ったあとを見るため）。
    def scratchCell(): Grid.Cell = { x = 6, y = 1 }
    /// 当たりのある物（棚）を置くマス。
    def cabinetCell(): Grid.Cell = { x = 4, y = 2 }

    /// 踏んで拾える物。kind は kind の表に無い名前 — **絵も既定の拾い方も無い kind** でも、
    /// take と name の宣言だけで拾える(懐中電灯の特別扱いがコードから消えた証拠)。
    def amuletProp(): MapDoc.Prop =
        { kind = "charmDoll", name = amulet(), lines = "……おまもり" :: Nil,
          take = "step", cell = amuletCell() }

    def roomT(): MapDoc.Doc =
        { version = 1, id = "t", name = "仕掛けの間",
          rows = "#########" :: "#.......#" :: "#.......#" :: "#########" :: Nil,
          props = amuletProp() :: Nil,
          exits = Nil,
          soul = Some({ cell = gateSoulCell(), lines = "……とおさない" :: Nil,
                        reply = Nil, needs = charm() }),
          triggers =
                 { cell = whisperCell(), on = "step", needs = "",
                   says = "……だれか よんだ" :: Nil, gives = "", once = true }
              :: { cell = needsCell(), on = "step", needs = amulet(),
                   says = "……おまもりが あたたかい" :: Nil, gives = "", once = true }
              :: { cell = givesCell(), on = "step", needs = "",
                   says = Nil, gives = charm(), once = true }
              :: { cell = inspectCell(), on = "inspect", needs = "",
                   says = "……ゆかに きずが ある" :: Nil, gives = "", once = true }
              :: { cell = scratchCell(), on = "inspect", needs = "",
                   says = "……かべに ひっかき きず" :: Nil, gives = "", once = true }
              :: Nil }

    /// 仕掛けの間の、番人ではなく **ただ漂う人魂** が居る版
    /// （持ち物の増えない仕掛けが人魂に触らないことを見るため）。
    def roomDrift(): MapDoc.Doc =
        { id = "td",
          soul = Some({ cell = { x = 1, y = 1 }, lines = "……" :: Nil,
                        reply = Nil, needs = "" }) | roomT() }

    /// 当たりのある物（棚）を「調べて拾える」ものとして置いた部屋。
    /// 棚は左右 1 マスぶん足を止めるので、拾う前はその列を通れない。
    def roomShelf(): MapDoc.Doc =
        { id = "s",
          props = { kind = "cabinet", name = "randoseru", lines = Nil,
                    take = "inspect", cell = cabinetCell() } :: Nil,
          soul = None, triggers = Nil | roomT() }

    /// その部屋のそのマスで歩き出した直後(立った拍には何も起きない)。
    def atRoom(room: MapDoc.Doc, start: Grid.Cell): World.World =
        World.confirm(World.initial({
            game = { startRoom = room#id, start = start, opening = Nil | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: room :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    def atTriggers(start: Grid.Cell): World.World = atRoom(roomT(), start)

    /// 人魂の居どころと、次の一歩までの数え（作り直されるとここが元へ戻る）。
    def soulSpot(w: World.World): Option[(Int32, Int32, Int32, Float64)] =
        w#soul |> Option.map(s -> (s#cell#x, s#cell#y, s#hops, s#restGauge))

    /// cell の 1 マス上（そこへ踏み込むための立ち位置）。
    def above(cell: Grid.Cell): Grid.Cell = { x = cell#x, y = cell#y - 1 }

    @Test
    def testAnyKindIsTakenWhenItDeclaresStep(): Unit \ Assert =
        // 拾い方は kind ではなく宣言が決める。懐中電灯でも鍵でもない kind に
        // take="step" と name を書けば、踏んだだけでその名前が持ち物に入る。
        let before = atTriggers(above(amuletCell()));
        let taken = go(before, Dir4.Down :: Nil);
        let name = MapDoc.heldName(amuletProp());
        Assert.assertEq(expected = (false, true),
            (World.holds(name, before), World.holds(name, taken)))

    @Test
    def testSayOnlyTriggerFiresOnlyOnce(): Unit \ Assert =
        // 物をくれない（言葉だけの）一度きりの仕掛けは、離れて踏み直しても二度目は出ない
        // — 持ち物から導けないので、起きた名札が fired に残っている。
        let first = go(atTriggers(above(whisperCell())), Dir4.Down :: Nil);
        let again = go(dismiss(first), Dir4.Up :: Dir4.Down :: Nil);
        Assert.assertEq(expected = (true, false),
            (World.talking(first), World.talking(again)))

    @Test
    def testTriggerStaysSilentUntilItsNeedsAreHeld(): Unit \ Assert =
        // needs 付きの仕掛けは、その名前を持つまで踏んでも黙っている（錠と同じ規則）。
        let barehanded = go(atTriggers(above(needsCell())), Dir4.Down :: Nil);
        let holding = go({ held = Set#{amulet()} | atTriggers(above(needsCell())) },
                         Dir4.Down :: Nil);
        Assert.assertEq(expected = (false, true),
            (World.talking(barehanded), World.talking(holding)))

    @Test
    def testTriggerGiftUnblocksTheGuardSoul(): Unit \ Assert =
        // 仕掛けの gives も鍵と同じ袋に入るので、その名前を needs にしている人魂は
        // 受け取った拍にその場で退く（鍵の prop と規則を分けていない証拠）。
        let before = atTriggers({ x = givesCell()#x - 1, y = givesCell()#y });
        let given = go(before, Dir4.Right :: Nil);
        Assert.assertEq(expected = (false, true, true),
            (World.walkable(gateSoulCell(), before),
             World.holds(charm(), given), World.walkable(gateSoulCell(), given)))

    /// 部屋 b に「入った拍の独白」を 1 行だけ足した版。**マスは書かない**
    /// （on="enter" はマスを見ないので、cell は既定のまま置いておける）。
    def roomBGreeting(): MapDoc.Doc =
        { triggers = { cell = { x = 0, y = 0 }, on = "enter", needs = "",
                       says = "……しずかだ" :: Nil, gives = "", once = true } :: Nil
          | roomB() }

    def atGreeting(): World.World =
        World.confirm(World.initial({
            game = game(), rooms = roomA() :: roomBGreeting() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    @Test
    def testEnterTriggerFiresOnceWhenTheRoomChanges(): Unit \ Assert =
        // 入った拍の仕掛けは、出口を渡り切って部屋が変わった拍に起きる
        // （踏むマスを書かなくてよい）。一度きりの行なので、出て入り直しても二度目は出ない。
        let entered = go(atGreeting(), Dir4.Up :: rightTimes(5));
        let again = go(dismiss(entered),
                       Dir4.Right :: Dir4.Left :: Dir4.Left :: Dir4.Right :: Nil);
        Assert.assertEq(expected = ("b", true, "b", false),
            (entered#map#id, World.talking(entered), again#map#id, World.talking(again)))

    @Test
    def testSayOnlyTriggerLeavesTheDriftingSoulAlone(): Unit \ Assert =
        // 言葉だけの仕掛けは持ち物を増やさないので、人魂を作り直さない
        // — 次の一歩を待っている途中の人魂が、踏んだ拍に数え直されない。
        let waited = World.step(None, KindDoc.defaults()#soulRest * 0.5,
                                atRoom(roomDrift(), above(whisperCell())));
        let fired = go(waited, Dir4.Down :: Nil);
        Assert.assertEq(expected = (soulSpot(waited), true),
            (soulSpot(fired), World.talking(fired)))

    @Test
    def testTakenPropStopsBlockingTheWay(): Unit \ Assert =
        // 当たりのある kind でも、拾える宣言があって手に入れれば床から消える
        // — 見えないのに通れない「透明な壁」を残さない（絵が消えるのと同じ答えで通れる）。
        let before = { facing = Dir4.Down | atRoom(roomShelf(), above(cabinetCell())) };
        let taken = World.confirm(before);
        Assert.assertEq(expected = (false, true),
            (World.walkable(cabinetCell(), before), World.walkable(cabinetCell(), taken)))

    @Test
    def testSpentInspectTriggerLetsTheSoulBeSpokenTo(): Unit \ Assert =
        // 使い切った一度きりの行は「無い」のと同じ — その上に立っていても
        // 正面の人魂に話しかけられる（起きられない行が話しかけを飲まない）。
        let scratched = World.confirm({ facing = Dir4.Right | atTriggers(scratchCell()) });
        let spoken = World.confirm(dismiss(scratched));
        Assert.assertEq(expected = (true, true),
            (World.girlTalking(scratched),
             World.talking(spoken) and not World.girlTalking(spoken)))

    @Test
    def testInspectTriggerNeedsTheConfirmKey(): Unit \ Assert =
        // on="inspect" の仕掛けは踏んでも起きない。目の前を決定キーで調べたときだけ起きる。
        let standing = atTriggers({ x = inspectCell()#x - 1, y = inspectCell()#y });
        let stepped = go(standing, Dir4.Right :: Nil);
        let inspected = World.confirm({ facing = Dir4.Right | standing });
        Assert.assertEq(expected = (false, true),
            (World.talking(stepped), World.talking(inspected)))

    // ══════════════════════════════════════════════════════
    // 鳴らす音の決まり(AudioView)
    // ══════════════════════════════════════════════════════

    /// 時計のかかった部屋（刻みが鳴る条件を満たす最小の間取り）。
    def roomD(): MapDoc.Doc =
        { version = 1, id = "d", name = "時計の間",
          rows = "#####" :: "#...#" :: "#####" :: Nil,
          props = { kind = "clock", name = "", lines = Nil, take = "", cell = { x = 3, y = 1 } } :: Nil,
          exits = Nil, soul = None, triggers = Nil }

    def atClock(): World.World =
        World.confirm(World.initial({
            game = { startRoom = "d", start = { x = 1, y = 1 } | GameDoc.defaults() },
            rooms = roomA() :: roomB() :: roomC() :: roomD() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    /// 時刻 seconds まで進めてから、さらに dt ぶん進めた前後で鳴る音
    /// （音は World に持たず、前後の差から決まる）。dt は実機の上限
    /// （project.json の maxDeltaTime）と同じ 0.05 秒。
    def beat(seconds: Float64): List[String] =
        let before = World.step(None, seconds, atClock());
        AudioView.cues({ before = before, after = World.step(None, 0.05, before) })

    /// 何も鳴らない（型を書くための空の並び）。
    def silent(): List[String] = Nil

    @Test
    def testClockAlternatesTickAndTock(): Unit \ Assert =
        // 半秒ごとに 1 打。何打目かの偶奇で 2 種を交互に鳴らす
        // （1 種だけだと振り子でなく機械の刻みに聞こえる）。
        Assert.assertEq(expected = ("tick" :: Nil, "tock" :: Nil, "tick" :: Nil),
            (beat(0.23), beat(0.73), beat(1.23)))

    @Test
    def testClockBeatsWhenThePendulumIsAtItsEnd(): Unit \ Assert =
        // 鳴るのは振り子が端に来る 0.25・0.75… であって、0.5 の倍数ではない
        // （絵はまん中を通っているのに音が鳴る、というずれを止める）。
        Assert.assertEq(expected = (silent(), "tick" :: Nil), (beat(0.48), beat(0.23)))

    @Test
    def testClockStaysSilentWithoutAClock(): Unit \ Assert =
        // 時計のかかっていない部屋では、目盛りを越えても鳴らない。
        let before = World.step(None, 0.23, atStart());
        Assert.assertEq(expected = silent(),
            AudioView.cues({ before = before, after = World.step(None, 0.05, before) }))

    @Test
    def testFootstepSoundsEveryFewTilesAndAlternates(): Unit \ Assert =
        // 足音は 3 マスにつき 1 打（1・4 マス目）で、打数の偶奇で 2 種を交互に使う
        // （一打目は歩き出しの拍で、短いほうの step1）。
        let start = atStart();
        let walk = List.scanLeft((w, _) -> World.stepOnce(Dir4.Right, w), start, List.range(0, 4));
        let cues = List.zip(walk, List.drop(1, walk))
            |> List.map(match (before, after) -> AudioView.cues({ before = before, after = after }));
        let stood = List.last(walk) |> Option.getWithDefault(start);
        Assert.assertEq(
            expected = (("step1" :: Nil) :: silent() :: silent() :: ("step2" :: Nil) :: Nil, silent()),
            (cues, AudioView.cues({ before = stood, after = stood })))

    // ══════════════════════════════════════════════════════
    // 音楽室から漏れてくるピアノ
    //
    //   ろうか h                          音楽室 m
    //   ####################              #####
    //   #.................E#              #.P.#   E = 音楽室への出口
    //   ####################              #####   P = ピアノ
    //
    // 「音楽室」は名前ではなくピアノの置いてある部屋として引くので、fixture も
    // ピアノを置くことで音楽室になる。
    // ══════════════════════════════════════════════════════

    def pianoDoor(): Grid.Cell = { x = 18, y = 1 }

    def hall(): MapDoc.Doc =
        { version = 1, id = "h", name = "ろうか",
          rows =
                 "####################"
              :: "#..................#"
              :: "####################"
              :: Nil,
          props = Nil,
          exits = { cell = pianoDoor(), toRoom = "m", entry = { x = 1, y = 1 }, needs = "", needsLight = false } :: Nil,
          soul = None, triggers = Nil }

    def musicRoom(): MapDoc.Doc =
        { version = 1, id = "m", name = "おんがくしつ",
          rows = "#####" :: "#...#" :: "#####" :: Nil,
          props = { kind = "piano", name = "", lines = Nil, take = "", cell = { x = 2, y = 1 } } :: Nil,
          exits = Nil,
          soul = None, triggers = Nil }

    /// ろうかの x に立って歩き出した直後。
    def atHall(x: Int32): World.World =
        World.confirm(World.initial({
            game = { startRoom = "h", start = { x = x, y = 1 }, opening = Nil
                     | GameDoc.defaults() },
            rooms = hall() :: musicRoom() :: Nil,
            kind = KindDoc.defaults(), theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(), terrain = TerrainDoc.defaults(),
            sfxTune = neutralTune(), scenes = Nil }))

    @Test
    def testPianoIsHeardOnlyNearTheDoor(): Unit \ Assert =
        // 聞こえ出す境目は World.pianoHearing()（数のリテラルでなく規則から導く）。
        // 1 マス外では聞こえず、境目に入った拍から聞こえる。
        let outside = atHall(pianoDoor()#x - World.pianoHearing() - 1);
        let inside = World.stepOnce(Dir4.Right, outside);
        Assert.assertEq(expected = (false, true),
            (World.pianoHeard(outside), World.pianoHeard(inside)))

    @Test
    def testMoonlightStartsOnceWhenComingIntoEarshot(): Unit \ Assert =
        // 月光は聞こえ出した拍に 1 度だけ流す（繰り返す音なので、以後の一歩では鳴らさない）。
        let outside = atHall(pianoDoor()#x - World.pianoHearing() - 1);
        let entered = World.stepOnce(Dir4.Right, outside);
        let further = World.stepOnce(Dir4.Right, entered);
        Assert.assertEq(expected = (true, false),
            (List.memberOf("moonlight", AudioView.cues({ before = outside, after = entered })),
             List.memberOf("moonlight", AudioView.cues({ before = entered, after = further }))))

    @Test
    def testEnteringTheMusicRoomSlamsAndStopsTheMusic(): Unit \ Assert =
        // 扉をくぐった拍に鍵盤が叩きつけられ、月光は止まる
        // （止めるのは Controls.applyPiano — ここでは「もう聞こえていない」ことを見る）。
        let before = atHall(pianoDoor()#x - 1);
        let after = World.stepOnce(Dir4.Right, before);
        Assert.assertEq(expected = (true, true, false, false),
            (World.pianoHeard(before),
             List.memberOf("slam", AudioView.cues({ before = before, after = after })),
             World.pianoHeard(after),
             List.memberOf("moonlight", AudioView.cues({ before = before, after = after }))))

    /// 歩かずに secs 秒ぶん時間を進める（音量の消え際を見るため）。
    def wait(secs: Float64, w: World.World): World.World =
        List.range(0, 60) |> List.foldLeft((acc, _) -> World.step(None, secs / 60.0, acc), w)

    /// 聞こえない所まで歩く（stepOnce は時間を進めないので、音量はまだ落ちていない）。
    def walkAway(w: World.World): World.World =
        List.range(0, World.pianoHearing() + 1)
            |> List.foldLeft((acc, _) -> World.stepOnce(Dir4.Left, acc), w)

    @Test
    def testMoonlightFadesOutInsteadOfCuttingWhenWalkingAway(): Unit \ Assert =
        // 遠ざかった時に急に消えず、World.pianoFadeOut() 秒かけて聞こえなくなる。
        let loud = atHall(pianoDoor()#x - 1) |> wait(World.pianoFadeIn());
        let far = walkAway(loud);
        let justAfter = World.step(None, 1.0 / 60.0, far);
        let later = wait(World.pianoFadeOut() * 1.1, far);
        Assert.assertEq(expected = (true, true, true),
            (loud#pianoVolume > 0.0, justAfter#pianoVolume > 0.0, later#pianoVolume == 0.0))

    @Test
    def testEnteringTheMusicRoomCutsTheMusicWithoutATail(): Unit \ Assert =
        // 扉をくぐった拍だけは余韻を残さない（鍵盤を叩きつけて止む）。
        let loud = atHall(pianoDoor()#x - 1) |> wait(World.pianoFadeIn());
        let entered = World.stepOnce(Dir4.Right, loud) |> (w -> World.step(None, 1.0 / 60.0, w));
        Assert.assertEq(expected = (true, 0.0), (loud#pianoVolume > 0.0, entered#pianoVolume))

    // ══════════════════════════════════════════════════════
    // 表示中の Doc(Studio のバッジ)
    // ══════════════════════════════════════════════════════

    @Test
    def testActiveDocsFollowPhase(): Unit \ Assert =
        // 手触り(kind)は廊下を歩いている間だけ「表示中」を名乗る。
        let titleIds = World.activeDocs(w0()) |> List.map(fst);
        let playIds = World.activeDocs(atStart()) |> List.map(fst);
        Assert.assertEq(expected = (false, true),
            (List.memberOf("kind", titleIds), List.memberOf("kind", playIds)))
}
