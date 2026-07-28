// Rooms — 廊下（部屋）の束。どのファイルを読むかの一覧と、id から 1 枚を引く操作。
// 部屋を足すときは assets/ に *.map.json を作り、paths() に 1 行足す — それだけで
// 起動時の読み込み・保存即反映（watchFile）・出口の行き先解決の全部に載る。
mod Rooms {

    /// 読む部屋のファイル一覧（並び順が Studio の一覧の順にもなる）。
    pub def paths(): List[String] =
        "assets/hall1.map.json"
            :: "assets/hall2.map.json"
            :: "assets/hall3.map.json"
            :: "assets/hall4.map.json"
            :: "assets/hall5.map.json"
            :: "assets/hall6.map.json"
            :: "assets/classroom.map.json"
            :: "assets/classroom2.map.json"
            :: "assets/classroom3.map.json"
            :: "assets/classroom4.map.json"
            :: "assets/musicroom.map.json"
            :: "assets/chemroom.map.json"
            :: "assets/library.map.json"
            :: Nil

    /// id で 1 枚を引く。id が無ければ None（呼び側が「移らない」に倒す）。
    pub def byId(rooms: List[MapDoc.Doc], id: String): Option[MapDoc.Doc] =
        List.find(room -> room#id == id, rooms)

    /// id で引き、無ければ束の先頭、それも無ければ既定の部屋（fail-open の 3 段）。
    pub def byIdOrFirst(rooms: List[MapDoc.Doc], id: String): MapDoc.Doc =
        match byId(rooms, id) {
            case Some(room) => room
            case None       => List.head(rooms) |> Option.getWithDefault(MapDoc.defaults())
        }

    /// 全部の部屋を読む。1 枚が壊れていてもその 1 枚だけ既定へ倒れる（MapDoc.load が fail-open）。
    pub def load(): List[MapDoc.Doc] \ Fs.FileRead =
        paths() |> List.map(MapDoc.load)
}
