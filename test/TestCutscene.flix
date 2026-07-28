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
        // 1 フィールドだけ書いた JSON はそこだけ効き、残りは既定のまま。
        let doc = CutsceneDoc.fromJson("{\"version\":1, \"room\": \"musicroom\"}")
            |> Option.getWithDefault(CutsceneDoc.defaults());
        Assert.assertEq(
            expected = ("musicroom", CutsceneDoc.defaults()#id),
            (doc#room, doc#id))

    @Test
    def testCutsceneCutsFollowJson(): Unit \ Assert =
        // カットの種類と数は JSON に追随する。知らないカット・形の違うカットは
        // **その 1 つだけ**黙って飛び、残りは演じられる(fail-open)。
        // 知らない向きの綴りは down に倒れる。
        let text = "{\"version\":1, \"startX\":9, \"startY\":8, \"facing\":\"ななめ\","
            + " \"cuts\":["
            + "  {\"wait\": 0.5},"
            + "  {\"walkTo\": {\"x\": 4, \"y\": 7}},"
            + "  {\"おどる\": true},"
            + "  {\"walkTo\": \"つづりちがい\"},"
            + "  {\"say\": [\"あ\", \"い\"]},"
            + "  {\"look\": {\"x\": 1, \"y\": 2}, \"pan\": 0.8},"
            + "  {\"jump\": {\"room\": \"hall2\", \"x\": 3, \"y\": 4, \"facing\": \"up\"}}"
            + " ]}";
        let doc = CutsceneDoc.fromJson(text)
            |> Option.getWithDefault(CutsceneDoc.defaults());
        Assert.assertEq(
            expected = ((9, 8), Dir4.Down,
                        "wait" :: "walkTo" :: "say" :: "look" :: "jump" :: Nil),
            ((doc#start#x, doc#start#y), doc#facing,
             doc#cuts |> List.map(CutsceneDoc.kindOf)))
}
