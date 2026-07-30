// Controls — 入力の解釈（純粋）。キーは InputMap の表で「操作の意図」に写してから解釈する。
// 操作は「歩く」（←→↑↓ / WASD。押しっぱなしで歩き続ける）と
// 「はじめる・やり直す」（Z / Enter / Space。押した瞬間だけ）の 2 つだけ。
// Doc の保存即反映（watchFile）と F1 一括リロードの読み直しもここに置く。
mod Controls {
    use GameEngine.Key

    /// 歩く向きの表（押している間ずっと効く）。矢印と WASD は同じ意図。
    /// 同時押しは表の順で先勝ち — 斜めは無い（Dir4 の世界）。
    def moveTable(): InputMap.Table[Dir4.Dir4] =
           (Key.Left,  Dir4.Left)  :: (Key.A, Dir4.Left)
        :: (Key.Right, Dir4.Right) :: (Key.D, Dir4.Right)
        :: (Key.Up,    Dir4.Up)    :: (Key.W, Dir4.Up)
        :: (Key.Down,  Dir4.Down)  :: (Key.S, Dir4.Down)
        :: Nil

    /// 決定（はじめる・やり直す）の表（押した瞬間だけ効く）。
    def confirmTable(): InputMap.Table[Unit] =
        (Key.Z, ()) :: (Key.Enter, ()) :: (Key.Space, ()) :: Nil

