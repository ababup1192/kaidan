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
}
