// View — World から「(置き場所, 見せたい物) のリスト」への投影（純粋）。
// 場面は夜の廊下: 木目の床板、その上に板壁と床のぬけた穴、壁の掛け物（振り子時計・黒板）、
// 歩く女の子、手燭の明かりと闇の幕、いちばん上に表紙と落下の文字。
// 床板と板壁の筋は保存も乱数の種も持たない（マスの座標から Hash01 で決まる）。
// 板壁と穴の角の変化形は Terrain（デュアルグリッド）が自動生成し、View は幾何を書かない。
mod View {

    // ── z 層（床 1..3 / 穴と板壁 4..9 / 壁の筋と掛け物 10..11 / 女の子 12..27 /
    //          闇と明かり 30..32 / 幕と文字 40..） ──

    def zDark(): Int32 = 0
    def zFloor(): Int32 = 1
    def zGrain(): Int32 = 2
    def zSeam(): Int32 = 3
    def zWallGrain(): Int32 = 10
    def zProp(): Int32 = 11
    def zGirlBand(): Int32 = 12
    def zVeil(): Int32 = 30
    def zTorch(): Int32 = 31
    def zSoulGlow(): Int32 = 33
    def zSoul(): Int32 = 35
    def zTalkVeil(): Int32 = 36
    def zTalkText(): Int32 = 37
    def zOverlayVeil(): Int32 = 40
    def zOverlayText(): Int32 = 42
    def zCurtain(): Int32 = 45

    /// ドット絵の1文字を何pxで描くか。24×32格子を1対1で描く。
    def px(): Int32 = 1

    /// 主人公のコマ寸法（RPGツクール2000標準の24×32）。
    def frameW(): Float64 = 24.0
    def frameH(): Float64 = 32.0

