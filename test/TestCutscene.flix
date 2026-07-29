// イベントシーン(カットシーン)のテスト。
// JSON 橋渡し(CutsceneDoc: 最大 3 本)と、演じる規則(Cutscene: 進行と終わり方)を見る。
// 期待値は Doc から導き、マスの数値は fixture の脚本そのものから取る(写経しない)。
mod TestCutscene {

    // ══════════════════════════════════════════════════════
    // CutsceneDoc(JSON 橋渡し)
    // ══════════════════════════════════════════════════════

    @Test
    def testCutsceneBrokenJsonFallsBackToDefaults(): Unit \ Assert =
        // 壊れた JSON は「カットの無い空のシーン」へ倒れる(bake は必ず走り切る)。
        let doc = CutsceneDoc.fromJson("{ broken")
            |> Option.getWithDefault(CutsceneDoc.defaults());
        Assert.assertEq(
            expected = (CutsceneDoc.defaults()#id, 0),
            (doc#id, List.length(doc#cuts)))

    @Test
    def testCutsceneOverridesOneField(): Unit \ Assert =
        // 書いたフィールド(room / held)だけ効き、残りは既定のまま。
        // held を書かなければ手ぶら(空)に倒れる。
        let doc = CutsceneDoc.fromJson(
                "{\"version\":1, \"room\": \"musicroom\", \"held\": [\"torch\"]}")
            |> Option.getWithDefault(CutsceneDoc.defaults());
        Assert.assertEq(
            expected = ("musicroom", "torch" :: Nil, CutsceneDoc.defaults()#id, Nil),
            (doc#room, doc#held, doc#id, CutsceneDoc.defaults()#held))

    @Test
    def testCutsceneCutsFollowJson(): Unit \ Assert =
        // カットの種類と数は JSON に追随する。知らないカット・形の違うカットは
        // **列から抜けずに Broken の印になる**(通し番号が JSON とずれない —
        // 演じる側が番号つきで報せて飛ばす)。知らない向きの綴りは down に倒れる。
        let text = "{\"version\":1, \"startX\":9, \"startY\":8, \"facing\":\"ななめ\","
            + " \"cuts\":["
            + "  {\"wait\": 0.5},"
            + "  {\"walkTo\": {\"x\": 4, \"y\": 7}},"
            + "  {\"おどる\": true},"
            + "  {\"walkTo\": \"つづりちがい\"},"
            + "  {\"say\": [\"あ\", \"い\"]},"
            + "  {\"look\": {\"x\": 1, \"y\": 2}, \"pan\": 0.8},"
            + "  {\"backTo\": {\"x\": 2, \"y\": 2}},"
            + "  {\"push\": \"up\"},"
            + "  {\"soulAppear\": {\"x\": 3, \"y\": 3}},"
            + "  {\"soulVanish\": true},"
            + "  {\"fade\": \"out\", \"secs\": 0.5},"
            + "  {\"jump\": {\"room\": \"hall2\", \"x\": 3, \"y\": 4, \"facing\": \"up\"}}"
            + " ]}";
        let doc = CutsceneDoc.fromJson(text)
            |> Option.getWithDefault(CutsceneDoc.defaults());
        Assert.assertEq(
            expected = ((9, 8), Dir4.Down,
                        "wait" :: "walkTo" :: "broken" :: "broken"
                            :: "say" :: "look" :: "backTo" :: "push"
                            :: "soulAppear" :: "soulVanish" :: "fade" :: "jump" :: Nil),
            ((doc#start#x, doc#start#y), doc#facing,
             doc#cuts |> List.map(row -> CutsceneDoc.kindOf(row#cut))))

    // ══════════════════════════════════════════════════════
    // Cutscene(演じる規則。間取りは既定の 1 部屋)
    //
    //   ############
    //   ############      o = 床がぬけた穴
    //   #..........#      @ = 脚本の始まりのマス (2,2)
    //   #.@...oo...#
    //   #.....oo...#
    //   ############
    // ══════════════════════════════════════════════════════

    /// 既定の間取りで演じる脚本の土台（マスと向きだけ試験ごとに差し替える）。
    /// カットは守衛なし（only / unless 空）で包む。
    def scene(cuts: List[CutsceneDoc.Cut]): CutsceneDoc.Doc =
        { start = { x = 2, y = 2 },
          cuts = cuts |> List.map(cut -> { only = "", unless = "", cut = cut })
          | CutsceneDoc.defaults() }

    @Test
    def testCutsceneRunsToEnd(): Unit \ Assert =
        // 歩く → 言う → 注視 → 追従へ戻す、を演じ切ると:
        // 女の子は脚本の目的マスに立ち、言葉は閉じ、カメラは追従に戻っている。
        // 期待のマスは脚本の WalkTo そのものから取る(数値を写経しない)。
        let goal = { x = 5, y = 2 };
        let doc = scene(
               CutsceneDoc.Cut.WalkTo({ cell = goal, dash = false, back = false,
                                        waits = true })
            :: CutsceneDoc.Cut.Say("……だれも いない" :: Nil)
            :: CutsceneDoc.Cut.Look({ x = 8, y = 2 }, 0.3)
            :: CutsceneDoc.Cut.LookBack(0.3)
            :: Nil);
        let ended = Cutscene.finalWorld(doc, TestWorlds.neutral());
        Assert.assertEq(
            expected = ((goal#x, goal#y), false, true),
            ((ended#girl#x, ended#girl#y), World.talking(ended),
             Option.isEmpty(ended#gaze)))

    @Test
    def testCutsceneSkipsUnreachableWalk(): Unit \ Assert =
        // 板壁の中を目的地にした歩きは、凍らずにそのカットだけ飛び、次のカットへ進む
        // (fail-open — 女の子は動かず、続く Face は演じられる)。
        let doc = scene(
               CutsceneDoc.Cut.WalkTo({ cell = { x = 0, y = 0 }, dash = false, back = false,
                                        waits = true })
            :: CutsceneDoc.Cut.Face(Dir4.Left)
            :: Nil);
        let ended = Cutscene.finalWorld(doc, TestWorlds.neutral());
        Assert.assertEq(
            expected = ((doc#start#x, doc#start#y), Dir4.Left),
            ((ended#girl#x, ended#girl#y), ended#facing))

    @Test
    def testCutsceneMovesSoulAndFreezesDrift(): Unit \ Assert =
        // 人魂は脚本の指したマスへ滑り、演じている間は気まぐれに漂わない —
        // 長い待ちのあとも指した位置に必ず居る(凍結の規則)。
        // 期待のマスは脚本の SoulTo そのものから取る。
        let perch = { x = 5, y = 2 };
        let room = { soul = Some({ cell = { x = 8, y = 2 }, lines = Nil,
                                   reply = Nil, needs = "" }) | MapDoc.defaults() };
        let w0 = World.withRooms(room :: Nil, TestWorlds.neutral());
        let doc = scene(
               CutsceneDoc.Cut.SoulTo({ cell = perch, waits = true })
            :: CutsceneDoc.Cut.Wait(6.0)
            :: Nil);
        let ended = Cutscene.finalWorld(doc, w0);
        Assert.assertEq(
            expected = Some((perch#x, perch#y)),
            ended#soul |> Option.map(soul -> (soul#cell#x, soul#cell#y)))

    @Test
    def testCutsceneGuardFollowsHeld(): Unit \ Assert =
        // 守衛(only)は持ち物で効く条件行 — 持っていれば演じ、持っていなければ黙って飛ぶ。
        // 分岐ではないので流れは一本道のまま(編成・装備でセリフや動きを差し替える書き方)。
        let guarded = { start = { x = 2, y = 2 },
                        cuts = { only = World.lightItem(), unless = "",
                                 cut = CutsceneDoc.Cut.Face(Dir4.Left) } :: Nil
                        | CutsceneDoc.defaults() };
        let bare = Cutscene.finalWorld(guarded, TestWorlds.neutral());
        let lit = Cutscene.finalWorld({ held = World.lightItem() :: Nil | guarded },
                                      TestWorlds.neutral());
        Assert.assertEq(
            expected = (Dir4.Down, Dir4.Left),
            (bare#facing, lit#facing))

    // ══════════════════════════════════════════════════════
    // Director(実機再生: 勝手に女の子が動き出し、終わると操作が返る)
    // ══════════════════════════════════════════════════════

    /// 合図とシーンが消えるまで Director を回す(暴走の安全弁つき)。
    def playOut(n: Int32, w: World.World): World.World =
        if (n <= 0 or (Option.isEmpty(w#scene) and w#cue == "")) w
        else playOut(n - 1, Director.tick(Cutscene.dt(), w))

    /// GameDoc の prologue にシーンの id を書いた World(実機の始まり方そのもの)。
    def worldWithPrologue(script: CutsceneDoc.Doc): World.World =
        let base = TestWorlds.neutral();
        { game = { prologue = script#id | base#game },
          scenes = script :: Nil | base }

    @Test
    def testPrologueScenePlaysItselfAndReturnsControl(): Unit \ Assert =
        // GameDoc の prologue にシーンの id が書いてあると: 表紙の決定で合図(cue)が立ち、
        // Director が入力なしで女の子を動かし(= イベントシーン)、
        // 演じ終わると合図もシーンも消えて操作がプレイヤーへ返る。
        // 期待のマスは脚本の WalkTo そのものから取る(数値を写経しない)。
        let goal = { x = 5, y = 2 };
        let script = { id = "op", start = { x = 2, y = 2 },
                       cuts = { only = "", unless = "",
                                cut = CutsceneDoc.Cut.WalkTo(
                                    { cell = goal, dash = false, back = false,
                                      waits = true }) } :: Nil
                       | CutsceneDoc.defaults() };
        let ended = playOut(3600, World.confirm(worldWithPrologue(script)));
        Assert.assertEq(
            expected = ((goal#x, goal#y), true, ""),
            ((ended#girl#x, ended#girl#y), Option.isEmpty(ended#scene), ended#cue))

    @Test
    def testBeginAtEntersAskedCutWithEarlierCutsDone(): Unit \ Assert =
        // /scene?from=N の芯: カット N から始めても、N より前のカットの**結果**は
        // ぜんぶ済んでいる（速回しを同じシーケンサで通すので、頭から見たときと同じ姿）。
        // ここでは 1 歩目の歩きと向きが済み、3 番目の歩きはこれから演じられる。
        let waypoint = { x = 5, y = 2 };
        let goal = { x = 8, y = 2 };
        let doc = scene(
               CutsceneDoc.Cut.WalkTo({ cell = waypoint, dash = false, back = false,
                                        waits = true })
            :: CutsceneDoc.Cut.Face(Dir4.Left)
            :: CutsceneDoc.Cut.WalkTo({ cell = goal, dash = false, back = false,
                                        waits = true })
            :: Nil);
        let begun = Director.beginAt(doc, 3, TestWorlds.neutral());
        let ended = playOut(3600, begun);
        Assert.assertEq(
            expected = ((waypoint#x, waypoint#y), Dir4.Left, (goal#x, goal#y), Nil),
            ((begun#girl#x, begun#girl#y), begun#facing,
             (ended#girl#x, ended#girl#y), ended#sceneNotes))

    @Test
    def testBeginAtOutOfRangeClampsAndTellsWhy(): Unit \ Assert =
        // 脚本より大きい from は端（最後のカット）へ寄せて演じ、寄せたことを報せに残す
        // — fail-open だが無音にしない（報せは debug/scene-notes.log へ流れる）。
        let goal = { x = 5, y = 2 };
        let doc = scene(
               CutsceneDoc.Cut.Face(Dir4.Left)
            :: CutsceneDoc.Cut.WalkTo({ cell = goal, dash = false, back = false,
                                        waits = true })
            :: Nil);
        let ended = playOut(3600, Director.beginAt(doc, 9, TestWorlds.neutral()));
        Assert.assertEq(
            expected = ((goal#x, goal#y), 1),
            ((ended#girl#x, ended#girl#y), List.length(ended#sceneNotes)))

    @Test
    def testDirectorKeepsSkipNotes(): Unit \ Assert =
        // 演じられないカット(板壁の中への歩き)を含むシーンを実機(Director)で演じ切ると、
        // 飛ばした報せが World の sceneNotes に残る — 実機でも無音の fail-open にしない。
        // きれいに演じ切ったシーンでは報せは空のまま。
        let broken = { id = "op", start = { x = 2, y = 2 },
                       cuts = { only = "", unless = "",
                                cut = CutsceneDoc.Cut.WalkTo(
                                    { cell = { x = 0, y = 0 }, dash = false, back = false,
                                      waits = true }) } :: Nil
                       | CutsceneDoc.defaults() };
        let clean = { cuts = { only = "", unless = "",
                               cut = CutsceneDoc.Cut.Face(Dir4.Left) } :: Nil | broken };
        let badEnd = playOut(3600, World.confirm(worldWithPrologue(broken)));
        let goodEnd = playOut(3600, World.confirm(worldWithPrologue(clean)));
        Assert.assertEq(
            expected = (1, Nil),
            (List.length(badEnd#sceneNotes), goodEnd#sceneNotes))
}
