// CutsceneBake — イベントシーンを画面なしで GIF ＋ コマ別 PNG に焼く（golden の外）。
// 実行: flix run --entrypoint CutsceneBake.all → debug/cutscene/<id>.gif と
//       debug/cutscene/frames/<id>/*.png（駒送りで細かく見る用）。
// 場面は Cutscene.frames が演じた World のコマ列そのもの — 実機と同じ規則を通った絵になる。
// 編集ループ: assets/*.cutscene.json を保存 → make cutscene → GIF を目視、を回す。
// Bakery.bakeGif を使わないのは、あちらにフォントを渡す口が無いから — 女の子の言葉が
// 既定フォント（毛筆）で焼かれて実機と食い違う。ここで renderToImageFonts を通して自作する。
mod CutsceneBake {
    import java.io.File

    /// assets/ のイベントシーンを全部 debug/cutscene/ に焼く。
    pub def all(): Unit \ IO =
        discard (new File("debug/cutscene")).mkdirs();
        let atlas = HeadlessFont.buildUiAtlas(Bake.ttf(), Bake.ttf());
        let (girlTex, girlEntry) = Bake.girlFont();
        let fonts = Map#{ girlTex => girlEntry };
        let w0 = Bake.loadWorld();
        let images = Bake.atlasImages(w0);
        let cfg = { texturePath = Bakery.imagePngs("debug", images)
                    | Bake.cfgOf("debug/cutscene", atlas, w0#theme#dark) };
        let texInfo = Bakery.imageTextureInfo(images);
        let ctx = App.viewCtxOfFonts(atlas, Bake.fontsOf(atlas, girlEntry#atlas), Bake.design());
        CutsceneDoc.paths() |> List.forEach(path -> {
            let doc = run { CutsceneDoc.load(path) } with Fs.FileRead.runWithIO;
            let frames = Cutscene.frames(doc, w0);
            bakeGifFonts(cfg, fonts, texInfo, ctx, frames, doc#id);
            println("baked: ${cfg#outDir}/${doc#id}.gif (${List.length(frames)} frames)")
        })

    /// コマ列を 1 コマおきに間引き（30fps → GIF の 15fps）、複数フォントで描いて
    /// GIF ＋ コマ別 PNG に焼く。Bakery.bakeGif の fonts 対応版（配管は同じ形）。
    def bakeGifFonts(cfg: Bakery.BakeConfig, fonts: Map[String, SoftRaster.FontEntry],
                     texInfo: String -> Option[GameEngine.TextureInfo],
                     ctx: App.ViewCtx, frames: List[World.World], name: String): Unit \ IO =
        let sampled = Bakery.every(2, frames);
        let shots = sampled |> List.map(w -> {
            let (drawables, polygons) = Render.drawWith(texInfo, View.frame(ctx, w));
            SoftRaster.renderToImageFonts(
                { drawables = drawables, polygons = polygons,
                  design = cfg#design, scale = cfg#scale, background = cfg#background,
                  texturePath = cfg#texturePath, fontTtf = cfg#fontTtf,
                  fontAtlas = cfg#fontAtlas,
                  outPath = "${cfg#outDir}/${name}.gif" },
                Nil, fonts)
        });
        GifEncoder.encodeWithFrames(shots, cfg#gifDelayMs,
            "${cfg#outDir}/${name}.gif", "${cfg#outDir}/frames/${name}")
}
