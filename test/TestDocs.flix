// JSON 橋渡しのテスト(1 Doc につき最大 3 本まで。同型の重複は書かない)。
// ThemeDoc は KindDoc と同型(フィールドの Or 読み)なので橋渡しは書かず、
// 派生色の導出だけ確かめる。TerrainDoc / PxSpriteDoc の橋渡しは engine 側で完結。
mod TestDocs {

    // ══════════════════════════════════════════════════════
    // MapDoc(廊下 1 枚: rows と掛け物と出口)
    // ══════════════════════════════════════════════════════

    @Test
    def testMapBrokenJsonFallsBackToDefaults(): Unit \ Assert =
        // 壊れた JSON は既定の廊下へ倒れる(ゲームは必ず起動する)。
        let doc = MapDoc.fromJson("{ broken") |> Option.getWithDefault(MapDoc.defaults());
        Assert.assertEq(
            expected = (MapDoc.defaults()#id, MapDoc.rowCount(MapDoc.defaults())),
            (doc#id, MapDoc.rowCount(doc)))

    @Test
    def testMapOverridesOneField(): Unit \ Assert =
        // 1 フィールドだけ書いた JSON はそこだけ効き、残りは既定のまま。
        let doc = MapDoc.fromJson("{\"version\":1, \"name\": \"北の廊下\"}")
            |> Option.getWithDefault(MapDoc.defaults());
        Assert.assertEq(expected = ("北の廊下", MapDoc.defaults()#id), (doc#name, doc#id))

    @Test
    def testMapRowsPropsExitsFollowJson(): Unit \ Assert =
        // rows の形・置く物の数と拾い方・出口の中身・マスの仕掛け 1 行は JSON に追随する。
        // 仕掛けの on / once は書かなければ「踏む・一度きり」に倒れ、
        // 知らない on も「踏む」に倒れ(打ち間違えても遊びは止まらない)、
        // on:"enter" はマスを書かなくても部屋の入室行として引ける。
        let text = "{\"version\":1,"
            + " \"rows\":[\"####\",\"#.o#\",\"####\"],"
            + " \"props\":[{\"kind\":\"clock\",\"x\":1,\"y\":0},"
            + "            {\"kind\":\"desk\",\"x\":2,\"y\":1,\"take\":\"step\"}],"
            + " \"exits\":[{\"x\":1,\"y\":1,\"to\":\"hall9\",\"entryX\":3,\"entryY\":4}],"
            + " \"triggers\":[{\"x\":2,\"y\":1,\"says\":[\"あ\"],\"gives\":\"charm\"},"
            + "              {\"x\":2,\"y\":2,\"on\":\"ゆする\",\"says\":[\"い\"]},"
            + "              {\"on\":\"enter\",\"says\":[\"う\"]}]}";
        let doc = MapDoc.fromJson(text) |> Option.getWithDefault(MapDoc.defaults());
        let gate = MapDoc.exitAt({ x = 1, y = 1 }, doc);
        let spot = MapDoc.triggerAt("step", { x = 2, y = 1 }, doc);
        Assert.assertEq(
            expected = (3, 2, Some("desk"), Some("step"), Some("hall9"), Some((3, 4)),
                        Some(("charm", 1, true)), true, Some(1)),
            (MapDoc.rowCount(doc), List.length(doc#props),
             MapDoc.propAt({ x = 2, y = 1 }, doc) |> Option.map(p -> p#kind),
             MapDoc.propAt({ x = 2, y = 1 }, doc) |> Option.map(MapDoc.takeOf),
             gate |> Option.map(e -> e#toRoom),
             gate |> Option.map(e -> (e#entry#x, e#entry#y)),
             spot |> Option.map(t -> (t#gives, List.length(t#says), t#once)),
             not Option.isEmpty(MapDoc.triggerAt("step", { x = 2, y = 2 }, doc)),
             MapDoc.enterTriggerOf(doc) |> Option.map(t -> List.length(t#says))))

    @Test
    def testMapSoulIsOptionalAndCarriesLines(): Unit \ Assert =
        // 人魂は宣言しなければ居ない。宣言すればマスと言葉が読める。
        // 女の子の返し(reply)は書かなければ空 — 書いた部屋でだけ返す。
        let without = MapDoc.fromJson("{\"version\":1}")
            |> Option.getWithDefault(MapDoc.defaults());
        let with2 = MapDoc.fromJson("{\"version\":1, \"soul\":{\"x\":3,\"y\":4,"
                + " \"lines\":[\"あ\",\"い\"]}}")
            |> Option.getWithDefault(MapDoc.defaults());
        let replying = MapDoc.fromJson("{\"version\":1, \"soul\":{\"x\":3,\"y\":4,"
                + " \"lines\":[\"あ\"], \"reply\":[\"う\",\"え\",\"お\"]}}")
            |> Option.getWithDefault(MapDoc.defaults());
        Assert.assertEq(
            expected = (true, Some((3, 4)), Some(2), Some(0), Some(3)),
            (Option.isEmpty(without#soul),
             with2#soul |> Option.map(s -> (s#cell#x, s#cell#y)),
             with2#soul |> Option.map(s -> List.length(s#lines)),
             with2#soul |> Option.map(s -> List.length(s#reply)),
             replying#soul |> Option.map(s -> List.length(s#reply))))

    @Test
    def testMapKeysAndLocksFollowJson(): Unit \ Assert =
        // 探索の筋（鍵の name・出口と人魂の needs）は JSON に追随し、
        // 書かなければ空 = 錠なし・通せんぼなしに倒れる（fail-open）。
        let text = "{\"version\":1,"
            + " \"props\":[{\"kind\":\"key\",\"name\":\"stair\",\"x\":1,\"y\":1},"
            + "            {\"kind\":\"desk\",\"x\":2,\"y\":1}],"
            + " \"exits\":[{\"x\":3,\"y\":1,\"to\":\"hall9\",\"entryX\":0,\"entryY\":0,"
            + "             \"needs\":\"stair\"}],"
            + " \"soul\":{\"x\":4,\"y\":1, \"needs\":\"stair\"}}";
        let doc = MapDoc.fromJson(text) |> Option.getWithDefault(MapDoc.defaults());
        Assert.assertEq(
            expected = (Some("stair"), Some(""), Some("stair"), Some("stair")),
            (MapDoc.propAt({ x = 1, y = 1 }, doc) |> Option.map(p -> p#name),
             MapDoc.propAt({ x = 2, y = 1 }, doc) |> Option.map(p -> p#name),
             MapDoc.exitAt({ x = 3, y = 1 }, doc) |> Option.map(e -> e#needs),
             doc#soul |> Option.map(s -> s#needs)))

    // ══════════════════════════════════════════════════════
    // GameDoc(始まりの部屋と文言)
    // ══════════════════════════════════════════════════════

    @Test
    def testGameStartReadsRoomAndCell(): Unit \ Assert =
        // 始まりは「部屋の id」と「マス」の 2 つで決まる。片方だけ書いても他は既定のまま。
        let doc = GameDoc.fromJson("{\"version\":1, \"startRoom\":\"hall2\","
                + " \"start\":{\"x\":7,\"y\":3}}")
            |> Option.getWithDefault(GameDoc.defaults());
        Assert.assertEq(expected = ("hall2", (7, 3), GameDoc.defaults()#title),
            (doc#startRoom, (doc#start#x, doc#start#y), doc#title))

    @Test
    def testGameOpeningFollowsJson(): Unit \ Assert =
        // 女の子のひとりごとは行数が JSON に追随し、空配列を書けば「何も言わない」になる
        //（欄ごと無ければ既定の言葉のまま）。
        let doc = GameDoc.fromJson("{\"version\":1, \"opening\":[\"あ\",\"い\",\"う\"]}")
            |> Option.getWithDefault(GameDoc.defaults());
        let silent = GameDoc.fromJson("{\"version\":1, \"opening\":[]}")
            |> Option.getWithDefault(GameDoc.defaults());
        Assert.assertEq(expected = (3, 0, List.length(GameDoc.defaults()#opening)),
            (List.length(doc#opening), List.length(silent#opening),
             List.length((GameDoc.fromJson("{\"version\":1}")
                 |> Option.getWithDefault(GameDoc.defaults()))#opening)))

    // ══════════════════════════════════════════════════════
    // KindDoc(手触りの数値と、ツクールの数え方)
    // ══════════════════════════════════════════════════════

    @Test
    def testKindBrokenJsonFallsBackToDefaults(): Unit \ Assert =
        let doc = KindDoc.fromJson("{ broken") |> Option.getWithDefault(KindDoc.defaults());
        Assert.assertEq(expected = KindDoc.defaults()#moveSpeed, doc#moveSpeed)

    @Test
    def testKindOverridesOneField(): Unit \ Assert =
        let doc = KindDoc.fromJson("{\"version\":1, \"moveSpeed\": 6}")
            |> Option.getWithDefault(KindDoc.defaults());
        Assert.assertEq(expected = (6, KindDoc.defaults()#darkness),
            (doc#moveSpeed, doc#darkness))

    @Test
    def testMoveSpeedFollowsMakerFrames(): Unit \ Assert =
        // ツクールの規格そのもの: 標準(4)は 1 マス 8 フレーム、段が 1 上がると半分の時間。
        // 範囲外の段は近いほうへ寄せる。ここは調整用の数ではないので値を留める。
        let speed = s -> KindDoc.secondsPerTile({ moveSpeed = s | KindDoc.defaults() });
        Assert.assertEq(expected = (8.0 / 60.0, 4.0 / 60.0, 2.0 / 60.0),
            (speed(4), speed(5), speed(99)))

    // ══════════════════════════════════════════════════════
    // SfxTuneDoc(効果音のつまみ。音の中身でなく「中身に掛ける変換」)
    // ══════════════════════════════════════════════════════

    @Test
    def testSfxTuneBrokenJsonIsAllNeutral(): Unit \ Assert =
        // 壊れた JSON では全部素通し = 録音を測ったままの音が鳴る（勝手に化けない）。
        let table = SfxTuneDoc.fromJson("{ broken") |> Option.getWithDefault(Map.empty());
        let tune = SfxTuneDoc.tuneOf(table, "tick");
        Assert.assertEq(expected = (SfxTuneDoc.neutral()#volume, SfxTuneDoc.neutral()#pitch),
            (tune#volume, tune#pitch))

    @Test
    def testSfxTuneMasterIsReadAndFallsBack(): Unit \ Assert =
        // 全体の音量は音の名前ではないので、つまみの表には混ざらず master として読める。
        // 書いていなければ 1.0（素通し）。
        Assert.assertEq(expected = (0.4, 1.0),
            (SfxTuneDoc.masterOf("{\"version\":1, \"master\":0.4}"),
             SfxTuneDoc.masterOf("{\"version\":1}")))

    @Test
    def testSfxTuneReadsPerSoundAndFallsBack(): Unit \ Assert =
        // 書いた音のつまみだけが効き、書いていない音・書いていない欄は素通しのまま。
        // 音の名前はトップレベルの欄（Studio が音ごとにタブを出せる形）。
        let table = SfxTuneDoc.fromJson(
                "{\"version\":1, \"tick\":{\"pitch\":1.5,\"grain\":3}}")
            |> Option.getWithDefault(Map.empty());
        let tick = SfxTuneDoc.tuneOf(table, "tick");
        let other = SfxTuneDoc.tuneOf(table, "step1");
        Assert.assertEq(expected = (1.5, 3, SfxTuneDoc.neutral()#speed, SfxTuneDoc.neutral()#pitch),
            (tick#pitch, tick#grain, tick#speed, other#pitch))

    @Test
    def testSfxShapeFingerprintIgnoresVolume(): Unit \ Assert =
        // 音量は実行中に効くので、触っただけでは焼き直さない（指紋が変わらない）。
        // 高さのように音を作り替えるつまみは指紋が変わる = 焼き直しの合図になる。
        let base = TestWorlds.neutral();
        let louder = TestWorlds.withTune(base, "tick", tune -> { volume = 0.3 | tune });
        let higher = TestWorlds.withTune(base, "tick", tune -> { pitch = 1.4 | tune });
        Assert.assertEq(expected = (true, false),
            (World.sfxShapeFingerprint(base) == World.sfxShapeFingerprint(louder),
             World.sfxShapeFingerprint(base) == World.sfxShapeFingerprint(higher)))

    // ══════════════════════════════════════════════════════
    // FloorDoc（床板の質感。フィールドの Or 読みは同型なので書かず、詰めだけ見る）
    // ══════════════════════════════════════════════════════

    @Test
    def testFloorClampsOutOfRangeValues(): Unit \ Assert =
        // 濃さは 0〜1、板の幅はマスまで、長さは 8px 以上。外れた値は詰める
        // （床が消える・点線になる、という「絵にならない」状態を Doc から作れない）。
        let doc = FloorDoc.fromJson("{\"version\":1, \"plankWidth\": 999.0,"
                + " \"plankMin\": 0.0, \"seam\": -1.0, \"grainDark\": 5.0}")
            |> Option.getWithDefault(FloorDoc.defaults());
        Assert.assertEq(
            expected = (World.tileSize(), 8.0, 0.0, 1.0),
            (doc#plankWidth, doc#plankMin, doc#seam, doc#grainDark))

    // ══════════════════════════════════════════════════════
    // ThemeDoc resolver（ドット絵と terrain の @参照が使う派生色）
    // ══════════════════════════════════════════════════════

    @Test
    def testThemeResolverDerivesPitRimFromFloor(): Unit \ Assert =
        // 穴のふちは「割れた床板の断面」なので、床板の色から明るく導く
        // (導出できる値は Doc に置かない)。明るさの係数は手で調整する数なので写経しない —
        // 見るのは「床板より明るい」「床板を変えたら追随する」の 2 点。
        let d = ThemeDoc.defaults();
        let rim = ThemeDoc.resolver(d, "pitRim");
        let brighter = rim#r > d#floor#r and rim#g > d#floor#g and rim#b > d#floor#b;
        let greenFloor = ThemeDoc.resolver({ floor = { r = 0.0f32, g = 0.5f32, b = 0.0f32 } | d },
            "pitRim");
        Assert.assertEq(expected = (true, true), (brighter, greenFloor#g > greenFloor#r))

    // ══════════════════════════════════════════════════════
    // Sprites（ドット絵の束読み。ファイルをまたいで 1 つの Doc に畳めているか）
    // ══════════════════════════════════════════════════════

    @Test
    def testSpritesMergesEveryFile(): Unit \ {Assert, IO} =
        // paths() の各ファイルから 1 体ずつ、同じ Doc に揃うこと（並びと同じ順に
        // hall / classroom / musicroom / chemroom / library / items / chars）。
        // 揃っていないとその絵が黙って描かれなくなる（fail-open なので落ちずに消える）。
        // 個々の絵の中身は golden と目視の仕事なので見ない。
        let doc = run { Sprites.load() } with Fs.FileRead.runWithIO;
        let want = "door" :: "tank" :: "piano" :: "flask" :: "bookshelf" :: "torch" :: "girl" :: Nil;
        Assert.assertEq(expected = (List.length(Sprites.paths()), Nil),
            (List.length(want), want |> List.filter(n -> not Map.memberOf(n, doc#sprites))))
}
