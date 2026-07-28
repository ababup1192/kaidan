// GlowBake — 手燭の見える範囲を作る 2 枚のテクスチャを焼く（決定的な生成物）。
//
// 「見える範囲」は穴あき暗幕（Multiply）で作る: 中心が素通しで、縁へ向かって
// なめらかに黒へ沈む 1 枚の絵を、光の位置に拡げて貼る（描くのは Light の仕事）。
// 画素ごとの箱を並べて円を作るやり方は取らない — 1 枚のクアッドで済むうえ、
// 階調が画素単位でなめらかになる。
//
// 焼いた PNG は project.json の textures[] が名前で読む（実機）。
// **同じ画素の式**を Bake の gallery でも使う（Glow.images）ので、
// 焼いた絵と gallery の絵が食い違わない。
//
//   make glow   … assets/glow_mask.png・assets/glow_halo.png を作り直す
mod GlowBake {

    /// 実機が読む PNG を書き出す（make glow）。
    pub def all(): Unit \ IO =
        Glow.images() |> List.forEach(image -> {
            let path = "assets/${image#name}.png";
            SoftRaster.writeRadialPng(image#side, (x, y) -> image#pixelAt(x, y), path);
            println("baked: ${path}")
        })
}
