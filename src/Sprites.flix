// Sprites — ドット絵の束。どのファイルを読むかの一覧と、束を 1 つの Doc に畳む操作。
// 絵は「どこに出るか」で分けてある — キャラは chars、持ち物は items、
// 2 種以上の部屋で使い回す造作と廊下のものは hall、1 つの部屋にしか出ない調度は
// その部屋の名前のファイル（classroom / musicroom / chemroom / library）へ。
// ファイル自体を足すときは paths() に 1 行足す — それだけで起動時の読み込み・
// 保存即反映（watchFile）・F1 の一括リロード・Studio の「表示中」バッジの全部に載る。
mod Sprites {

    /// 読むドット絵のファイル一覧（並び順が Studio の一覧の順にもなり、
    /// 名前の衝突の勝ち負けも決める — 先が勝つ）。
    pub def paths(): List[String] =
        "assets/hall.sprite.json"
            :: "assets/classroom.sprite.json"
            :: "assets/musicroom.sprite.json"
            :: "assets/chemroom.sprite.json"
            :: "assets/library.sprite.json"
            :: "assets/items.sprite.json"
            :: "assets/chars.sprite.json"
            :: Nil

    /// 全部読んで 1 つの Doc に畳む。1 枚が壊れていてもその 1 枚だけ empty へ倒れる
    /// （PxSpriteDoc.load が fail-open）ので、残りのファイルの絵はそのまま描ける。
    pub def load(): PxSpriteDoc.Doc \ Fs.FileRead =
        paths() |> List.map(PxSpriteDoc.load) |> merge

    /// 束を 1 つに畳む（純粋）。legend（文字 → 意味色キー）と sprites（名前 → 1 体）を
    /// 重ね、同じ文字・同じ名前がぶつかったら **paths() で先に並ぶファイルが勝つ**
    /// （Map.union は左優先）。version / note は先頭ファイルのものを名乗る。
    pub def merge(docs: List[PxSpriteDoc.Doc]): PxSpriteDoc.Doc =
        match docs {
            case Nil          => PxSpriteDoc.empty()
            case head :: tail =>
                tail |> List.foldLeft((acc, doc) ->
                    { legend = Map.union(acc#legend, doc#legend),
                      sprites = Map.union(acc#sprites, doc#sprites) | acc }, head)
        }
}