    pub def frame(ctx: App.ViewCtx, w: World.World): List[Render.PlacedItem] =
        List.flatten(
               darkness(w#theme)
            :: floor(w)
            :: terrain(w)
            :: floorDither(w)
            :: wallGrain(w)
            :: props(w)
            :: girl(w)
            :: veil(w)
            :: soul(w)
            :: talk(ctx, w)
            :: overlay(ctx#atlas, w)
            :: flashVeil(w)
            :: curtain(w)
            :: Nil)

    /// 白い瞬き（イベントシーンの flash）。残り秒に比例して明るさが引いていく。
    /// 遊びの間 flash は 0 のままなので、何も描かず画は 1px も変わらない。
    def flashVeil(w: World.World): List[Render.PlacedItem] =
        if (w#flash <= 0.0) Nil
        else
            { at = { x = 0.0, y = 0.0 },
              item = Render.box({ x = World.width(), y = World.height() }, w#theme#paper,
                                zCurtain() - 1)
                  |> Render.fade(Float64.truncateToFloat32(
                      clamp01(w#flash * 4.0) * 0.85)) } :: Nil

    /// イベントシーン（Cutscene の fade）の暗転の幕。すべての上に掛かる。
    /// 遊びの間 curtain は 0 のままなので、何も描かず画は 1px も変わらない。
    def curtain(w: World.World): List[Render.PlacedItem] =
        if (w#curtain <= 0.0) Nil
        else
            { at = { x = 0.0, y = 0.0 },
              item = Render.box({ x = World.width(), y = World.height() }, w#theme#dark,
                                zCurtain())
                  |> Render.fade(Float64.truncateToFloat32(clamp01(w#curtain))) } :: Nil

    // ── 盤の位置合わせ（小さな間取りでも画面の真ん中に来る） ──

    /// 盤の左上の画面座標。画面に収まる部屋は真ん中に置き、収まらない部屋は
    /// 主人公を画面の中心に置いて追いかける（端では止めて、盤の外の闇を見せない）。
    /// 追うのは軸ごとに決める — 横に長い部屋では横だけ動き、縦は真ん中のままになる。
    /// 位置は 1px の升目に載せる（半端な位置だとドット絵の輪郭がにじむ）。
    /// pub なのは座標定規の焼き（CutsceneBake.grid）が盤と同じ位置合わせで数字を重ねるため。
    pub def boardOrigin(w: World.World): Vec2.Vec2 =
        let t = World.tileSize();
        let boardW = Int32.toFloat64(MapDoc.cols(w#map)) * t;
        let boardH = Int32.toFloat64(MapDoc.rowCount(w#map)) * t;
        let focus = focusCenter(w);
        let jolt = quakeOffset(w);
        { x = Float64.round(axisOrigin(World.width(), boardW, focus#x)) + jolt#x,
          y = Float64.round(axisOrigin(World.height(), boardH, focus#y)) + jolt#y }

    /// 画面の揺れ（イベントシーンの shake）。残り秒があるあいだ、盤ごと小さく震わせる。
    /// 揺れは経過時間のハッシュから引くので乱数を持たず、焼けば毎回同じ（golden が効く）。
    /// 遊びの間 quake は 0 のままなので、盤は 1px も動かない。
    def quakeOffset(w: World.World): Vec2.Vec2 =
        if (w#quake <= 0.0) { x = 0.0, y = 0.0 }
        else {
            let power = 2.0 * Float64.min(1.0, w#quake * 2.0);
            let beat = Float64.tryToInt32(Float64.floor(w#elapsed * 30.0))
                |> Option.getWithDefault(0);
            { x = Float64.round((Hash01.at(beat, 41) - 0.5) * 2.0 * power),
              y = Float64.round((Hash01.at(beat, 43) - 0.5) * 2.0 * power) }
        }

    /// カメラが見つめる点（盤の中の座標）。イベントシーンが注視点（gaze）を差していれば
    /// そこを、差していなければ従来どおり主人公を見つめる — gaze が無い限り画は 1px も変わらない。
    def focusCenter(w: World.World): Vec2.Vec2 =
        match w#gaze {
            case Some(p) => p
            case None    => World.girlBoardCenter(w)
        }

    /// 1 軸ぶんの盤の置き場所。screen = 画面の幅、board = 盤の幅、at = 主人公の位置（盤の中）。
    def axisOrigin(screen: Float64, board: Float64, at: Float64): Float64 =
        if (board <= screen) (screen - board) / 2.0
        else Float64.max(screen - board, Float64.min(0.0, screen / 2.0 - at))

    /// 重なり順の帯。行ごとに 1 段ずつ z を刻むが、闇の幕（zVeil）の手前で刻みを止める。
    /// 行数がそのまま段数だと、行の多い部屋（化学室は 20 行）で一番手前の行が幕を越え、
    /// そこに立った女の子や物だけ幕の上に出て明るく見えてしまう。
    /// 刻みを止めても盤の上端〜下端の対応は変えないので、奥行きの順序は保たれる
    /// （足りない段は近い行どうしが同じ数を共有する）。
    def depthBand(w: World.World): Depth.Band =
        let t = World.tileSize();
        let rows = MapDoc.rowCount(w#map);
        let steps = Int32.min(Int32.max(1, rows), zVeil() - zGirlBand() - 2);
        { back = zGirlBand(), front = zGirlBand() + steps,
          top = boardOrigin(w)#y,
          bottom = boardOrigin(w)#y + Int32.toFloat64(Int32.max(1, rows)) * t }

    /// cell の中心の画面座標（盤の位置合わせ込み）。
    def cellCenter(w: World.World, cell: Grid.Cell): Vec2.Vec2 =
        let origin = boardOrigin(w);
        let center = Grid.cellCenterOf(World.tileSize(), cell);
        { x = origin#x + center#x, y = origin#y + center#y }

    /// cell の左上の画面座標（盤の位置合わせ込み）。
    def cellTopLeft(w: World.World, cell: Grid.Cell): Vec2.Vec2 =
        let t = World.tileSize();
        let center = cellCenter(w, cell);
        { x = center#x - t / 2.0, y = center#y - t / 2.0 }

    // ── 闇（盤の外・穴の底に透けて見える地）と床板 ──

    def darkness(theme: ThemeDoc.Doc): List[Render.PlacedItem] =
        { at = { x = 0.0, y = 0.0 },
          item = Render.box({ x = World.width(), y = World.height() }, theme#dark, zDark()) } :: Nil

    /// 床板を敷く。板壁のマスには敷かない（板壁の角が丸く欠けたところは闇が覗く）。
    /// 穴のマスにも敷く — 穴の縁が丸く欠けたところに床板が見えていないと、
    /// 板が割れて落ちた穴に見えない。
    def floor(w: World.World): List[Render.PlacedItem] =
        let doc = w#floor;
        let perRow = Int32.max(1, Float64.tryToInt32(World.tileSize() / doc#plankWidth)
                                      |> Option.getWithDefault(2));
        // 板の並びは「段」ごとに 1 度だけ組み、床のつながっている区間ごとに刈り取って塗る。
        // マスごとに塗り直すと、同じ 1 枚の板を何度も塗ることになって矩形が数倍になる
        // （見える画素は同じなのに 1 秒あたりのコマ数だけ落ちる）。
        List.range(0, MapDoc.rowCount(w#map) * perRow) |> List.flatMap(row ->
            floorRow(w, doc, perRow, row))

    /// 床板のディザ。板の上を明るく・下を暗く網掛けして、平らな面に丸みを出す。
    /// 板 1 枚は 8px でマスにきれいに乗るので、16×16 の模様 1 枚がそのまま 2 枚ぶんになる。
    /// 1 マス = 1 枚で貼る — 画素ごとに矩形を積むと 1 部屋で数万個になって描画が詰まる。
    def floorDither(w: World.World): List[Render.PlacedItem] =
        cellsOf(w) |> List.flatMap(cell ->
            if (MapDoc.solidAt(cell, w#map)) Nil
            else pxDraw(w, "floorDots", ditherFrame(cell), cellTopLeft(w, cell), false, zGrain()))

    /// そのマスに貼る模様（座標から決まる）。
    def ditherFrame(cell: Grid.Cell): String =
        let k = Int32.modulo(Int32.abs(cell#x * 11 + cell#y * 5), 3);
        List.nth(k, "a" :: "b" :: "c" :: Nil) |> Option.getWithDefault("a")

    /// 床板の 1 段（盤の行 row / perRow の、上から i 段目）。
    def floorRow(w: World.World, doc: FloorDoc.Doc, perRow: Int32,
                 row: Int32): List[Render.PlacedItem] =
        let t = World.tileSize();
        let origin = boardOrigin(w);
        let cy = row / perRow;
        let i = Int32.modulo(row, perRow);
        let y = origin#y + Int32.toFloat64(cy) * t + Int32.toFloat64(i) * doc#plankWidth;
        let planks = rowPlanks(doc, row, Int32.toFloat64(MapDoc.cols(w#map)) * t);
        openSpans(w, cy, t) |> List.flatMap(span ->
            plankSpan(w#theme, doc, origin#x, span, planks, row, y))

    /// 床板を敷く区間（板の座標系の左右）。
    def spanOf(a: Float64, b: Float64): { x0 = Float64, x1 = Float64 } =
        { x0 = a, x1 = b }

    /// 盤の行 cy のうち、床板を敷く区間（板壁でないマスの連なり）を左から順に返す。
    def openSpans(w: World.World, cy: Int32, t: Float64):
                  List[{ x0 = Float64, x1 = Float64 }] =
        spansFrom(w, cy, t, 0, -1, Nil) |> List.reverse

    /// openSpans の 1 マスぶん。start = いま伸ばしている区間の左端（-1 なら区間の外）。
    def spansFrom(w: World.World, cy: Int32, t: Float64, cx: Int32, start: Int32,
                  acc: List[{ x0 = Float64, x1 = Float64 }]):
                  List[{ x0 = Float64, x1 = Float64 }] =
        let cols = MapDoc.cols(w#map);
        if (cx > cols) acc
        else if (cx < cols and not MapDoc.solidAt({ x = cx, y = cy }, w#map))
            spansFrom(w, cy, t, cx + 1, if (start < 0) cx else start, acc)
        else if (start < 0)
            spansFrom(w, cy, t, cx + 1, -1, acc)
        else
            spansFrom(w, cy, t, cx + 1, -1,
                spanOf(Int32.toFloat64(start) * t, Int32.toFloat64(cx) * t) :: acc)

    /// 盤の全マス（左上から行順）。
    def cellsOf(w: World.World): List[Grid.Cell] =
        List.range(0, MapDoc.rowCount(w#map)) |> List.flatMap(y ->
            List.range(0, MapDoc.cols(w#map)) |> List.map(x -> { x = x, y = y }))

    /// 床板の 1 段 × 床のつながっている 1 区間。床はフローリング — 細い板が横に走り、
    /// 板の継ぎ目（長い横の溝）と木口（短い縦の切れ目）でできている。板はマスをまたいで
    /// 何マスも伸び、木口の位置は段ごとにずれる（段違い張り）。
    /// 板の色みも木目も段と板の番号から決まるので、何度描いても同じ床になる。
    /// 寸法と濃さは FloorDoc（assets/kaidan.floor.json）から、色は theme#floor から。
    def plankSpan(theme: ThemeDoc.Doc, doc: FloorDoc.Doc, originX: Float64,
                  span: { x0 = Float64, x1 = Float64 },
                  planks: List[{ k = Int32, x = Float64, len = Float64 }],
                  row: Int32, y: Float64): List[Render.PlacedItem] =
        let clip = { atX = originX + span#x0, x0 = span#x0, x1 = span#x1 };
        // 板の継ぎ目（長い横の溝）— 段の上辺に 1 本通す。床が横に走って見える背骨。
        let seam = { at = { x = clip#atX, y = y },
                     item = Render.box({ x = span#x1 - span#x0, y = 1.0 },
                         ThemeDoc.darken(theme#floor, doc#seam), zSeam()) };
        seam :: (planks
            |> List.filter(p -> p#x < span#x1 and p#x + p#len > span#x0)
            |> List.flatMap(p -> onePlank(theme, doc, clip, p, row, y)))

    /// 1 枚の板の見え方: 地の色み（板ごとに少し違う）・木目の筋 2 本・木口の切れ目。
    /// 筋の場所と長さは板の番号から決まる（振り付けなので Doc には出さない）。
    /// 濃さ 0 の筋は描かない — 地と同じ色なので画素は変わらず、矩形の数だけ減る。
    def onePlank(theme: ThemeDoc.Doc, doc: FloorDoc.Doc,
                 clip: { atX = Float64, x0 = Float64, x1 = Float64 },
                 p: { k = Int32, x = Float64, len = Float64 },
                 row: Int32, y: Float64): List[Render.PlacedItem] =
        let h = doc#plankWidth;
        let tone = Hash01.at(row * 97 + p#k, 11) * doc#tone;
        let base = bar(clip, p#x, p#len, y, h,
                       ThemeDoc.lighten(theme#floor, tone), zFloor());
        // 木目は板に沿って長く走る（板をまたがない）。長さと高さは板ごとに決まる。
        // 濃さ 0 の筋は描かない — 地と同じ色なので画素は変わらず、矩形の数だけ減る。
        let g1x = p#x + Hash01.at(row * 17 + p#k, 3) * p#len * 0.35;
        let g1len = p#len * (0.45 + Hash01.at(row * 19 + p#k, 9) * 0.45);
        let g1y = y + h * (0.25 + Hash01.at(row * 23 + p#k, 5) * 0.25);
        let g2x = p#x + Hash01.at(row * 29 + p#k, 7) * p#len * 0.5;
        let g2len = p#len * (0.30 + Hash01.at(row * 31 + p#k, 13) * 0.45);
        let g2y = y + h * (0.62 + Hash01.at(row * 37 + p#k, 15) * 0.13);
        let grainDark =
            if (doc#grainDark <= 0.0) Nil
            else bar(clip, g1x, g1len, g1y, 1.0,
                     ThemeDoc.darken(theme#floor, doc#grainDark), zGrain());
        let grainLight =
            if (doc#grainLight <= 0.0) Nil
            else bar(clip, g2x, g2len, g2y, 1.0,
                     ThemeDoc.lighten(theme#floor, doc#grainLight), zGrain());
        // 木口 — 板の左端に立てる短い縦線。段ごとにずれるので、マス目には揃わない。
        let butt =
            if (doc#butt <= 0.0 or p#x < clip#x0 or p#x >= clip#x1) Nil
            else { at = { x = clip#atX + (p#x - clip#x0), y = y },
                   item = Render.box({ x = 1.0, y = h },
                       ThemeDoc.darken(theme#floor, doc#butt), zSeam()) } :: Nil;
        List.flatten(base :: grainDark :: grainLight :: butt :: Nil)

    /// 板の座標系の横棒 [bx, bx+blen) を区間の左右で刈り取って 1 本置く。
    /// はみ出しきって幅が残らなければ何も置かない。
    def bar(clip: { atX = Float64, x0 = Float64, x1 = Float64 },
            bx: Float64, blen: Float64, y: Float64, h: Float64,
            color: Color, z: Int32): List[Render.PlacedItem] =
        let a = Float64.max(bx, clip#x0);
        let b = Float64.min(bx + blen, clip#x1);
        if (b - a < 0.5) Nil
        else { at = { x = clip#atX + (a - clip#x0), y = y },
               item = Render.box({ x = b - a, y = h }, color, z) } :: Nil

    /// 段 `row` の板の並び（板の座標系）。左端は段ごとにずらして始めるので、
    /// 木口が縦に揃わず段違い張りになる。
    def rowPlanks(doc: FloorDoc.Doc, row: Int32,
                  boardW: Float64): List[{ k = Int32, x = Float64, len = Float64 }] =
        planksFrom(doc, row, -Hash01.at(row, 91) * doc#plankMin, boardW, 0, Nil)
            |> List.reverse

    def planksFrom(doc: FloorDoc.Doc, row: Int32, x: Float64, boardW: Float64, k: Int32,
                   acc: List[{ k = Int32, x = Float64, len = Float64 }]):
                   List[{ k = Int32, x = Float64, len = Float64 }] =
        if (x >= boardW or k > 256) acc
        else {
            let len = doc#plankMin + Hash01.at(row * 131 + k, 57) * doc#plankVar;
            planksFrom(doc, row, x + len, boardW, k + 1, { k = k, x = x, len = len } :: acc)
        }

    // ── 板壁と穴（角の変化形はデュアルグリッドが自動生成する） ──

    /// kaidan.terrain.json の表を Terrain に渡すだけ。
    /// z の秩序: 床板（zSeam() = 3）< terrain の fill/band/surface（zPlanOf が 4..9 に
    /// 割り付ける）< 板壁の筋と掛け物（10..11）< 女の子の帯（zGirlBand() = 12）。
    /// 穴は平らなので床のすぐ上、板壁は持ち上げがあるのでその上 — 持ち上げの立ち上がりが
    /// 北隣のマスに重なって 2.5D に見えるための順序。
    ///
    /// Terrain.fromRows は「文字の rows + 質感の表」を受け取り、角の埋まり方から
    /// 丸/四角/ひし形を自動生成した地形タイルの並びを返す黒箱（デュアルグリッド）。
    /// 中で何をしているかは engine の docs/module-index.md（Terrain / TerrainDoc）を引く。
    def terrain(w: World.World): List[Render.PlacedItem] =
        let table = w#terrain#entries
            |> List.map(e -> { char = e#char,
                               spec = TerrainDoc.specOf(key -> ThemeDoc.resolver(w#theme, key), e),
                               z = zPlanOf(e) });
        Terrain.fromRows({ tileSize = World.tileSize(), origin = boardOrigin(w),
                           styleMix = w#terrain#styleMix }, table, w#map#rows)

    def zPlanOf(e: TerrainDoc.EntryDoc): { fill = Int32, band = Int32, surface = Int32 } =
        match e#height {
            case None    => { fill = 4, band = 5, surface = 5 }
            case Some(_) => { fill = 8, band = 9, surface = 9 }
        }

    /// 板壁のざらつき。筋は引かず、市松に置いた 1px の粒で壁面を荒らす。
    /// 粒はマス 1 枚ぶんの絵（wallDots）にまとめてある — 画素ごとに四角を積むと
    /// 1 部屋で数万個になって描画が詰まるので、1 マス = 1 枚で描く。
    /// 模様は 3 種類あり、マスの座標から選ぶ（乱数の種を持たない＝焼いた絵が毎回同じ）。
    /// 床と接するマスは壁の形が丸く欠けているので、縁 3px を空けた版（末尾 i）を貼る。
    def wallGrain(w: World.World): List[Render.PlacedItem] =
        cellsOf(w) |> List.flatMap(cell ->
            if (not MapDoc.solidAt(cell, w#map)) Nil
            else pxDraw(w, "wallDots", gritFrame(cell, w), cellTopLeft(w, cell), false, zWallGrain()))

    /// そのマスに貼る粒の模様（座標から決まる。床に面したマスは縁を空けた版）。
    def gritFrame(cell: Grid.Cell, w: World.World): String =
        let k = Int32.modulo(Int32.abs(cell#x * 7 + cell#y * 13), 3);
        let name = List.nth(k, "a" :: "b" :: "c" :: Nil) |> Option.getWithDefault("a");
        if (surroundedByWall(cell, w)) name else "${name}i"

    def surroundedByWall(cell: Grid.Cell, w: World.World): Bool =
        MapDoc.solidAt(cell, w#map)
            and (Dir4.Up :: Dir4.Down :: Dir4.Left :: Dir4.Right :: Nil)
                |> List.forAll(d -> MapDoc.solidAt(Grid.neighborOf(cell, d), w#map))

    // ── 壁の掛け物（振り子時計・黒板・引き戸） ──

    /// 置く物の絵の寸法（キャラではないのでツクールのコマ規格には縛られない。
    /// マス 16px に収めると文字盤も黒板も潰れて何か分からないので、大きく取る）。
    def clockSize(): Vec2.Vec2 = { x = 20.0, y = 32.0 }
    def boardSize(): Vec2.Vec2 = { x = 80.0, y = 28.0 }
    def doorSize(): Vec2.Vec2 = { x = 16.0, y = 26.0 }
    /// 机は椅子を差し込んだ姿で 1 つの物（絵に椅子が入っている）。
    /// 単独の椅子は音楽室だけで使う（同じ素材から椅子だけ切り出したもの）。
    def deskSize(): Vec2.Vec2 = { x = 24.0, y = 22.0 }
    def chairSize(): Vec2.Vec2 = { x = 20.0, y = 18.0 }
    /// ピアノの椅子は客席の椅子とは別の物（黒い木で、背もたれのぶん少し高い）。
    def pianoChairSize(): Vec2.Vec2 = { x = 20.0, y = 23.0 }
    def podiumSize(): Vec2.Vec2 = { x = 32.0, y = 32.0 }
    def torchItemSize(): Vec2.Vec2 = { x = 14.0, y = 8.0 }
    def keySize(): Vec2.Vec2 = { x = 12.0, y = 8.0 }
    /// 鍵の絵の名前。その名前のドット絵があればそれを、無ければ "key"（ありあわせの鍵）を描く
    /// — 絵を描き足すまでのあいだも、間取りに新しい鍵を置ける（fail-open）。
    def keyArt(w: World.World, name: String): String =
        if (Map.memberOf(name, w#sprites#sprites)) name else "key"
    /// 階段は上りも下りも同じ 1 枚の絵。踏めるマスは絵の幅に関わらず 1 マスなので、
    /// 絵だけマスより広く（1.5 マス）取って段板を見せる。
    def stairsSize(): Vec2.Vec2 = { x = 24.0, y = 26.0 }
    def vaseSize(): Vec2.Vec2 = { x = 12.0, y = 22.0 }
    def cabinetSize(): Vec2.Vec2 = { x = 48.0, y = 24.0 }
    def tankSize(): Vec2.Vec2 = { x = 40.0, y = 18.0 }
    def potSize(): Vec2.Vec2 = { x = 14.0, y = 17.0 }
    def booksSize(): Vec2.Vec2 = { x = 16.0, y = 13.0 }
    def globeSize(): Vec2.Vec2 = { x = 16.0, y = 20.0 }
    def bucketSize(): Vec2.Vec2 = { x = 14.0, y = 15.0 }
    /// ピアノは 5 マス幅 — 奇数マスなので、置いたマスがそのまま絵の真ん中の 1 マスになる
    /// （鍵盤の中央に立って向き合える）。これより小さく描くと黒鍵が 1px を切って、
    /// 鍵盤が灰色の帯に潰れる。
    def pianoSize(): Vec2.Vec2 = { x = 80.0, y = 62.0 }
    def portraitSize(): Vec2.Vec2 = { x = 20.0, y = 26.0 }
    // 化学室の物。実験台は 10 マス幅の大きな台で、その天板にフラスコ・ランプ・バーナーが載る。
    def benchSize(): Vec2.Vec2 = { x = 160.0, y = 56.0 }
    def chemShelfSize(): Vec2.Vec2 = { x = 48.0, y = 44.0 }
    def anatomySize(): Vec2.Vec2 = { x = 24.0, y = 50.0 }
    def flaskSize(): Vec2.Vec2 = { x = 12.0, y = 13.0 }
    def lampSize(): Vec2.Vec2 = { x = 10.0, y = 14.0 }
    def burnerSize(): Vec2.Vec2 = { x = 10.0, y = 18.0 }
    def rackSize(): Vec2.Vec2 = { x = 20.0, y = 12.0 }
    /// 図書室の本棚。3 マス角ちょうど — 縦に 3 マスおきに置くと絵が上下でぴたりと接して、
    /// 1 台ずつではなく 1 本の書架に見える（足を止める高さもちょうど 3 行になる）。
    def bookshelfSize(): Vec2.Vec2 = { x = 48.0, y = 48.0 }

    /// 置いてある物を並べる。壁にかける物は女の子より奥（zProp）、床に置く物は
    /// 足元の高さで前後が決まる（Depth）— 机の手前を通れば机が奥になる。
    /// 時計は絵の上に針と振り子を描き足す（時刻で動く）。
    /// 知らない kind は何も出さない（fail-open）。
    def props(w: World.World): List[Render.PlacedItem] =
        w#map#props |> List.flatMap(p ->
            // 拾える物は、手に入れた拍に床から消える（消えたかどうかは World が持ち物から答える。
            // 足止めが解けるのと同じ 1 つの答え = 見えないのに通れない、が起きない）。
            // **消える判断は kind ごとの case に書かない** — take を宣言したどんな物でも
            // 拾えば消えるので、絵の選び方だけを下の表に残す。
            if (World.takenAway(p, w)) Nil
            else match p#kind {
                case "clock"       => clock(w, p#cell)
                case "blackboard"  => hung(w, "blackboard", boardSize(), p#cell)
                case "blackboard2" => hung(w, "blackboard2", boardSize(), p#cell)
                case "staffboard"  => hung(w, "staffboard", boardSize(), p#cell)
                case "door"        => hung(w, "door", doorSize(), p#cell)
                case "portraitA"   => hung(w, "portraitA", portraitSize(), p#cell)
                case "portraitB"   => hung(w, "portraitB", portraitSize(), p#cell)
                // 階段は壁のくぼみに嵌まっているので掛け物と同じ置き方（踏めるマス）。
                case "stairs"      => stairway(w, p#cell, true)
                case "stairsDown"  => stairway(w, p#cell, false)
                // 机と椅子は素材の絵に陰影が入っているので、木目は重ねない。
                case "desk"        => standingProp(w, "desk", deskSize(), p#cell)
                case "chair"       => standingProp(w, "chair", chairSize(), p#cell)
                case "pianoChair"  => standingProp(w, "pianoChair", pianoChairSize(), p#cell)
                // 教卓も素材の絵に陰影が入っているので、木目は重ねない。
                case "podium"      => standingProp(w, "podium", podiumSize(), p#cell)
                case "vase"        => standingProp(w, "vase", vaseSize(), p#cell)
                case "piano"       => standingProp(w, "piano", pianoSize(), p#cell)
                case "cabinet"     => standingProp(w, "cabinet", cabinetSize(), p#cell)
                // 棚の上に載る物（棚の高さぶん持ち上げて置く）。
                case "tank"        => tank(w, p#cell)
                case "pot"         => onCabinet(w, "pot", potSize(), p#cell)
                case "books"       => onCabinet(w, "books", booksSize(), p#cell)
                case "globe"       => onCabinet(w, "globe", globeSize(), p#cell)
                // 化学室。実験台と薬品棚と人体模型は床に立ち、器具は実験台の天板に載る。
                case "bench"       => standingProp(w, "bench", benchSize(), p#cell)
                case "chemShelf"   => standingProp(w, "chemShelf", chemShelfSize(), p#cell)
                case "anatomy"     => standingProp(w, "anatomy", anatomySize(), p#cell)
                // 図書室の本棚（床に立つ。壁ぎわにも島にも同じ物を並べる）。
                case "bookshelf"   => standingProp(w, "bookshelf", bookshelfSize(), p#cell)
                case "bookshelf2"  => standingProp(w, "bookshelf2", bookshelfSize(), p#cell)
                case "flask"       => onBench(w, "flask", flaskSize(), p#cell)
                case "lamp"        => onBench(w, "lamp", lampSize(), p#cell)
                case "burner"      => onBench(w, "burner", burnerSize(), p#cell)
                case "rack"        => onBench(w, "rack", rackSize(), p#cell)
                // 絵は鍵の名前で引く — 姿が違えば、新しい鍵だと一目で分かる。
                case "key"         =>
                    List.append(standingProp(w, keyArt(w, p#name), keySize(), p#cell),
                                glint(w, w#theme#candle, p#cell))
                case "bucket"      => onCabinet(w, "bucket", bucketSize(), p#cell)
                case "torch"       =>
                    List.append(standingProp(w, "torch", torchItemSize(), p#cell),
                                glint(w, w#theme#torch, p#cell))
                case _             => Nil
            })

    /// ドット絵 1 コマ。焼いたアトラスの 1 クアッドで描く（画素ごとの矩形の列より速い）。
    /// アトラスに無いコマは何も出さない（fail-open）— 呼び側は空を見て倒せる。
    ///
    /// 左右反転だけは矩形の列で描く。クアッドの反転は「anchor の 1 マス右が右端」に来る
    /// 置き方なので、anchor が左上（このゲームの絵は全部そう）だと絵 1 枚ぶん左へずれる
    /// — 向きを変えた拍に絵が飛んで見えていたのはこれ。反転するのは女の子と小魚だけなので、
    /// ここだけ矩形の列に落としても数は増えない。
    def pxDraw(w: World.World, name: String, frame: String, at: Vec2.Vec2,
               flipX: Bool, z: Int32): List[Render.PlacedItem] =
        if (flipX)
            PxSprite.draw(w#sprites, name, frame, at, true, px(),
                key -> ThemeDoc.resolver(w#theme, key), z)
        else
            PxSprite.drawQuad(w#sprites, w#pxAtlas, World.atlasName(), name, frame, at,
                false, px(), z)

    /// 木目を彫る板の面（絵の左上からの位置と大きさ）。ここに View が筋を描く。
    /// 板の面を絵の側でベタにしておくのは速さのため — 格子に木目を描き込むと、
    /// PxSprite の「横に続く同じ色をひとつの矩形にまとめる」結合が壊れて矩形が何倍にもなる。

    /// 棚の上に載せる小物 1 つ。床に置く物と同じ並べ方で、棚の高さぶん持ち上げる
    /// （前後の順は棚と同じ足元の高さで決まるので、棚の手前を通れば小物も奥へ回る）。
    /// 底を天板に 1px 沈めて、足元へ影を敷く — これが無いと棚の上で浮いて見える。
    def onCabinet(w: World.World, name: String, size: Vec2.Vec2,
                  cell: Grid.Cell): List[Render.PlacedItem] =
        let t = World.tileSize();
        let corner = cellTopLeft(w, cell);
        let top = corner#y + t - cabinetSize()#y;
        let at = { x = Float64.round(corner#x - (size#x - t) / 2.0),
                   y = top - size#y + 1.0 };
        let band = depthBand(w);
        Depth.place(band, corner#y + t,
            List.append(contactShadow(w, at, size, top), pxDraw(w, name, "idle", at, false, 1)))

    /// 実験台の天板に載る物（フラスコ・アルコールランプ・ガスバーナー）。
    /// 棚の上に載る物と同じ置き方で、持ち上げる高さだけ実験台のものにする。
    def onBench(w: World.World, name: String, size: Vec2.Vec2,
                cell: Grid.Cell): List[Render.PlacedItem] =
        let t = World.tileSize();
        let corner = cellTopLeft(w, cell);
        let top = corner#y + t - benchSize()#y + 30.0;     // 器具は天板の手前ぎわに立つ
        let at = { x = Float64.round(corner#x - (size#x - t) / 2.0),
                   y = top - size#y + 1.0 };
        let band = depthBand(w);
        Depth.place(band, corner#y + t,
            List.append(contactShadow(w, at, size, top), pxDraw(w, name, "idle", at, false, 1)))

    /// 天板に置いた物の足元の影（物の幅より少しはみ出す 1 本の帯）。
    /// 影があるだけで「載っている」に見える — 無いと同じ絵でも浮く。
    def contactShadow(w: World.World, at: Vec2.Vec2, size: Vec2.Vec2,
                      top: Float64): List[Render.PlacedItem] =
        { at = { x = at#x - 1.0, y = top - 1.0 },
          item = Render.box({ x = size#x + 2.0, y = 1.0 },
              ThemeDoc.resolver(w#theme, "woodShade"), 0) }
            :: { at = { x = at#x, y = top },
                 item = Render.box({ x = size#x, y = 1.0 },
                     ThemeDoc.resolver(w#theme, "wood"), 0) } :: Nil

    /// 棚の上の水槽。魚は絵に描かず、時計だけで泳がせる
    /// （棚と同じ層に重ねるので、棚の手前を通れば魚も女の子の後ろへ回る）。
    def tank(w: World.World, cell: Grid.Cell): List[Render.PlacedItem] =
        let t = World.tileSize();
        let corner = cellTopLeft(w, cell);
        let top = corner#y + t - cabinetSize()#y;
        let at = { x = Float64.round(corner#x - (tankSize()#x - t) / 2.0),
                   y = top - tankSize()#y + 1.0 };
        let band = depthBand(w);
        Depth.place(band, corner#y + t,
            List.flatten(contactShadow(w, at, tankSize(), top)
                :: pxDraw(w, "tank", "idle", at, false, 1)
                :: tankFish(w, at)
                :: tankMirror(w, at, cell) :: Nil))

    /// 水槽のガラスに映る自分の姿。夜のガラスは鏡なので、水槽の前の列を歩いているあいだ
    /// ずっと映る（魚より手前・ガラスの内側に収める）。向き合えば顔が、通り過ぎるだけなら
    /// 横顔や背中が映る — **映すのは女の子のいまのコマそのもの**だから、映り方は歩き方に従う。
    /// 顔だけの絵を別に描くと、女の子の絵を描き直したとき映るほうだけ古くなる
    /// （同じ物が 2 か所にある状態を作らない）。
    ///
    /// 立っている位置は px そのままで置き、ガラスの縁で刈る — 端に寄せて畳むと、
    /// 横切ったときに映り込みが縁で立ち止まってから消える（水槽を通り過ぎるように見えない）。
    /// 行ごとに横へ 1px ゆらすと、平らな絵の貼り付けでなく水越しの映り込みに見える。
    def tankMirror(w: World.World, at: Vec2.Vec2,
                   cell: Grid.Cell): List[Render.PlacedItem] =
        if (not inFrontOfTank(w, cell)) Nil
        else {
            // ガラスの内側（枠と水面の縁を避けた矩形）。映り込みはここからはみ出さない。
            let top = at#y + 3.0;
            let glass = { position = { x = at#x + 3.0, y = top },
                          size = { x = tankSize()#x - 6.0, y = tankSize()#y - 7.0 } };
            // 左右は立っているところの真上。縦は**離れているほどコマの下のほうが映る** —
            // すぐ前なら顔、1 マス下がれば足もとだけがガラスに入る（低い水槽を離れて見れば
            // 顔は上を越えてしまう）。
            let corner = walkingCorner(w);
            let origin = { x = corner#x - (frameW() - World.tileSize()) / 2.0,
                           y = top - mirrorTopOf(cell#y - w#girl#y) };
            // 水そのものには触らない — 映るあいだだけ水を暗く沈めると、映り込みではなく
            // 「水の色が変わった」に見える。濃さで読ませるのは映り込みの側の仕事。
            //
            // ゆらぎは Mirror へ渡す前に走りの x を動かして作る（面の性質ではなく映す側の
            // 前処理）。行ごとに位相をずらすので、平らな貼り付けでなく水越しの映り込みに見える。
            let swayed = PxSprite.runs(w#sprites, "girl", frameName(w), origin, false, px())
                |> List.map(r -> { x = r#x + mirrorSway(w#elapsed, r#y - top) | r });
            Mirror.runs({ runs = swayed, glass = glass, style = Mirror.glassStyle(),
                          resolver = key -> ThemeDoc.resolver(w#theme, key), z = 4 })
        }

    /// 映り込みの行ごとの横ずれ（水面のうねり）。行によって位相をずらすので、
    /// 面に貼った 1 枚の絵ではなく、水越しに揺れて見える。
    /// 濃さは揺らさない — 明滅すると映っているのかどうかが読めなくなる。
    def mirrorSway(elapsed: Float64, row: Float64): Float64 =
        Float64.round(0.9 * RenderUtil.sinF(elapsed * 1.4 + row * 0.7))

    /// 立っているところが水槽から何マス離れているかで、コマの上から何 px めを
    /// ガラスの上端に合わせるか。女の子のコマは上 4 行が余白・目が 13 行め・足もとが 26 行め。
    /// すぐ前（1 マス）なら目がガラスの中ほどに来て顔が映り、
    /// もう 1 マス下がると足もとだけがガラスに入る（顔は水槽の上を越える）。
    def mirrorTopOf(gap: Int32): Float64 =
        if (gap <= 1) 7.0 else 20.0

    /// ガラスの前の列にいるか（映るのはこのあいだ）。向きは見ない — 通り過ぎるだけでも
    /// 鏡には映るので、向き合ったときだけ映すと「自分が映っている」ではなく
    /// 「覗くと出る仕掛け」になってしまう。
    /// 左右は水槽の幅（2 マス半）より 1 マスぶん広く見て、映り込みがガラスの縁から
    /// 出入りするところまで含める（渡っている途中の px で置くので、端で切れながら滑り込む）。
    def inFrontOfTank(w: World.World, cell: Grid.Cell): Bool =
        let gap = cell#y - w#girl#y;
        w#phase != World.Phase.Fallen
            and gap >= 1 and gap <= mirrorReach()
            and Int32.abs(w#girl#x - cell#x) <= 2

    /// 何マス手前まで映るか（そこから先はガラスに入らない）。
    def mirrorReach(): Int32 = 2

    /// 水槽の小魚 3 匹。ガラスの中を左右に往復し、向きに合わせて絵を反転する
    /// （尾の開き具合ちがいの 2 コマで泳がせる）。
    /// 泳ぐ道筋は番号と時計だけで決まる（保存も乱数も持たない）。
    def tankFish(w: World.World, at: Vec2.Vec2): List[Render.PlacedItem] =
        let left = at#x + 3.0;
        let right = at#x + 29.0;
        List.range(0, 3) |> List.flatMap(i -> {
            let fi = Int32.toFloat64(i);
            let cycle = 7.0 + fi * 2.5;
            let u = frac(Hash01.at(i * 7 + 1, 3) + fi * 0.37 + w#elapsed / cycle);
            let toRight = u < 0.5;
            let travel = if (toRight) u * 2.0 else 2.0 - u * 2.0;
            let x = left + travel * (right - left);
            let y = at#y + 4.0 + fi * 3.5
                + RenderUtil.sinF(w#elapsed * 1.7 + fi * 2.0);
            let beat = frac((w#elapsed + fi * 0.3) / 0.5);
            let frame = if (beat < 0.5) "swim0" else "swim1";
            pxDraw(w, "fish", frame, { x = x, y = y }, not toRight, 2)
        })

    /// 小数部（0 以上 1 未満）。往復の位相に使う。
    def frac(v: Float64): Float64 =
        v - Float64.floor(v)

    /// 落ちている拾い物のきらめき。十字の光が時どき伸び縮みする（拾える物の合図）。
    /// 闇の幕より上に出す — 幕の下だと真っ暗な廊下では見つけようがなく、探索が総当たりになる。
    /// 光の色は物ごとに変える（懐中電灯は白い光・鍵は真鍮の色）— 遠目に何が落ちているか分かる。
    def glint(w: World.World, tint: Color, cell: Grid.Cell): List[Render.PlacedItem] =
        let t2 = World.tileSize() / 2.0;
        let corner = cellTopLeft(w, cell);
        let cx = corner#x + t2;
        let cy = corner#y + t2 + 1.0;
        let a = sparkle(w#elapsed);
        if (a <= 0.0) Nil
        else {
            let len = 0.8 + 2.6 * a;
            let bar = (alpha, at, size) ->
                { at = at, item = Render.box(size, tint, zTorch())
                    |> Render.fade(Float64.truncateToFloat32(alpha))
                    |> Render.blended(DrawCmd.BlendMode.Add) };
            let faint = 0.10 + 0.26 * a;
            let solid = 0.16 + 0.38 * a;
            // 外へ伸びる細い腕 → 内側の太い腕 → 芯、の順に重ねると、
            // 中心がいちばん明るく外へ細っていく星に見える。
            bar(faint, { x = cx - len, y = cy - 0.5 }, { x = len * 2.0, y = 1.0 })
                :: bar(faint, { x = cx - 0.5, y = cy - len }, { x = 1.0, y = len * 2.0 })
                :: bar(solid, { x = cx - len * 0.45, y = cy - 1.0 }, { x = len * 0.9, y = 2.0 })
                :: bar(solid, { x = cx - 1.0, y = cy - len * 0.45 }, { x = 2.0, y = len * 0.9 })
                :: Nil
        }

    /// きらめきの強さ（0〜1）。長いあいだ消えていて、周期ごとに小さく 2 度だけ光る
    /// （キラ…キラ…と間を置くほうが、点滅より物として置いてある感じになる）。
    def sparkle(t: Float64): Float64 =
        let period = 5.2;
        let flash = 0.34;
        let phase = t - Float64.floor(t / period) * period;
        let pulse = p -> if (p < 0.0 or p >= flash) 0.0
            else 0.5 - 0.5 * RenderUtil.cosF(6.283185307179586 * p / flash);
        Float64.max(pulse(phase), pulse(phase - 0.62))

    /// 床に置く物 1 つ。絵の下端中央をマスの下端中央にそろえ、足元の高さで層へ持ち上げる。
    def standingProp(w: World.World, name: String, size: Vec2.Vec2,
                     cell: Grid.Cell): List[Render.PlacedItem] =
        let t = World.tileSize();
        let at = propTopLeft(w, size, cell);
        let footY = cellTopLeft(w, cell)#y + t;
        let band = depthBand(w);
        Depth.place(band, footY,
            pxDraw(w, name, "idle", at, false, 0))

    /// 壁にかかる物 1 つ（掛け時計・黒板・引き戸）。絵の下端中央を、そのマスの
    /// 下端中央にそろえる
    /// （女の子と同じ置き方の規約 — 壁に掛かった物は下から見上げる形になる）。
    def hung(w: World.World, name: String, size: Vec2.Vec2,
             cell: Grid.Cell): List[Render.PlacedItem] =
        pxDraw(w, name, "idle", propTopLeft(w, size, cell), false, zProp())

    /// 階段。絵は上りも下りも同じ 1 枚で、行き先の暗さだけが違う —
    /// 上りは登った先（上）が闇に吸われ、下りは降りた先（下）が暗い。
    /// 闇の幕を 1px の帯で重ねて濃さを傾ける（同じ z の中では絵が先・帯が後に描かれる）。
    def stairway(w: World.World, cell: Grid.Cell, up: Bool): List[Render.PlacedItem] =
        let size = stairsSize();
        let at = propTopLeft(w, size, cell);
        let rows = Int32.max(2, Float64.tryToInt32(size#y) |> Option.getWithDefault(2));
        let shade = List.range(0, rows) |> List.map(i -> {
            let f = Int32.toFloat64(i) / Int32.toFloat64(rows - 1);
            let deep = if (up) 1.0 - f else f;
            { at = { x = at#x, y = at#y + Int32.toFloat64(i) },
              item = Render.box({ x = size#x, y = 1.0 }, w#theme#dark, zProp())
                  |> Render.fade(Float64.truncateToFloat32(stairsShade() * deep)) }
        });
        hung(w, "stairs", size, cell) ::: shade

    /// 行き先の側をどこまで暗くするか（反対の端は 0 — そこは灯りが届いている）。
    def stairsShade(): Float64 = 0.62

    def propTopLeft(w: World.World, size: Vec2.Vec2, cell: Grid.Cell): Vec2.Vec2 =
        let t = World.tileSize();
        let corner = cellTopLeft(w, cell);
        { x = corner#x - (size#x - t) / 2.0, y = corner#y - (size#y - t) }

    /// 振り子時計。文字盤の絵の上に、時針・分針・振り子を時刻から描く。
    /// 分針は 1 分で 1 周・時針は 12 分で 1 周 — 本物より速い。
    /// 止まっていない時計が本物より速いのは、この家の時間が狂っているから。
    def clock(w: World.World, cell: Grid.Cell): List[Render.PlacedItem] =
        let at = propTopLeft(w, clockSize(), cell);
        let face = hung(w, "clock", clockSize(), cell);
        // 中心と長さは絵に合わせてある（文字盤は x 5..13 / y 7..15、振り子の箱は y 18..26）。
        let dialCenter = { x = at#x + 9.5, y = at#y + 11.5 };
        let t = w#elapsed;
        let ink = w#theme#ink;
        let hands =
               hand(dialCenter, 3.5, t / 60.0, 1.0, ink)
            :: hand(dialCenter, 2.5, t / 720.0, 1.0, ink)
            :: Nil;
        // 振り子は文字盤の下の箱の中を 1 秒で往復する（実物を測った刻みの間隔 0.5 秒 ×2）。
        let pivot = { x = at#x + 9.5, y = at#y + 18.0 };
        let swing = Curve.sine(0.045, 6.283185307179586, 0.0, t);
        let brass = ThemeDoc.darken(w#theme#candle, 0.30);
        let rod = hand(pivot, 7.0, 0.5 + swing, 1.0, brass);
        let bobAt = pointOn(pivot, 6.5, 0.5 + swing);
        let bob = { at = { x = bobAt#x - 1.5, y = bobAt#y - 1.5 },
                    item = Render.box({ x = 3.0, y = 3.0 }, brass, zProp() + 1) };
        List.append(face, List.append(hands, rod :: bob :: Nil))

    /// 針 1 本。turns は 1 周 = 1.0 で 0 が真上、時計まわり。
    def hand(center: Vec2.Vec2, length: Float64, turns: Float64,
             thickness: Float64, color: Color): Render.PlacedItem =
        Render.lineSeg(center, pointOn(center, length, turns), thickness, color, zProp() + 1)

    /// center から turns の向きへ length だけ離れた点（1 周 = 1.0・0 が真上・時計まわり）。
    def pointOn(center: Vec2.Vec2, length: Float64, turns: Float64): Vec2.Vec2 =
        let radians = turns * 6.283185307179586;
        { x = center#x + length * RenderUtil.sinF(radians),
          y = center#y - length * RenderUtil.cosF(radians) }

    // ── 女の子（RPGツクール2000 24×32の置き方、3コマのコマ送り） ──

    /// 落ちたあとは描かない — 女の子は穴の下へ行ってしまった。
    /// 穴の上に立ったままだと「落ちた」に見えない。
    def girl(w: World.World): List[Render.PlacedItem] =
        if (w#phase == World.Phase.Fallen) Nil else standing(w)

    /// コマ24×32の下端中央を、マスの下端中央に合わせる（ツクールのキャラの置き方）。
    /// 16pxマスより左右へ4pxずつ・上へ16pxはみ出す。
    /// 重なり順は足元の高さで決まる（Depth）ので、板壁の裾に近づくほど手前に出る。
    def standing(w: World.World): List[Render.PlacedItem] =
        let t = World.tileSize();
        let corner = walkingCorner(w);
        let at = { x = corner#x - (frameW() - t) / 2.0, y = corner#y - (frameH() - t) };
        let footY = corner#y + t;
        let band = depthBand(w);
        let items = pxDraw(w, "girl", frameName(w), at, false, 0);
        // ドット絵が読めないときは、いる場所が分かる四角に倒す（fail-open）。
        let shown = if (List.isEmpty(items))
                { at = at, item = Render.box({ x = frameW(), y = frameH() }, w#theme#dress, 0) } :: Nil
            else items;
        Depth.place(band, footY, shown)

    /// いま立っているマスの左上（渡っている間は 2 マスのあいだを進み具合で分ける）。
    /// 位置は 1px の升目に載せる — ドット絵が半端な位置に来ると輪郭がにじむ。
    def walkingCorner(w: World.World): Vec2.Vec2 =
        let a = cellTopLeft(w, w#prev);
        let b = cellTopLeft(w, w#girl);
        let t = Float64.max(0.0, Float64.min(1.0, w#moveT));
        { x = Float64.round(a#x + (b#x - a#x) * t),
          y = Float64.round(a#y + (b#y - a#y) * t) }

    /// いま見せるコマの名前。<方向><番号> で、番号は 1 が立ち・0 と 2 が足を上げたコマ
    /// （ツクールのキャラクターセットと同じ 3 コマ）。
    /// 右向きは right のコマをそのまま使う（素材に 4 方向ぶん入っているので反転しない）。
    def frameName(w: World.World): String =
        if (not w#risen) wakeFrame(w)
        else {
            let dir = match w#facing {
                case Dir4.Up    => "up"
                case Dir4.Down  => "down"
                case Dir4.Left  => "left"
                case Dir4.Right => "right"
            };
            let hand = if (World.hasLight(w)) "t" else "";
            "${dir}${stepFrame(w)}${hand}"
        }

    /// 目覚めのコマ。倒れている → しゃがむ → 首を左右へ 2 往復 → また止まる、の順。
    /// 変わり目の時刻は World の振り付けの表から引く（間を取るための決め打ち）。
    /// 振り続けると目を覚ました人ではなく、こわれた人形に見えてしまうので、往復は 2 度で止める。
    def wakeFrame(w: World.World): String =
        let t = w#wakeClock;
        if (t < World.wakeLieUntil()) "lying"
        else if (t < World.wakeCrouchUntil()) "wake0"
        else if (t < World.wakeShakeUntil()) {
            let ticks = Float64.floor((t - World.wakeCrouchUntil()) / World.wakeShakeBeat())
                |> Float64.tryToInt32 |> Option.getWithDefault(0);
            "wake${Int32.modulo(ticks, World.wakeShakeFrames())}"
        }
        else "wake0"

    /// 歩きのコマ番号。ツクール2000と同じく、移動補間とは別の時計で
    /// 立ち→左足→立ち→右足を送る。標準速度では1コマ6フレーム、1マスは8フレームなので、
    /// マス境界と足の切り替えが毎回重ならず、ロボットのような同じ着地を繰り返さない。
    def stepFrame(w: World.World): Int32 =
        if (not World.moving(w)) 1
        else {
            let interval = Float64.max(0.001, KindDoc.animInterval(w#kind));
            let ticks = Float64.floor(w#walkClock / interval)
                |> Float64.tryToInt32 |> Option.getWithDefault(0);
            let beat = Int32.modulo(ticks, 4);
            if (beat == 1) 0 else if (beat == 3) 2 else 1
        }

    // ── 闇の幕と懐中電灯の光 ──

    /// 見える範囲。**女の子を中心にした円だけが見え、外へ向かってなめらかに闇へ沈む**
    /// （円の縁で急に真っ暗にならないのは、穴あき暗幕（Multiply）が smoothstep で
    /// 減衰する 1 枚の絵だから — 画素ごとの箱を並べて円を作っているわけではない）。
    /// 懐中電灯を拾うと円が広がる（拾う前は 2 マス、拾うと 5 マスぶん。KindDoc のつまみ）。
    ///
    /// 暗幕は engine の RadialGlow で焼いた 1 枚（docs/module-index.md「暗い部屋に光源を置く」）。
    /// **組み立てだけは Light.items に任せず自前で持つ** — Light の黒帯は中心を画面の
    /// はるか外に置く作りで、実機（GL）ではその矩形が描かれず、暗幕の正方形の外だけ
    /// 明るいまま残った。焼き（SoftRaster）では出ない食い違いなので、実機で見て気づいた。
    def veil(w: World.World): List[Render.PlacedItem] =
        let center = sightCenter(w);
        let radius = sightRadius(w);
        let thickness = clamp01(if (w#torchLit) w#kind#torchDarkness else w#kind#darkness);
        let scale = radius / (Glow.holeFrac() * Glow.assets()#maskSourceSize / 2.0);
        let side = Glow.assets()#maskSourceSize * scale;
        let mask = { at = center,
                     item = Render.sprite(Glow.assets()#maskSprite, zVeil())
                         |> Render.scaled(scale)
                         |> Render.blended(DrawCmd.BlendMode.Multiply)
                         |> Render.fade(Float64.truncateToFloat32(thickness)) };
        List.flatten(haze(w) :: (mask :: Nil) :: beyond(center, side, thickness)
            :: halo(w, center, radius) :: Nil)

    /// 暗幕の正方形の外を、同じ濃さで沈める 4 枚の帯。
    /// **帯は必ず画面の中に収める** — 画面の外へはみ出した矩形は実機では描かれない。
    def beyond(center: Vec2.Vec2, side: Float64,
               thickness: Float64): List[Render.PlacedItem] =
        let (w, h) = (World.width(), World.height());
        let x0 = clampTo(0.0, w, center#x - side / 2.0);
        let x1 = clampTo(0.0, w, center#x + side / 2.0);
        let y0 = clampTo(0.0, h, center#y - side / 2.0);
        let y1 = clampTo(0.0, h, center#y + side / 2.0);
        let band = (at, size) -> darkBand(at, size, thickness);
        List.flatten(
               band({ x = 0.0, y = 0.0 }, { x = w, y = y0 })                 // 上
            :: band({ x = 0.0, y = y1 }, { x = w, y = h - y1 })              // 下
            :: band({ x = 0.0, y = y0 }, { x = x0, y = y1 - y0 })            // 左
            :: band({ x = x1, y = y0 }, { x = w - x1, y = y1 - y0 })         // 右
            :: Nil)

    /// 帯 1 枚（幅か高さが 0 なら描かない）。
    def darkBand(at: Vec2.Vec2, size: Vec2.Vec2,
                 thickness: Float64): List[Render.PlacedItem] =
        if (size#x <= 0.0 or size#y <= 0.0) Nil
        else { at = at,
               item = Render.box(size, { r = 0.0f32, g = 0.0f32, b = 0.0f32 }, zVeil())
                   |> Render.blended(DrawCmd.BlendMode.Multiply)
                   |> Render.fade(Float64.truncateToFloat32(thickness)) } :: Nil

    def clampTo(lo: Float64, hi: Float64, v: Float64): Float64 =
        Float64.max(lo, Float64.min(hi, v))

    /// 灯りのにじみ。懐中電灯が点いているあいだだけ、円のふちに暖色が乗る。
    /// 穴の縁ぴったりで切ると光が唐突に途切れるので、ひとまわり大きく余す。
    def halo(w: World.World, center: Vec2.Vec2,
             radius: Float64): List[Render.PlacedItem] =
        let strength = haloOf(w);
        if (strength <= 0.0) Nil
        else {
            let scale = radius * 2.0 * Light.defaultHaloDiameterFactor()
                            / Glow.assets()#haloSourceSize;
            { at = center,
              item = Render.sprite(Glow.assets()#haloSprite, zVeil() + 1)
                  |> Render.tinted(w#theme#torch)
                  |> Render.fade(Float64.truncateToFloat32(strength))
                  |> Render.scaled(scale)
                  |> Render.blended(DrawCmd.BlendMode.Add) } :: Nil
        }

    /// 夜の空気。見えている円の中にも薄く掛かる闇で、素通しのままだと
    /// 床が昼間の色で明るく出てしまう（見える＝明るい、ではない）。
    def haze(w: World.World): List[Render.PlacedItem] =
        { at = { x = 0.0, y = 0.0 },
          item = Render.box({ x = World.width(), y = World.height() }, w#theme#dark, zVeil() - 1)
              |> Render.fade(Float64.truncateToFloat32(clamp01(w#kind#haze))) } :: Nil

    /// 見える円の中心。女の子の胸のあたり（足元だと前が見えず、頭だと足元が闇に沈む）。
    def sightCenter(w: World.World): Vec2.Vec2 =
        let corner = walkingCorner(w);
        { x = corner#x + World.tileSize() / 2.0,
          y = corner#y + World.tileSize() / 2.0 - frameH() / 4.0 }

    /// 見える円の半径（px）。マスで宣言したつまみをここで px に読み替える。
    /// 明かりが点いているあいだは、炎のゆらぎぶんだけ半径が呼吸する
    /// （まったく動かないと、光ではなく穴の空いた紙に見える）。
    def sightRadius(w: World.World): Float64 =
        let tiles = if (w#torchLit) w#kind#torchSight else w#kind#sight;
        let flick = if (w#torchLit)
                1.0 + 0.03 * (Curve.sine(0.6, 2.7, 0.0, w#elapsed)
                                  + Curve.sine(0.4, 6.1, 1.3, w#elapsed))
            else 1.0;
        Float64.max(World.tileSize(), tiles * World.tileSize() * flick)

    /// 灯りのにじみの強さ。懐中電灯が点いているあいだだけ暖色がふちに乗る
    /// （拾う前の 2 マスは「目が慣れて見えている」ぶんなので、光源の色は乗せない）。
    def haloOf(w: World.World): Float64 =
        if (w#torchLit) clamp01(w#kind#torchGlow) else 0.0

    def clamp01(v: Float64): Float64 =
        Float64.max(0.0, Float64.min(1.0, v))

    // ── 人魂（青白い光。闇の幕より上に描くので、暗い部屋でも自分だけは光っている） ──

    def soulSize(): Vec2.Vec2 = { x = 14.0, y = 16.0 }

    /// 炎のコマを送る間隔（秒）。短いほど忙しくメラメラする。
    def flameInterval(): Float64 = 0.11

    /// いま見せる炎のコマ。a→b→c を時刻で送るだけ（状態を持たないので巻き戻しに強い）。
    def flameFrame(w: World.World): String =
        let ticks = Float64.floor(w#elapsed / flameInterval())
            |> Float64.tryToInt32 |> Option.getWithDefault(0);
        List.nth(Int32.modulo(ticks, 3), "a" :: "b" :: "c" :: Nil)
            |> Option.getWithDefault("a")

    /// 人魂 1 つ。マスの真ん中に浮かんで上下にゆっくり揺れ、炎のコマが送られてメラメラ燃える。
    /// 光は加算で 2 重に置くので、そばの机や床もぼんやり照らされる。
    def soul(w: World.World): List[Render.PlacedItem] =
        match w#soul {
            case None    => Nil
            case Some(s) => {
                let t2 = World.tileSize() / 2.0;
                let corner = between(w, s#prev, s#cell, s#moveT);
                let bob = Curve.sine(1.6, 1.5, 0.0, w#elapsed);
                let center = { x = corner#x + t2, y = corner#y + t2 - 3.0 + bob };
                let at = { x = Float64.round(center#x - soulSize()#x / 2.0),
                           y = Float64.round(center#y - soulSize()#y / 2.0) };
                // 光は控えめに。煌々と照らすと提灯に見えるので、闇に負けるくらいでちょうどよい。
                let glow = List.append(
                    Render.glowAt(center, 30.0, w#theme#soul,
                        { alpha = 0.14, blend = DrawCmd.BlendMode.Add }, zSoulGlow()),
                    Render.glowAt(center, 12.0, w#theme#soul,
                        { alpha = 0.20, blend = DrawCmd.BlendMode.Add }, zSoulGlow() + 1));
                List.append(glow,
                    pxDraw(w, "hitodama", flameFrame(w), at, false, zSoul()))
            }
        }

    /// 2 つのマスのあいだを進み具合で分けた左上（1px の升目に載せる）。
    def between(w: World.World, start: Grid.Cell, goal: Grid.Cell, t: Float64): Vec2.Vec2 =
        let a = cellTopLeft(w, start);
        let b = cellTopLeft(w, goal);
        let u = clamp01(t);
        { x = Float64.round(a#x + (b#x - a#x) * u),
          y = Float64.round(a#y + (b#y - a#y) * u) }

    // ── 言葉（人魂は崩れた赤字・女の子は手書きの白い字） ──

    /// 言葉が出ているあいだの下帯と本文。窓の枠は描かない — 枠のある窓は「人の作った物」に
    /// 見えるので、声だけが暗がりに浮かぶほうが怖い。
    /// 話し手で字が変わる: 人魂は毛筆（既定フォント）の崩れた血の赤、女の子は油性マジックの
    /// 手書き（Fonts.Girl）でまっすぐな白。読み手が「いま誰が喋っているか」を字だけで分かる。
    def talk(ctx: App.ViewCtx, w: World.World): List[Render.PlacedItem] =
        if (not World.talking(w)) Nil
        else {
            let atlas = Fonts.atlasOf(ctx, Fonts.Font.Voice);
            let text = RichText.plainText(UiDialog.visibleBody(w#dialog));
            let band = { at = { x = 0.0, y = 166.0 },
                         item = Render.box({ x = World.width(), y = 48.0 }, w#theme#dark, zTalkVeil())
                             |> Render.fade(0.80f32) };
            let cue = if (UiDialog.lineDone(w#dialog)) waitCue(atlas, w) else Nil;
            let body = if (World.girlTalking(w))
                    girlLine(Fonts.atlasOf(ctx, Fonts.Font.Girl), w, text, 182.0)
                else spookyLine(atlas, w, text, 182.0);
            band :: List.append(body, cue)
        }

    /// 女の子の言葉。崩さずまっすぐ置く — 手書きの字そのものが人間くささなので、
    /// 人魂のような揺れも赤フチも足さない（足すと同じ声に見えてしまう）。
    def girlLine(atlas: FontAtlas, w: World.World, text: String,
                 baseY: Float64): List[Render.PlacedItem] =
        TextDraw.centered({ text = text, atlas = atlas, size = 12.0,
                            color = w#theme#paper, z = zTalkText() + 2,
                            centerX = World.width() / 2.0, y = baseY }) :: Nil

    /// 1 文字ずつ、大きさ・高さ・傾きをずらして置く。字の後ろに 1px ずらした暗い写しを重ねるので、
    /// 輪郭がにじんで「まっすぐ書けていない字」に見える。ずれは文字の並び順から決まるので、
    /// 同じ言葉なら同じ崩れ方をする（焼いた絵が毎回同じになる）。
    /// 上下のゆらぎだけ時刻で動く — 字が息をしているように見せるため。
    def spookyLine(atlas: FontAtlas, w: World.World, text: String,
                   baseY: Float64): List[Render.PlacedItem] =
        let face = w#theme#blood;
        let rim = ThemeDoc.darken(w#theme#blood, 0.32);
        let deep = ThemeDoc.darken(w#theme#blood, 0.80);
        let startX = (World.width() - TextDraw.width(text, atlas, 12.0)) / 2.0;
        let (_, items) = String.toList(text) |> List.zipWithIndex
            |> List.foldLeft((acc, entry) -> {
                let (x, sofar) = acc;
                let (i, ch) = entry;
                let glyph = Char.toString(ch);
                let size = 11.0 + Hash01.at(i, 23) * 2.6;
                let dy = (Hash01.at(i, 41) - 0.5) * 3.2
                    + Curve.sine(0.8, 1.9, Int32.toFloat64(i) * 0.8, w#elapsed);
                let tilt = (Hash01.at(i, 67) - 0.5) * 0.05;
                let at = { x = x, y = baseY + dy };
                let ink = (dx, dy2, color, z) ->
                    { at = { x = at#x + dx, y = at#y + dy2 },
                      item = Render.turned(tilt,
                          Render.textTinted(glyph, atlas, size, color, z)) };
                // 血の赤を 3 段に積む: 外側に黒に近い赤を四方 2px、内側に暗い赤を四方 1px、
                // いちばん上に字そのものの赤。同じ赤の濃淡だけで積むので白い縁が出ず、
                // 字は暗がりに沈んだまま輪郭だけがにじむ。
                let outerRim = ink(-2.0, 0.0, deep, zTalkText())
                    :: ink(2.0, 0.0, deep, zTalkText())
                    :: ink(0.0, -2.0, deep, zTalkText())
                    :: ink(0.0, 2.0, deep, zTalkText())
                    :: Nil;
                let innerRim = ink(-1.0, 0.0, rim, zTalkText() + 1)
                    :: ink(1.0, 0.0, rim, zTalkText() + 1)
                    :: ink(0.0, -1.0, rim, zTalkText() + 1)
                    :: ink(0.0, 1.0, rim, zTalkText() + 1)
                    :: Nil;
                let top = ink(0.0, 0.0, face, zTalkText() + 2);
                (x + TextDraw.width(glyph, atlas, size),
                 top :: List.append(innerRim, List.append(outerRim, sofar)))
            }, (startX, Nil));
        items

    /// 読み終えた合図（Z で次へ）。話し手の字の色から暗いほうへゆっくり明滅する。
    def waitCue(atlas: FontAtlas, w: World.World): List[Render.PlacedItem] =
        let pulse = Curve.tri(1.6, w#elapsed);
        let base = if (World.girlTalking(w)) w#theme#paper else w#theme#blood;
        TextDraw.centeredAt({ text = "▼", atlas = atlas, size = 9.0,
                              color = ThemeDoc.darken(base, pulse * 0.5),
                              z = zTalkText() + 1,
                              center = { x = World.width() / 2.0, y = 203.0 } }) :: Nil

    // ── 表紙と落下の幕（文言はすべて GameDoc から） ──

    def overlay(atlas: FontAtlas, w: World.World): List[Render.PlacedItem] =
        match w#phase {
            case World.Phase.Play  => Nil
            case World.Phase.Title =>
                List.append(overlayVeil(w#theme, w#theme#titleVeil), banner(atlas, w#theme,
                    { head = w#game#title, headSize = 20.0,
                      body = w#game#subtitle, hint = w#game#hint }))
            case World.Phase.Fallen =>
                List.append(overlayVeil(w#theme, w#theme#fallenVeil), banner(atlas, w#theme,
                    { head = w#game#fallen, headSize = 16.0,
                      body = "", hint = w#game#fallenHint }))
        }

    def overlayVeil(theme: ThemeDoc.Doc, alpha: Float64): List[Render.PlacedItem] =
        { at = { x = 0.0, y = 0.0 },
          item = Render.box({ x = World.width(), y = World.height() }, theme#dark, zOverlayVeil())
              |> Render.fade(Float64.truncateToFloat32(clamp01(alpha))) } :: Nil

    /// 見出し・一行・操作ヒントを画面の真ん中に積む。
    def banner(atlas: FontAtlas, theme: ThemeDoc.Doc,
               opts: { head = String, headSize = Float64, body = String, hint = String }): List[Render.PlacedItem] =
           TextDraw.centered({ text = opts#head, atlas = atlas, size = opts#headSize,
                               color = theme#paper, z = zOverlayText(),
                               centerX = World.width() / 2.0, y = 84.0 })
        :: TextDraw.centered({ text = opts#body, atlas = atlas, size = 9.0,
                               color = ThemeDoc.darken(theme#paper, 0.25), z = zOverlayText(),
                               centerX = World.width() / 2.0, y = 122.0 })
        :: TextDraw.centered({ text = opts#hint, atlas = atlas, size = 8.0,
                               color = theme#candle, z = zOverlayText(),
                               centerX = World.width() / 2.0, y = 156.0 })
        :: Nil
}
