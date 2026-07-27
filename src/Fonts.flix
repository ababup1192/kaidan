// Fonts — このゲームが使う字の一覧。字を「誰の声か」で選べるようにするための層。
//
// エンジンは名前（文字列）でフォントを引く（project.json の fonts[].name）。文字列を
// 描画のあちこちに書くと綴り間違いが黙って既定フォントに倒れるので、ここで enum に閉じ込める。
// 字を増やすときに触るのは 3 か所だけ: project.json の fonts[]・この enum・Main の withFonts。
mod Fonts {

    /// 誰の字か。Voice = 語りと人魂の声（毛筆の古印体）、Girl = 女の子の声（油性マジックの手書き）。
    /// 人ならざる声は崩れた筆、女の子は子供の手書き — 字体そのもので話し手を分ける。
    pub enum Font with Eq, ToString {
        case Voice,
        case Girl
    }

    /// project.json の fonts[].name。Voice は既定フォントなので "default"。
    pub def nameOf(font: Font): String =
        match font {
            case Font.Voice => "default"
            case Font.Girl  => "girl"
        }

    /// 既定フォント以外の名前（Main の App.withFonts と bake が使う一覧）。
    /// ここに載っていない字は ViewCtx#fontOf で引いても既定フォントが返る。
    pub def extraNames(): List[String] =
        nameOf(Font.Girl) :: Nil

    /// 描くときの引き口。View は ctx#fontOf を直に呼ばず、必ずこれを通す。
    pub def atlasOf(ctx: App.ViewCtx, font: Font): FontAtlas =
        (ctx#fontOf)(nameOf(font))
}