    /// 毎フレームのシステム: 時計と歩みを進める。向きは「押している間ずっと」拾うので、
    /// 押しっぱなしなら 1 マス渡り終えた拍でそのまま次の一歩へ続く。
    pub def step(frame: App.Frame, w: World.World): World.World =
        World.step(List.head(InputMap.held(moveTable(), frame)), frame#dt, w)

    /// 毎フレームのシステム: 決定キーの解釈（表紙では歩き出す・落ちたあとはやり直す）。
    pub def confirm(frame: App.Frame, w: World.World): World.World =
        match InputMap.firstTap(confirmTable(), frame) {
            case Some(_) => World.confirm(w)
            case None    => w
        }

    // ── Doc の読み込み・読み直し（watchFile / F1） ──

    /// 起動時と bake が同じ形で読む Doc の束。
    pub def loadDocs(): World.Docs \ Fs.FileRead =
        { game = GameDoc.load(GameDoc.path()),
          rooms = Rooms.load(),
          kind = KindDoc.load(KindDoc.path()),
          theme = ThemeDoc.load(ThemeDoc.path()),
          floor = FloorDoc.load(FloorDoc.path()),
          sprites = Sprites.load(),
          terrain = TerrainDoc.load(World.terrainPath()),
          sfxTune = SfxTuneDoc.load(SfxTuneDoc.path()),
          scenes = CutsceneDoc.paths() |> List.map(CutsceneDoc.load) }

    /// 部屋はどの 1 枚が保存されても束ごと読み直す（出口の行き先が always 解決するように）。
    pub def reloadRooms(w: World.World): World.World \ Fs.FileRead =
        World.withRooms(Rooms.load(), w)

    /// イベントシーンの束を読み直す（どの脚本が保存されても束ごと — 部屋と同じ流儀）。
    pub def reloadScenes(w: World.World): World.World \ Fs.FileRead =
        World.withScenes(CutsceneDoc.paths() |> List.map(CutsceneDoc.load), w)

    pub def reloadGame(w: World.World): World.World \ Fs.FileRead =
        World.withGame(GameDoc.load(GameDoc.path()), w)

    pub def reloadKind(w: World.World): World.World \ Fs.FileRead =
        World.withKind(KindDoc.load(KindDoc.path()), w)

    pub def reloadTheme(w: World.World): World.World \ Fs.FileRead =
        World.withTheme(ThemeDoc.load(ThemeDoc.path()), w)

    pub def reloadFloor(w: World.World): World.World \ Fs.FileRead =
        World.withFloor(FloorDoc.load(FloorDoc.path()), w)

    /// ドット絵はどの 1 枚が保存されても束ごと読み直す（部屋と同じ流儀 — 名前の衝突の
    /// 勝ち負けが並び順で決まるので、1 枚だけ差し替えると畳み方が崩れる）。
    pub def reloadSprites(w: World.World): World.World \ Fs.FileRead =
        World.withSprites(Sprites.load(), w)

    pub def reloadTerrain(w: World.World): World.World \ Fs.FileRead =
        World.withTerrain(TerrainDoc.load(World.terrainPath()), w)

    pub def reloadSfxTune(w: World.World): World.World \ Fs.FileRead =
        World.withSfxTune(SfxTuneDoc.load(SfxTuneDoc.path()), w)

    /// 毎フレームのシステム: つまみを実機の音へ流す。
    /// 音量は音源の gain をいじるだけ。音を作り替えるつまみ（高さ・速さ…）は、
    /// 変わった拍だけ焼き直して音源に読み直させる — これで**全部のつまみが保存で即反映**になる。
    pub def applySfxTune(w: World.World): World.World \ (GameEngine.Audio + IO) =
        GameEngine.Audio.setMasterVolume(Float64.truncateToFloat32(World.masterVolume(w)));
        World.volumes(w) |> List.forEach(entry -> {
            let (name, gain) = entry;
            GameEngine.Audio.setVolume(name, Float64.truncateToFloat32(gain))
        });
        rebakeIfShapeChanged(w)

    /// 毎フレームのシステム: 音楽室のピアノの音量を実機へ流し、消えきったら止める。
    /// 鳴らし始めるのは AudioView（前後の World から導く）で、こちらは大きさと終わりだけ —
    /// 「鳴らす音の名前を並べる」口には音量も止める手段も無く、繰り返す音は自分では終わらないため。
    /// 音量は毎フレーム流す — 流れ出す拍の音量（0）もこれで実機に乗るので、頭から鳴らずに滲み出る。
    /// 止めるのは**消えきって、かつもう聞こえない所にいる**時だけ。聞こえる所で 0 のまま
    /// 止めてしまうと、近づき直しても AudioView は「もう聞こえていた」と見て鳴らし直さない。
    pub def applyPiano(w: World.World): World.World \ GameEngine.Audio =
        GameEngine.Audio.setVolume("moonlight", Float64.truncateToFloat32(w#pianoVolume));
        if (w#pianoVolume <= 0.0 and not World.pianoHeard(w))
            GameEngine.Audio.stopAudio("moonlight")
        else ();
        w

    /// 音を作り替えるつまみが変わっていたら、焼き直して実機に読み直させる。
    /// 出発点（sfxBaked = ""）でも 1 度走らせる — 起動時に Doc とファイルがずれていても
    /// 鳴る音が Doc に従う。焼くのは 4 音で 1 秒ほどなので、変わった拍だけなら手触りを損なわない。
    def rebakeIfShapeChanged(w: World.World): World.World \ (GameEngine.Audio + IO) =
        let want = World.sfxShapeFingerprint(w);
        if (want == w#sfxBaked) w
        else {
            SfxBake.all();
            World.soundNames() |> List.forEach(name ->
                GameEngine.Audio.reloadAudio(name, World.soundPath(name)));
            { sfxBaked = want | w }
        }

    /// 保存即反映で読み直す Doc たち（Main の App.game の reloads に渡す）。
    /// 部屋・脚本・ドット絵はファイルの数だけ watchFile を張り、どれが保存されても束ごと読み直す。
    pub def reloadTable(): List[(String, World.World -> World.World \ Fs.FileRead)] =
        List.flatten(
               (CutsceneDoc.paths() |> List.map(p -> (p, reloadScenes)))
            :: (Rooms.paths() |> List.map(p -> (p, reloadRooms)))
            :: (Sprites.paths() |> List.map(p -> (p, reloadSprites)))
            :: (  (GameDoc.path(), reloadGame)
               :: (KindDoc.path(), reloadKind)
               :: (ThemeDoc.path(), reloadTheme)
               :: (FloorDoc.path(), reloadFloor)
               :: (World.terrainPath(), reloadTerrain)
               :: (SfxTuneDoc.path(), reloadSfxTune)
               :: Nil)
            :: Nil)

    /// F1: Doc を全部読み直す。
    pub def reloadAll(w: World.World): World.World \ Fs.FileRead =
        w |> reloadRooms |> reloadScenes |> reloadGame |> reloadKind |> reloadTheme |> reloadFloor |> reloadSprites
          |> reloadTerrain |> reloadSfxTune
}
