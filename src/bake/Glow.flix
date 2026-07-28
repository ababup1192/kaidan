// Glow — 手燭の「見える範囲」を作る 2 枚のテクスチャの画素の式（純粋）。
//
// 実機（assets/*.png を読む）と gallery の焼き（同じ式でその場に作る）が
// **同じ 1 か所**を見るための置き場。片方だけ焼き直して食い違う事故を止める。
//
//   glow_mask … Multiply 専用の穴あき暗幕。中心は素通し（＝見える）、縁は黒。
//   glow_halo … Add 専用の暖色のにじみ。灯りの色を穴のふちに乗せる。
//
// 名前と穴の広さは Light.defaultGlowAssets() の約束どおり（読む側と揃っていないと
// 見える半径がずれる）。減衰は smoothstep — 直線だと縞が見える。
mod Glow {

    /// 焼くテクスチャ 1 枚ぶん（Bakery.imagePngs / SoftRaster.writeRadialPng の両方が食べる形）。
    pub type alias Image = { name = String, side = Int32, pixelAt = (Int32, Int32) -> Int32 }

    /// 暗幕の一辺（px）。Light がここから「穴の実寸半径 = light#radius」を逆算するので、
    /// Light.defaultGlowAssets()#maskSourceSize と同じ値にすること。
    pub def maskSide(): Int32 = 512

    /// にじみの一辺（px）。同じく haloSourceSize と揃える。
    pub def haloSide(): Int32 = 256

    /// 素通しの穴が画像の半径に占める割合。**黒へ届くのは半径の 1/holeFrac 倍の所**なので、
    /// 大きいほど「くっきり見える円」の外の薄明かりが短くなる。
    /// 既定（Light.defaultGlowAssets の 0.5）だと薄明かりが半径の 2 倍まで伸びて、
    /// 2 マスのつもりが 4 マス先まで見える — 手燭の狭さを出すためここを上げてある。
    pub def holeFrac(): Float64 = 0.72

    /// この repo が焼いた 2 枚を指す参照（Light に渡す。焼く側と読む側で同じ値を見る唯一の口）。
    pub def assets(): Light.GlowAssets =
        { maskHoleFrac = holeFrac(), maskSourceSize = Int32.toFloat64(maskSide()),
          haloSourceSize = Int32.toFloat64(haloSide()) | Light.defaultGlowAssets() }

    /// 焼く 2 枚。名前は Light.defaultGlowAssets() のもの（実機の project.json とも同じ）。
    pub def images(): List[Image] =
        let assets = assets();
        { name = assets#maskSprite, side = maskSide(),
          pixelAt = (x, y) -> maskPixel(assets#maskHoleFrac, x, y) }
            :: { name = assets#haloSprite, side = haloSide(),
                 pixelAt = (x, y) -> haloPixel(x, y) }
            :: Nil

    def maskPixel(holeFrac: Float64, x: Int32, y: Int32): Int32 =
        let t = RadialGlow.normalizedRadius(maskSide(), x, y);
        RadialGlow.maskPixel(u -> RadialGlow.maskCurveWithHole(holeFrac,
            RadialGlow.smoothstepCurve, u), t)

    def haloPixel(x: Int32, y: Int32): Int32 =
        let t = RadialGlow.normalizedRadius(haloSide(), x, y);
        RadialGlow.haloPixel(RadialGlow.smoothstepCurve, t)
}
