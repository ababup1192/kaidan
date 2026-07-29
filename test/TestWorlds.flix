// テストが使う World の組み立て（本番の Doc を読まずに、素通しのつまみで組む）。
mod TestWorlds {

    /// つまみが素通しの World（効果音のテスト用。間取りは既定の 1 部屋）。
    pub def neutral(): World.World =
        World.initial({
            game = GameDoc.defaults(),
            rooms = MapDoc.defaults() :: Nil,
            kind = KindDoc.defaults(),
            theme = ThemeDoc.defaults(), floor = FloorDoc.defaults(),
            sprites = PxSpriteDoc.empty(),
            terrain = TerrainDoc.defaults(),
            sfxTune = { master = 1.0, sounds = Map.empty() },
            scenes = Nil
        })

    /// 1 音のつまみだけを差し替えた World。
    pub def withTune(w: World.World, name: String,
                     f: SfxTuneDoc.Tune -> SfxTuneDoc.Tune): World.World =
        let tune = f(SfxTuneDoc.tuneOf(w#sfxTune#sounds, name));
        World.withSfxTune({ master = w#sfxTune#master,
                            sounds = Map.insert(name, tune, w#sfxTune#sounds) }, w)
}
