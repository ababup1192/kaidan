// SceneNotes — 実機で演じ終えたイベントシーンの報せ（飛ばしたカットとその理由）を
// debug/scene-notes.log に書き出す窓口。bake は make cutscene の出力で報せるが、
// 実機（Director）で演じたときも同じ誤りが無音で消えないための両輪。
// 報せは Director.settle が World の sceneNotes に格納し、ここは書くだけ。
mod SceneNotes {

    /// 書き出し先。debug/ は .gitignore 済みの作業用置き場。
    pub def path(): String = "debug/scene-notes.log"

    /// 毎フレームのシステムから呼ぶ（ActiveDocs.step と同じ流儀）。報せが空なら黙り、
    /// 前回書いた物（World の sceneNotesWritten）と同じなら何もしない —
    /// シーンが誤りを残して終わった瞬間だけ実 IO が走る。書き込みの失敗は握り潰す
    /// （開発者向けの補助情報で、書けない環境でもゲーム本体を止める理由にならない）。
    pub def step(w: World.World): World.World \ Fs.FileWrite =
        let current = String.unlines(w#sceneNotes);
        if (List.isEmpty(w#sceneNotes) or current == w#sceneNotesWritten) w
        else {
            run {
                discard Fs.WriteFile.write({str = current}, path())
            } with Fs.WriteFile.runWithFileWrite;
            { sceneNotesWritten = current | w }
        }
}
