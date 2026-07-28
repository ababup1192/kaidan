// ReloadCost — 「Doc を保存した拍に走る仕事」の重さを測る物差し（make reload-cost）。
//
// 保存即反映は気持ちよさが売りなので、**どの Doc がどれだけ画面を止めるか**を
// 数で持っておく。1 フレーム（60fps なら 16.7ms）を超える仕事は、保存のたびに
// カクつきとして見える。
mod ReloadCost {
    import java.lang.System

    /// 1 回ぶんの計測（名前と、走らせる仕事）。
    def measure(name: String, times: Int32, work: Unit -> Unit \ IO): Unit \ IO =
        let started = System.nanoTime();
        List.range(0, times) |> List.forEach(_ -> work());
        let elapsed = (System.nanoTime() - started) / 1000000i64;
        let each = elapsed / Int64.max(1i64, Int32.toInt64(times));
        println("${name}: ${each} ms / 回（${times} 回で ${elapsed} ms）")

    pub def all(): Unit \ IO =
        let docs = run { Controls.loadDocs() } with Fs.FileRead.runWithIO;
        let w = World.initial(docs);
        println("── 保存の拍に走る仕事（1 フレーム = 16.7ms を超えると目に見えて止まる）──");
        measure("kind を読み直す（手燭の広さ・闇の濃さ）", 20, () ->
            discard run { Controls.reloadKind(w) } with Fs.FileRead.runWithIO);
        measure("theme を読み直す（色票。ドット絵のアトラスを焼き直す）", 20, () ->
            discard run { Controls.reloadTheme(w) } with Fs.FileRead.runWithIO);
        measure("sprite を読み直す（ドット絵。同じくアトラスを焼き直す）", 20, () ->
            discard run { Controls.reloadSprites(w) } with Fs.FileRead.runWithIO);
        measure("部屋を読み直す（13 枚まとめて）", 20, () ->
            discard run { Controls.reloadRooms(w) } with Fs.FileRead.runWithIO);
        measure("効果音を焼き直す（sfxtune のうち音を作り替えるつまみ）", 3, () ->
            SfxBake.all())
}
