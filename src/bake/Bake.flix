// Bake — ゲーム画面を画面なしで PNG に焼く（golden 比較用と、アトリエ候補のプレビュー用）。
// 実行: flix run --entrypoint Bake.all
//         → gallery/title・walk・fallen・clock・classroom・chem・soul.png
//       flix run --entrypoint Bake.atelier → debug/atelier/*.png（golden の外）
// 場面の作り方は 2 通りを使い分ける:
//   - 女の子の動き（歩く・穴に落ちる）は World の規則（step / stepOnce）で作る
//     — 実機と同じ経路を通った絵になる。
//   - 立ち位置そのものは間取りから導く（穴のマスを探して隣に立つ・掛け物の下に立つ）
//     — 間取りを編集しても bake の脚本を書き直さずに済む。
mod Bake {
    import java.io.File

    pub def design(): Vec2.Vec2 = { x = World.width(), y = World.height() }

    pub def ttf(): String = "assets/g_comickoin_freeB.ttf"

    def girlTtf(): String = "assets/YuseiMagic-Regular.ttf"

    pub def cfgOf(outDir: String, atlas: FontAtlas, bg: Color): Bakery.BakeConfig =
        { design = design(), scale = 3, background = bg,
          texturePath = Map.empty(), fontTtf = ttf(), fontAtlas = atlas,
          outDir = outDir, frameW = 960, frameH = 720, gifDelayMs = 66, gifFps = 15 }

    // ── フォント（実機と同じ名前で組む） ──
    //
    // 実機は project.json の fonts[] を名前で焼き、View は Fonts の enum 経由で引く。
    // headless の焼きも**同じ名前**で組まないと、女の子の言葉だけ既定フォント（毛筆）で
    // 焼かれて実機と食い違う。名前の綴りは Fonts が持っているのでここには書かない。

