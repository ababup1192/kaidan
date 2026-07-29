// SceneRemote — 走っているゲームに「この脚本を・このカットから演じて」と頼む口
// （デバッグ HTTP のゲーム登録ルート。project.json の performUrl が指す先）。
//
//   curl -X POST 'http://127.0.0.1:7777/scene?file=assets/prologue.cutscene.json&from=3'
//
// 脚本は**頼まれるたびにディスクから読み直す**（保存 → 頼む、で必ず最新が演じられる。
// CutsceneDoc.load の fail-open をそのまま使う）。演じ方は一切書かない —
// 実機の再生は Director の仕事で、ここはクエリを解いて Director へ渡すだけ
// （bake（make cutscene）と実機が同じ SceneSeq / Cutscene.perform を回す形は崩さない）。
//
// 応答はエンジンが決める（App.onRequest の約束）: Ok なら "ok"、Err なら "error: 理由"
// を text/plain で返す（どちらも HTTP 200）。だから「頼みが通ったか」は本文の頭で分かる。
// 演じ始めたあとに残る報せ（範囲外の from・飛ばしたカット）は debug/scene-notes.log へ
// 流れる（SceneNotes.step）— 応答に載らないぶん、無音にはしない。
mod SceneRemote {

    /// POST /scene: 脚本 file をカット from（1 始まり・省略は 1）から演じ始める。
    /// 進行中のシーンがあれば捨てて差し替わる（頼んだ人が見たいのは新しいシーンだから）。
    /// 読めない脚本・カットの無い脚本は Err で即座に報せる — 何も起きない「無音の成功」に
    /// してしまうと、パスの打ち間違いが画面の前で分からない。
    pub def scene(params: Map[String, String],
                  w: World.World): Result[String, World.World] \ Fs.FileRead =
        match Map.get("file", params) {
            case None => Err("file= に脚本のパスが要る"
                             + "(例: /scene?file=assets/prologue.cutscene.json&from=3)")
            case Some(path) =>
                let doc = CutsceneDoc.load(path);
                if (List.isEmpty(doc#cuts))
                    Err("${path} は読めないか、カットが 1 つも無い(パスと JSON を確かめて)")
                else
                    Ok(Director.beginAt(doc, cutNumber(params), w))
        }

    /// GET /health: 繋がりの確認だけの口（Studio の起こし待ちが叩く）。
    /// World には触らない — 生きているなら "ok" が返る、それだけの合図。
    pub def health(_params: Map[String, String],
                   w: World.World): Result[String, World.World] \ Fs.FileRead =
        checked_ecast(Ok(w))

    /// from= の読み方。省略も、数でない綴りも「頭から」に倒す（1）。
    /// 範囲外の数はここでは直さない — 端へ寄せて報せを残すのは Director.beginAt の仕事。
    def cutNumber(params: Map[String, String]): Int32 =
        Map.get("from", params)
            |> Option.flatMap(Int32.fromString)
            |> Option.getWithDefault(1)
}
