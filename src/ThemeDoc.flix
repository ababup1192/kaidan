// ThemeDoc — kaidan.theme.json（色票）の宣言ドキュメント層と、ドット絵・地形の意味色キーを
// 実色に解決する resolver。派生色（木目の筋・板壁の上端・穴のふち・髪のつや）は基準色から導く
// （導出できる値は Doc に置かない）。fail-open: 読めない・壊れているときは defaults() へ倒す。
mod ThemeDoc {
    use Util.Json.Json

    /// 画面の色票と幕の暗さ。dark = 光の届かない闇（背景）、floor = 床板、wall = 板壁、
    /// pit = 穴の底、water = 水槽の水、plant = 草木の緑、candle = 灯りの暖色（掛け時計の真鍮・画面の文言）、torch = 懐中電灯の光の色、torchShell = 懐中電灯の本体の赤（先の黒い筒はここから暗くして導く）、
    /// paper = 文字の明るい色、ink = 輪郭と瞳、
    /// hair / skin / dress / ribbon = 女の子のドット絵の色、board = 黒板の面、
    /// deskTop / deskPipe = 児童机の天板の橙と脚の青灰（明暗はここから導く）、
    /// podiumTop / podiumFrame = 教卓の天板の木と黒い枠（白い面は paper から導く）、
    /// soul = 人魂の炎の芯（青白い光。灯りにも使う）、soulFlame = 炎の縁の濃い青、
    /// blood = 人魂の言葉の赤（フチはここから暗くして導く）、
    /// titleVeil / fallenVeil = 表紙・落下画面の幕の暗さ（0〜1）。
    pub type alias Doc = {
        version = Int32,
        dark = Color,
        floor = Color,
        wall = Color,
        pit = Color,
        candle = Color,
        torch = Color,
        torchShell = Color,
        paper = Color,
        ink = Color,
        hair = Color,
        skin = Color,
        dress = Color,
        ribbon = Color,
        board = Color,
        deskTop = Color,
        deskPipe = Color,
        podiumTop = Color,
        podiumFrame = Color,
        soulFlame = Color,
        water = Color,
        plant = Color,
        soul = Color,
        blood = Color,
        titleVeil = Float64,
        fallenVeil = Float64
    }

    pub def path(): String = "assets/kaidan.theme.json"

    def rgb(r: Float64, g: Float64, b: Float64): Color =
        { r = Float64.truncateToFloat32(r),
          g = Float64.truncateToFloat32(g),
          b = Float64.truncateToFloat32(b) }

    /// コード側の既定値（assets/kaidan.theme.json と同じ色から出発する）。
    pub def defaults(): Doc =
        { version = 1,
          dark   = rgb(0.031373, 0.027451, 0.047059),   // #08070c
          floor  = rgb(0.419608, 0.290196, 0.180392),   // #6b4a2e
          wall   = rgb(0.290196, 0.215686, 0.156863),   // #4a3728
          pit    = rgb(0.019608, 0.015686, 0.035294),   // #050409
          candle = rgb(1.000000, 0.819608, 0.541176),   // #ffd18a
          torch  = rgb(0.850980, 0.898039, 1.000000),   // #d9e5ff
          torchShell = rgb(0.721569, 0.152941, 0.152941),   // #b82727
          paper  = rgb(0.909804, 0.878431, 0.815686),   // #e8e0d0
          ink    = rgb(0.090196, 0.078431, 0.109804),   // #17141c
          hair   = rgb(0.200000, 0.172549, 0.235294),   // #332c3c
          skin   = rgb(0.909804, 0.768627, 0.658824),   // #e8c4a8
          dress  = rgb(0.862745, 0.847059, 0.894118),   // #dcd8e4
          ribbon = rgb(0.639216, 0.231373, 0.231373),   // #a33b3b
          deskTop = rgb(0.937255, 0.650980, 0.176471),   // #efa62d
          deskPipe = rgb(0.227451, 0.243137, 0.321569),   // #3a3e52
          soulFlame = rgb(0.098039, 0.333333, 0.976471),   // #1955f9
          podiumTop = rgb(0.917647, 0.670588, 0.368627),   // #eaab5e
          podiumFrame = rgb(0.235294, 0.196078, 0.164706),   // #3c322a
          board  = rgb(0.149020, 0.200000, 0.164706),   // #26332a
          water  = rgb(0.184314, 0.415686, 0.439216),   // #2f6a70
          plant  = rgb(0.290196, 0.470588, 0.250980),   // #4a7840
          soul   = rgb(0.658824, 0.878431, 1.000000),   // #a8e0ff
          blood  = rgb(0.541176, 0.011765, 0.011765),   // #8a0303
          titleVeil = 0.40,
          fallenVeil = 0.7 }