    /// 女の子の字 1 本ぶん（テクスチャ名 → TTF とメトリクス）。SoftRaster はグリフを
    /// テクスチャ名で引き分けるので、鍵は実機と同じ "font_<name>" にする。
    pub def girlFont(): (String, SoftRaster.FontEntry) \ IO =
        let atlas = HeadlessFont.buildAtlas(Fonts.nameOf(Fonts.Font.Girl), girlTtf());
        (atlas#textureName, { ttf = girlTtf(), atlas = atlas })

    /// 実機と同じ「名前 → フォント」の引き。宣言していない名前は既定フォント。
    pub def fontsOf(base: FontAtlas, girl: FontAtlas): String -> FontAtlas =
        name -> if (name == Fonts.nameOf(Fonts.Font.Girl)) girl else base

    pub def loadWorld(): World.World \ IO =
        run { World.initial(Controls.loadDocs()) } with Fs.FileRead.runWithIO

    // ── 決定的な場面（golden） ──

    pub def all(): Unit \ IO =
        discard allShots()

    /// Bake.all の中身。焼けた PNG のパス列を返す — 走行中のゲームへの POST /bake
    /// （Main の App.onBakeRequest）もこれを呼ぶ。プレイ状態には触れず Docs から組み立てる。
    pub def allShots(): List[String] \ IO =
        discard (new File("gallery")).mkdirs();
        // 音も絵と同じ入口で焼く（記述 assets/kaidan.sfx.json → assets/sfx/*.wav）。
        SfxBake.all();
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let (girlTex, girlEntry) = girlFont();
        let fonts = Map#{ girlTex => girlEntry };
        let w0 = loadWorld();
        // ドット絵のアトラスを PNG に落として、焼きでも実機と同じ絵を貼れるようにする。
        let images = atlasImages(w0);
        let cfg = { texturePath = Bakery.imagePngs("debug", images)
                    | cfgOf("gallery", atlas, w0#theme#dark) };
        let texInfo = Bakery.imageTextureInfo(images);
        let ctx = App.viewCtxOfFonts(atlas, fontsOf(atlas, girlEntry#atlas), design());
        // 表紙: 手燭ひとつの廊下に、題と一行。
        let title = shoot(cfg, fonts, texInfo, ctx, w0, "title");
        // 目覚め: 決定を押した直後は、まだ廊下に倒れたまま。
        let woken = World.step(None, 0.4, World.confirm(w0));
        let wake = shoot(cfg, fonts, texInfo, ctx, woken, "wake");
        // 女の子のひとりごと: 倒れている → しゃがむ → 首を振る、を終えてから言う。
        let opened = settle(World.confirm(w0));
        let opening = shoot(cfg, fonts, texInfo, ctx, opened, "opening");
        // 歩き: ひとりごとを聞き終えてから、出発点から廊下を歩く
        //（規則で歩くので、足を上げたコマの途中で写る）。
        let playing = dismiss(opened);
        let walking = playing |> go(Dir4.Down) |> go(Dir4.Right) |> go(Dir4.Right)
            |> go(Dir4.Right);
        let walk = shoot(cfg, fonts, texInfo, ctx, walking, "walk");
        // 明かりが無いまま出口を押した拍: 先へ行けず「あかりを さがそう」と言う
        // （廊下の東端まで歩いて、閉じた先へ足を出す）。
        let needLight = shoot(cfg, fonts, texInfo, ctx,
            settle(goTimes(18, Dir4.Right, playing)), "needlight");
        // 懐中電灯を拾った拍: 喜びのひとりごとが出ている（まだ明かりは点いていない）。
        // settle が 2 度要る: 1 度目の拍で拾って言葉が開き、字が出るのは次の拍から。
        let holding = playing |> go(Dir4.Down) |> go(Dir4.Down) |> go(Dir4.Right)
            |> settle |> settle;
        let found = shoot(cfg, fonts, texInfo, ctx, holding, "found");
        // 明かりが点いたあと: 言い終えてひと呼吸おくとスイッチが入る。
        let torch = shoot(cfg, fonts, texInfo, ctx, settle(dismiss(holding)), "torch");
        // 落ちている鍵: 拾う前の教室の隅（きらめきは elapsed から決まるので毎回同じ画になる）。
        let keyShot = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom", { x = 16, y = 10 }, Dir4.Right, playing), "key");
        // 鍵を回す: 化学室の閉まった扉を、かぎを持って押した拍（自分で開けたことが伝わる）。
        let atDoor = inRoomAt("hall5", { x = 4, y = 3 }, Dir4.Up,
            { held = Set#{"chemKey"} | playing });
        let unlock = shoot(cfg, fonts, texInfo, ctx,
            settle(World.stepOnce(Dir4.Up, atDoor)), "unlock");
        // 階段の前: 二階へ上がる階段を見上げる位置に立つ（鍵を持たないうちは人魂がふさぐ）。
        let stairs = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("hall3", { x = 12, y = 6 }, Dir4.Up, playing), "stairs");
        // 二階のろうか: 下り階段を見下ろす位置（上りと下りで絵が違う）。
        let upstairs = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("hall4", { x = 10, y = 9 }, Dir4.Down, playing), "upstairs");
        // 落下: 踏みはずした画面（いまの間取りに穴は無いので、場面だけ直に組む）。
        let fallen = shoot(cfg, fonts, texInfo, ctx,
            { phase = World.Phase.Fallen, walking = false | playing }, "fallen");
        // 壁の時計: 掛け物のいちばん多い部屋で、振り子時計を見上げる位置に立つ。
        let clock = shoot(cfg, fonts, texInfo, ctx, atClock(playing), "clock");
        // 教室: 人魂の居る部屋を、黒板と机が見渡せる位置から。
        let classroom = shoot(cfg, fonts, texInfo, ctx, inSoulRoom(playing, 0, 3, Dir4.Up), "classroom");
        // 水槽を覗き込む: 棚の 1 マス手前に立って水槽を向くと、ガラスに顔がうっすら映る。
        let mirror = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom", { x = 8, y = 12 }, Dir4.Down, playing), "tank");
        // 水槽から 1 マス下がる: 顔は水槽の上を越えて、足もとだけがガラスに入る。
        let mirrorFeet = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom", { x = 8, y = 11 }, Dir4.Down, playing), "tankfeet");
        // 水槽を通り過ぎる: 1 マス横にずれると、映り込みもガラスの縁で切れて端に寄る
        // （向きを問わず映るので、横を歩くだけでも映る）。
        let mirrorPass = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom", { x = 9, y = 12 }, Dir4.Right, playing), "tankpass");
        // 二階の教室: 黒板の板書と、ランドセルの棚（上の水槽）が見渡せる位置から。
        let classroom2 = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom2", { x = 9, y = 11 }, Dir4.Up, playing), "classroom2");
        // 音楽室: グランドピアノを正面から見上げる（作曲家の肖像画も画に入る）。
        let music = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("musicroom", { x = 13, y = 11 }, Dir4.Up, playing), "music");
        // 化学室: 画面に収まらない部屋。実験台の列の真ん中に立ち、カメラが追った画。
        let chem = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("chemroom", { x = 20, y = 12 }, Dir4.Up, playing), "chem");
        // 化学室の奥: 薬品棚と人体模型が並ぶ角（カメラが端で止まることの確認も兼ねる）。
        let chemBack = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("chemroom", { x = 35, y = 4 }, Dir4.Up, playing), "chem2");
        // 三階の教室: 机が 4 列 3 行そろった組を、黒板と棚が見渡せる位置から。
        let classroom3 = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom3", { x = 9, y = 11 }, Dir4.Up, playing), "classroom3");
        // 三階のもう一つの教室: 机の少ない組（前の 1 列が空いている）。
        let classroom4 = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("classroom4", { x = 9, y = 12 }, Dir4.Up, playing), "classroom4");
        // 図書室: 化学室と同じく画面に収まらない部屋。閲覧机の列に立ち、カメラが追った画。
        let library = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("library", { x = 19, y = 12 }, Dir4.Up, playing), "library");
        // 図書室の書架: 本棚の島のあいだの通路（棚の胴で止まることの確認も兼ねる）。
        let libraryStacks = shoot(cfg, fonts, texInfo, ctx,
            inRoomAt("library", { x = 6, y = 10 }, Dir4.Up, playing), "library2");
        // 人魂の言葉: 真横に立って話しかけ、言葉を出し切ったところ。
        let facingSoul = inSoulRoom(playing, -1, 0, Dir4.Right);
        let heard = settle(World.confirm(facingSoul));
        let soul = shoot(cfg, fonts, texInfo, ctx, heard, "soul");
        // 女の子の返し: 人魂の言葉を送り切った拍に出る（はじめて聞いたときだけ）。
        let reply = shoot(cfg, fonts, texInfo, ctx, settle(World.confirm(heard)), "reply");
        title :: wake :: opening :: walk :: needLight :: found :: torch :: keyShot :: unlock
            :: stairs
            :: fallen :: clock
            :: upstairs :: classroom :: classroom2 :: music :: chem :: chemBack
            :: classroom3 :: classroom4 :: library :: libraryStacks :: mirror :: mirrorFeet :: mirrorPass
            :: soul :: reply :: Nil