    /// テキストから Doc へ（fail-open）。色の表記（#rrggbb）は UiDoc.colorOf に委ねる。
    pub def fromJson(text: String): Option[Doc] =
        JsonCompat.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        { version = JsonCodec.intOr("version", d#version, root),
          dark   = colorOr(d#dark, "dark", root),
          floor  = colorOr(d#floor, "floor", root),
          wall   = colorOr(d#wall, "wall", root),
          pit    = colorOr(d#pit, "pit", root),
          candle = colorOr(d#candle, "candle", root),
          torch  = colorOr(d#torch, "torch", root),
          torchShell = colorOr(d#torchShell, "torchShell", root),
          paper  = colorOr(d#paper, "paper", root),
          ink    = colorOr(d#ink, "ink", root),
          hair   = colorOr(d#hair, "hair", root),
          skin   = colorOr(d#skin, "skin", root),
          dress  = colorOr(d#dress, "dress", root),
          ribbon = colorOr(d#ribbon, "ribbon", root),
          board  = colorOr(d#board, "board", root),
          deskTop = colorOr(d#deskTop, "deskTop", root),
          deskPipe = colorOr(d#deskPipe, "deskPipe", root),
          podiumTop = colorOr(d#podiumTop, "podiumTop", root),
          podiumFrame = colorOr(d#podiumFrame, "podiumFrame", root),
          soulFlame = colorOr(d#soulFlame, "soulFlame", root),
          water  = colorOr(d#water, "water", root),
          plant  = colorOr(d#plant, "plant", root),
          soul   = colorOr(d#soul, "soul", root),
          blood  = colorOr(d#blood, "blood", root),
          titleVeil = JsonCodec.floatOr("titleVeil", d#titleVeil, root),
          fallenVeil = JsonCodec.floatOr("fallenVeil", d#fallenVeil, root) }

    def colorOr(fallbackColor: Color, key: String, obj: Map[String, Json]): Color =
        Map.get(key, obj)
            |> Option.flatMap(json -> UiDoc.colorOf(Map.empty(), key, json) |> Result.toOption)
            |> Option.getWithDefault(fallbackColor)

    /// path の Doc を読む。読めない・壊れているときは defaults（fail-open）。
    pub def load(p: String): Doc \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(p) } with Fs.ReadFile.runWithFileRead;
        readResult
            |> Result.toOption
            |> Option.flatMap(fromJson)
            |> Option.getWithDefault(defaults())

    // ── 派生色と resolver ──

    /// 白に寄せる（つや・光の当たる面）。
    pub def lighten(c: Color, k: Float64): Color =
        Color.lighten(c, k)

    /// 黒に寄せる（陰・木目の筋）。
    pub def darken(c: Color, k: Float64): Color =
        Color.darken(c, k)

    /// 2 色のあいだを k で混ぜる。白へ寄せる lighten は彩度が抜けて濁るので、
    /// 髪のつやのような「暖かい光の当たった面」はこれで灯りの色へ寄せて作る。
    pub def blend(a: Color, b: Color, k: Float64): Color =
        let t = Float64.truncateToFloat32(k);
        { r = a#r + (b#r - a#r) * t,
          g = a#g + (b#g - a#g) * t,
          b = a#b + (b#b - a#b) * t }

    /// ドット絵・地形の意味色キー → 実色。未知のキーはマゼンタ（描き忘れが目に見える）。
    /// sock は「白い靴下」なので服より紙に近い色、frame* / dial / glass / canvas /
    /// board / chalk は木の枠と掛け物・机・黒板、soul* は人魂、wall* / pit* は kaidan.terrain.json の
    /// @参照が使う派生色 — どれも基準色から導く（導出できる値は Doc に置かない）。
    pub def resolver(doc: Doc, key: String): Color =
        match key {
            case "hair"       => doc#hair
            // 髪の明るい面は白でなく灯りの暖色へ寄せる（白へ寄せると彩度が抜けて濁る）。
            case "hairLight"  => blend(doc#hair, doc#candle, 0.35)
            case "hairShine"  => blend(doc#hair, doc#candle, 0.62)
            case "hairDeep"   => darken(doc#hair, 0.55)
            case "skin"       => doc#skin
            case "skinShade"  => darken(doc#skin, 0.16)
            case "blush"      => lighten(doc#ribbon, 0.45)
            case "eyeLight"   => doc#paper
            case "dress"      => doc#dress
            case "dressShade" => darken(doc#dress, 0.19)
            case "dressLight" => lighten(doc#dress, 0.75)
            case "ribbon"     => doc#ribbon
            case "sock"       => doc#paper
            case "shoe"       => doc#ribbon
            case "shoeShade"  => darken(doc#ribbon, 0.35)
            case "ink"        => doc#ink
            // 床板のディザ。板の上を明るく・下を暗く網掛けして、平らな面に丸みを出す。
            case "floorLit"    => lighten(doc#floor, 0.10)
            case "floorDim"    => darken(doc#floor, 0.16)
            // 板壁のざらつき。線を引かず、市松に置いた粒の明暗だけで質感を出す。
            case "wallGrit"    => darken(doc#wall, 0.22)
            case "wallGritLit" => lighten(doc#wall, 0.12)
            case "frame"      => lighten(doc#floor, 0.15)
            case "frameShade" => darken(doc#floor, 0.42)
            case "board"      => doc#board
            // 児童机は素材の色をそのまま使う。天板の橙と脚の青灰を基準に、明暗を導く。
            case "deskTop"       => doc#deskTop
            case "deskTopShade"  => darken(doc#deskTop, 0.24)
            case "deskTopDeep"   => darken(doc#deskTop, 0.56)
            case "deskPipe"      => doc#deskPipe
            case "deskPipeMid"   => lighten(doc#deskPipe, 0.20)
            case "deskPipeLit"   => lighten(doc#deskPipe, 0.35)
            case "deskPipeGlint" => lighten(doc#deskPipe, 0.62)
            case "deskPipeDeep"  => darken(doc#deskPipe, 0.38)
            // 教卓は白い金属板で囲われ、天板だけが木。白い面は紙の色から導く。
            case "podiumTop"        => doc#podiumTop
            case "podiumTopLit"     => lighten(doc#podiumTop, 0.22)
            case "podiumTopShade"   => darken(doc#podiumTop, 0.22)
            case "podiumFrame"      => doc#podiumFrame
            case "podiumPanel"      => lighten(doc#paper, 0.55)
            case "podiumPanelShade" => darken(doc#paper, 0.28)
            case "chalk"      => darken(doc#paper, 0.10)
            // 人魂の炎は縁が濃い青・芯が青白い。あいだの 2 段は縁と芯の混ぜで導く
            // （明度だけ動かすと青が濁って、燃えている色に見えない）。
            case "soulEdge"   => darken(doc#soulFlame, 0.30)
            case "soulFlame"  => doc#soulFlame
            case "soulMid"    => blend(doc#soulFlame, doc#soul, 0.45)
            case "soulGlow"   => blend(doc#soulFlame, doc#soul, 0.75)
            case "soulCore"   => doc#soul
            case "dial"       => darken(doc#paper, 0.18)
            case "glass"      => darken(doc#wall, 0.35)
            case "canvas"     => darken(doc#paper, 0.45)
            case "floor"      => doc#floor
            // 階段は床板と同じ木。段の面は明るく、蹴込みは暗く — 質感を床から導くので浮かない。
            case "step"       => lighten(doc#floor, 0.12)
            case "stepEdge"   => lighten(doc#floor, 0.34)
            case "stepFront"  => darken(doc#floor, 0.30)
            case "stepShade"  => darken(doc#floor, 0.55)
            case "shadow"     => doc#dark
            // 教室の物。木の物（ロッカー・棚）は床板と板壁から、白い物は紙から導く。
            case "wood"       => darken(doc#floor, 0.12)
            // 木目の筋は板の地とほとんど同じ明るさ。強く差をつけると迷彩に見える。
            case "woodGrain"  => lighten(doc#floor, 0.04)
            case "woodLight"  => lighten(doc#floor, 0.22)
            case "woodShade"  => darken(doc#floor, 0.45)
            case "steel"      => lighten(doc#ink, 0.42)
            case "steelShade" => lighten(doc#ink, 0.22)
            case "porcelain"  => lighten(doc#paper, 0.10)
            case "porcelainShade" => darken(doc#paper, 0.28)
            case "petal"      => lighten(doc#ribbon, 0.28)
            case "petalCore"  => doc#candle
            case "leaf"       => doc#plant
            case "leafLight"  => lighten(doc#plant, 0.28)
            // 水槽。水は基準色、深いところは暗く、ガラスの照りは明るく。魚は灯りの暖色。
            case "water"      => doc#water
            case "waterDeep"  => darken(doc#water, 0.42)
            case "waterLight" => lighten(doc#water, 0.30)
            case "gravel"     => darken(doc#paper, 0.55)
            case "weed"       => darken(doc#plant, 0.35)
            // 小魚は金魚の色（灯りの黄ではなく、赤みの強い橙）。
            case "fish"       => lighten(doc#ribbon, 0.26)
            case "fishFin"    => lighten(doc#ribbon, 0.50)
            // ピアノ。黒い漆は闇そのものではなく、わずかに浮かせて艶を出す。
            case "lacquer"    => lighten(doc#ink, 0.08)
            case "lacquerLit" => lighten(doc#ink, 0.30)
            case "lacquerDeep" => darken(doc#ink, 0.35)
            case "keyWhite"   => doc#paper
            case "keyShade"   => darken(doc#paper, 0.22)
            case "keyBlack"   => darken(doc#ink, 0.45)
            case "brass"      => darken(doc#candle, 0.25)
            // 肖像画。かつらと白髪は紙から、上着は墨から導く。
            case "wig"        => darken(doc#paper, 0.14)
            case "wigShade"   => darken(doc#paper, 0.38)
            case "coat"       => lighten(doc#ink, 0.12)
            case "coatLight"  => lighten(doc#ink, 0.28)
            case "candle"     => doc#candle
            case "torch"      => doc#torch
            case "torchBody"  => doc#torchShell
            case "torchHead"  => darken(doc#torchShell, 0.62)
            case "torchLens"  => lighten(doc#torch, 0.45)
            case "wall"       => doc#wall
            case "wallTop"    => lighten(doc#wall, 0.16)
            case "wallSide"   => darken(doc#wall, 0.10)
            case "wallShade"  => darken(doc#wall, 0.45)
            case "wallFront"  => darken(doc#wall, 0.24)
            case "pit"        => doc#pit
            case "pitRim"     => lighten(doc#floor, 0.55)
            case "pitShade"   => darken(doc#floor, 0.45)
            case _            => { r = 1.0f32, g = 0.0f32, b = 1.0f32 }
        }
}