    /// 人魂の居る部屋へ移り、人魂から (dx, dy) ずれたマスに立って facing を向く。
    /// 人魂の居る部屋が無ければそのまま（fail-open）。
    def inSoulRoom(playing: World.World, dx: Int32, dy: Int32,
                   facing: Dir4.Dir4): World.World =
        match List.find(room -> not Option.isEmpty(room#soul), playing#rooms) {
            case None       => playing
            case Some(room) => {
                let entered = { map = room, soul = World.soulOf(room, playing#kind, playing#held) | playing };
                match room#soul {
                    case None    => entered
                    case Some(s) =>
                        standAt({ x = s#cell#x + dx, y = s#cell#y + dy }, facing, entered)
                }
            }
        }

    /// 言葉を出し切った状態にする（文字送りを使い切る）。
    def settle(w: World.World): World.World =
        World.step(None, 20.0, w)

    /// 出ている言葉を最後まで送って閉じる（歩く場面の脚本は、ひとりごとを聞き終えてから始める）。
    def dismiss(w: World.World): World.World =
        if (World.talking(w)) dismiss(World.confirm(settle(w))) else w

    /// n マスぶん同じ向きへ歩く（端まで歩く脚本を 1 行で書くため）。
    def goTimes(n: Int32, direction: Dir4.Dir4, w: World.World): World.World =
        List.range(0, n) |> List.foldLeft((acc, _) -> go(direction, acc), w)

    /// 1 マスぶん歩く（歩みの規則を通す。1 マス渡り切る時間ちょうどを渡すので、
    /// 押しっぱなしと同じように次の一歩を踏み出した途中で止まる）。
    def go(direction: Dir4.Dir4, w: World.World): World.World =
        World.step(Some(direction), World.secondsPerTile(w), w)

    /// 部屋 id へ移り、cell に立って facing を向いた状態。
    /// 部屋が無ければそのまま（fail-open）— 部屋を消しても bake は止まらない。
    def inRoomAt(id: String, cell: Grid.Cell, facing: Dir4.Dir4,
                 playing: World.World): World.World =
        match Rooms.byId(playing#rooms, id) {
            case None       => playing
            case Some(room) =>
                standAt(cell, facing,
                    { map = room, soul = World.soulOf(room, playing#kind, playing#held) | playing })
        }

    /// 掛け物がいちばん多い部屋へ移り、振り子時計の真下に立って見上げた状態。
    /// 「いちばん飾ってある部屋」を Doc から選ぶので、部屋を足しても脚本は書き直さない。
    /// 時計が無ければそのまま（fail-open）。
    def atClock(playing: World.World): World.World =
        let decorated = playing#rooms
            |> List.filter(room -> List.exists(p -> p#kind == "clock", room#props))
            |> List.sortBy(room -> 0 - List.length(room#props));
        match List.head(decorated) {
            case None       => playing
            case Some(room) => {
                let inRoom = { map = room | playing };
                match List.find(p -> p#kind == "clock", room#props) {
                    case None    => inRoom
                    case Some(p) => standAt(below(p#cell, inRoom), Dir4.Up, inRoom)
                }
            }
        }

    /// cell から下へ、床板になるまで下がったマス（掛け物は板壁に掛かっているので、
    /// 見上げて立てるのはその下の床）。真下に寄りすぎると頭が掛け物を隠すので、
    /// 2 マスぶんは離れたところから探す。
    def below(cell: Grid.Cell, w: World.World): Grid.Cell =
        let candidates = List.range(2, 6) |> List.map(d -> { x = cell#x, y = cell#y + d });
        candidates |> List.find(c -> World.walkable(c, w)) |> Option.getWithDefault(cell)

    /// そのマスに止まって立たせる（渡っている途中の状態を残さない）。
    def standAt(cell: Grid.Cell, facing: Dir4.Dir4, w: World.World): World.World =
        if (World.walkable(cell, w))
            { girl = cell, prev = cell, moveT = 1.0, facing = facing, walking = false | w }
        else w

    /// 1 場面を PNG に焼き、焼けたファイルパスを返す。
    /// fonts は既定フォント以外の本（テクスチャ名で引く）— 女の子の言葉がこれで実機と同じ字になる。
    /// ドット絵のアトラス 1 枚ぶんの記述（焼きは PNG からしか絵を読めないので、
    /// 実機が GPU へ上げているのと同じ画素をファイルに落として texturePath に渡す）。
    /// 焼きが貼るテクスチャ一式: ドット絵のアトラスと、手燭の見える範囲の 2 枚。
    /// 見える範囲は実機が読む assets/glow_*.png と**同じ画素の式**（Glow）でその場に作る
    /// — 焼き直し忘れで gallery と実機の見え方が食い違わない。
    pub def atlasImages(w: World.World): List[Glow.Image] =
        { name = World.atlasName(), side = w#pxAtlas#side,
          pixelAt = (x, y) -> PxSpriteAtlas.pixelAt(w#pxAtlas, x, y) } :: Glow.images()

    def shoot(cfg: Bakery.BakeConfig, fonts: Map[String, SoftRaster.FontEntry],
              texInfo: String -> Option[GameEngine.TextureInfo],
              ctx: App.ViewCtx, w: World.World, name: String): String \ IO =
        let items = View.frame(ctx, w);
        let (drawables, polygons) = Render.drawWith(texInfo, items);
        Bakery.renderPngFonts(cfg, fonts, drawables, polygons, name);
        let path = "${cfg#outDir}/${name}.png";
        println("baked: ${path}");
        path

    /// 場面ごとの描画部品の数を数えて出す（速さの目安。debug 用の入口）。
    /// 矩形の数がそのまま 1 秒あたりのコマ数に効くので、重い場面を見つけるのに使う。
    pub def stats(): Unit \ IO =
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let (_, girlEntry) = girlFont();
        let ctx = App.viewCtxOfFonts(atlas, fontsOf(atlas, girlEntry#atlas), design());
        let w0 = loadWorld();
        let playing = dismiss(settle(World.confirm(w0)));
        let scenes =
               ("hall1", playing)
            :: ("classroom", inSoulRoom(playing, 0, 3, Dir4.Up))
            :: ("classroom2", inRoomAt("classroom2", { x = 9, y = 11 }, Dir4.Up, playing))
            :: ("musicroom", inRoomAt("musicroom", { x = 13, y = 11 }, Dir4.Up, playing))
            :: ("chemroom", inRoomAt("chemroom", { x = 20, y = 12 }, Dir4.Up, playing))
            :: Nil;
        scenes |> List.forEach(entry -> {
            let (name, w) = entry;
            println("${name}: ${List.length(View.frame(ctx, w))} items")
        })

    // ── 調整中の画（golden の外） ──

    /// 音楽室の入りぎわの独白（triggers の検証用）。**廊下から扉を踏んで入室させる** —
    /// on:"enter" は部屋に入った拍に起きるので、部屋へ直に置いたのでは起きない。
    /// 「だれも いない」の言葉が出切った拍を debug/ に焼く（golden を汚さない）。
    pub def musicHush(): Unit \ IO =
        discard (new File("debug")).mkdirs();
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let (girlTex, girlEntry) = girlFont();
        let fonts = Map#{ girlTex => girlEntry };
        let w0 = loadWorld();
        let images = atlasImages(w0);
        let cfg = { texturePath = Bakery.imagePngs("debug", images)
                    | cfgOf("debug", atlas, w0#theme#dark) };
        let texInfo = Bakery.imageTextureInfo(images);
        let ctx = App.viewCtxOfFonts(atlas, fontsOf(atlas, girlEntry#atlas), design());
        let playing = dismiss(settle(World.confirm(w0)));
        // 音楽室行きの扉の 1 マス手前に立ち、扉を踏んで渡り切る = 入室の拍。
        let atDoor = inRoomAt("hall4", { x = 5, y = 11 }, Dir4.Down, playing);
        discard shoot(cfg, fonts, texInfo, ctx,
            settle(settle(go(Dir4.Down, atDoor))), "music-hush")

    // ── アトリエ（候補スプライト・候補テーマのプレビュー。golden の外） ──

    /// atelier/*.sprite.json（候補）と assets/*.sprite.json（現行 → <名前>.current）を
    /// 実機と同じ描画経路（PxSprite.draw + ThemeDoc.resolver）でコンタクトシートに焼く。
    /// atelier/*.theme.json（候補）は代表場面（表紙）で焼く。
    /// 前回の焼き残し（古い候補の PNG）は先に消す。読めない・種類の違う JSON は黙って飛ばす（fail-open）。
    pub def atelier(): Unit \ IO =
        discard (new File("debug/atelier")).mkdirs();
        // 前回の焼き残しを消す（候補を消したのに絵が残ると紛らわしい）。
        jsonsIn("debug/atelier", ".png") |> List.forEach(f ->
            discard (new File("debug/atelier/${f}")).delete());
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let theme = run { ThemeDoc.load(ThemeDoc.path()) } with Fs.FileRead.runWithIO;
        let cfg = cfgOf("debug/atelier", atlas, theme#dark);
        // 候補の絵に女の子の言葉は出ないので、ここは既定フォント 1 本でよい。
        let ctx = App.viewCtxOf(atlas, design());
        // スプライト: 候補 + 現行。
        let jobs = List.append(
            jsonsIn("atelier", ".sprite.json") |> List.map(f -> ("atelier/${f}", stripJson(f))),
            jsonsIn("assets", ".sprite.json") |> List.map(f -> ("assets/${f}", "${stripJson(f)}.current")));
        jobs |> List.forEach(job -> {
            let (path, out) = job;
            let doc = run { PxSpriteDoc.load(path) } with Fs.FileRead.runWithIO;
            if (Map.isEmpty(doc#sprites)) ()
            else spriteSheet(cfg, doc, theme, out)
        });
        // テーマ: 候補を代表場面（表紙）で焼く（現行は Bake.all の title が兼ねる）。
        jsonsIn("atelier", ".theme.json") |> List.forEach(f -> {
            let text = run { Fs.ReadFile.read("atelier/${f}") } with Fs.ReadFile.runWithFileRead
                with Fs.FileRead.runWithIO;
            match (text |> Result.toOption |> Option.flatMap(ThemeDoc.fromJson)) {
                case None => ()
                case Some(cand) => {
                    let w = World.withTheme(cand, loadWorld());
                    let images = atlasImages(w);
                    let candCfg = { background = cand#dark,
                                    texturePath = Bakery.imagePngs("debug/atelier", images)
                                    | cfg };
                    discard shoot(candCfg, Map.empty(), Bakery.imageTextureInfo(images),
                        ctx, w, stripJson(f))
                }
            }
        })

    /// 1 Doc の全スプライト×全コマを 1 枚に並べる。
    /// 升目は 24×32 のコマ（ツクール規格）が余白ぶん入る大きさ。
    def spriteSheet(cfg: Bakery.BakeConfig, doc: PxSpriteDoc.Doc, theme: ThemeDoc.Doc,
                    out: String): Unit \ IO =
        let s = 1;
        let cellW = 30.0;
        let cellH = 40.0;
        let items = Map.toList(doc#sprites) |> List.zipWithIndex |> List.flatMap(entry -> {
            let (rowIdx, sp) = entry;
            let (name, sprite) = sp;
            let perRow = 10;
            let y0 = 10.0 + Int32.toFloat64(rowIdx) * cellH;
            Map.toList(sprite#frames) |> List.zipWithIndex |> List.flatMap(frEntry -> {
                let (frameIdx, fr) = frEntry;
                let (frameLabel, _) = fr;
                // コマが多い絵は折り返す — 1 行に並べきると画面の外へ出て見えなくなる。
                let x0 = 10.0 + Int32.toFloat64(Int32.modulo(frameIdx, perRow)) * cellW;
                let yy = y0 + Int32.toFloat64(frameIdx / perRow) * cellH;
                PxSprite.draw(doc, name, frameLabel, { x = x0, y = yy },
                    false, s, key -> ThemeDoc.resolver(theme, key), 10)
            })
        });
        let (drawables, polygons) = Render.draw(items);
        Bakery.renderPng(cfg, drawables, polygons, out);
        println("baked: ${cfg#outDir}/${out}.png")

    // ── 候補フォントの見本（採用前の選定用。golden の外） ──

    /// atelier/fonts/*.ttf（候補。無ければ現行だけ）と現行の 2 本を、女の子の言葉の見本で
    /// 1 枚ずつ焼く。1 枚 = 1 フォントなので、字体そのものを並べて選べる。
    /// 候補フォントは atelier/fonts/ に置く（assets/ には採用したときだけ移す）。
    pub def fontCandidates(): Unit \ IO =
        discard (new File("debug/fonts")).mkdirs();
        let theme = run { ThemeDoc.load(ThemeDoc.path()) } with Fs.FileRead.runWithIO;
        let current = (ttf(), "0-current-voice") :: (girlTtf(), "0-current-girl") :: Nil;
        let cands = List.append(current,
            jsonsIn("atelier/fonts", ".ttf") |> List.map(f -> ("atelier/fonts/${f}", stripSuffix(".ttf", f))));
        cands |> List.forEach(c -> {
            let (path, name) = c;
            let atlas = HeadlessFont.buildUiAtlas(path, path);
            // 字形は fontTtf 側で決まる（cfgOf は現行フォント固定なので候補で上書きする）。
            let cfg = { fontTtf = path | cfgOf("debug/fonts", atlas, theme#dark) };
            let (drawables, polygons) = Render.draw(fontSample(atlas, theme, name));
            Bakery.renderPng(cfg, drawables, polygons, name);
            println("baked: debug/fonts/${name}.png")
        })

    /// 見本 1 枚の中身。女の子の言葉を 3 つの大きさで並べ、下に人魂の赤字を 1 行添える。
    def fontSample(atlas: FontAtlas, theme: ThemeDoc.Doc, name: String): List[Render.PlacedItem] =
        let paper = theme#paper;
        let line = (text, size, y, color) ->
            TextDraw.centered({ text = text, atlas = atlas, size = size, color = color,
                                z = 10, centerX = World.width() / 2.0, y = y });
        line(name, 8.0, 14.0, ThemeDoc.darken(paper, 0.45))
            :: line("どうして わたし ここに いるんだろう", 12.0, 44.0, paper)
            :: line("かえりみちが わからない", 14.0, 74.0, paper)
            :: line("……しゃべった", 16.0, 106.0, paper)
            :: line("「あっ」", 20.0, 140.0, paper)
            :: line("……まだ、しゅうぎょうの かねが ならない", 12.0, 180.0, theme#blood)
            :: Nil

    // ── 小物 ──

    def jsonsIn(dir: String, suffix: String): List[String] \ IO =
        let entries = (new File(dir)).list();
        if (Object.isNull(entries)) Nil
        else Array.toList(entries)
            |> List.filter(f -> String.endsWith(suffix = suffix, f))
            |> List.sort

    def stripJson(f: String): String =
        stripSuffix(".json", f)

    def stripSuffix(suffix: String, f: String): String =
        if (String.endsWith(suffix = suffix, f))
            String.dropRight(String.length(suffix), f)
        else f
}
