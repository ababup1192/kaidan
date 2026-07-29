// エントリーポイント。Doc は App を組む前に読み、その値から初期 World を作る
// （壊れていても defaults で必ず起動する）。App の中でファイルを読むのは F1 の reloadOn と
// 保存検知（watchFile）だけ。外の世界に触れる処理（effect）は隠さず with で並べる。
//
// ゲーム 1 本の標準形は App.game の 1 レコードに宣言する — ここを読めばループの全体像
// （出発点 init・毎フレームの更新 update・描画 view・保存で読み直す Doc reloads）が掴める。
// update は「1 本の合成関数」: 複数のシステムを `w |> step |> confirm |> …` と中で繋いで渡す
// （繋ぎが Main に見えるのが教育的）。App.game の外側の口（reloadOn・onBakeRequest・withDebug）は
// 戻り値の App に従来どおり後ろから pipe で足す。

def main(): Unit \ IO =
    if (GameEngine.ensureMainThread()) ()
    else {
        run {
            let docs = Controls.loadDocs();
            App.game({
                init = World.initial(docs),
                // 毎フレーム: 入力で状態を進め → 決定キーを解釈し → 効果音のつまみを実機へ流し →
                // 表示中の Doc を名乗る。音量は音源の gain へ、音を作り替えるつまみは
                // 「変わった拍だけ焼き直して読み直す」ので、**つまみは全部保存で即反映**になる。
                // ActiveDocs.step だけ Fs.FileWrite を使うので、純粋な部品は checked_ecast で
                // 同じ効果行へそろえる（部品側の ef は {} のまま保つ）。ActiveDocs は
                // debug/active-docs.json に「表示中」を書くだけ（Studio のバッジ用・一覧が
                // 変わった瞬間だけ書くので無駄な IO は走らない）。
                // Director が先頭に立つ: イベントシーンの最中は入力を預かって脚本が
                // キャラクターを動かし、ふだんは Controls(歩く・決定)へ流す。
                // SceneNotes は演じ終えたシーンの報せ（飛ばしたカット）を
                // debug/scene-notes.log に書く（報せが変わった瞬間だけ・無音の fail-open にしない）。
                update = (f, w) ->
                    checked_ecast(Director.step(f, w))
                        |> (w1 -> checked_ecast(Director.confirm(f, w1)))
                        |> (w2 -> checked_ecast(Controls.applySfxTune(w2)))
                        |> (w3 -> checked_ecast(Controls.applyPiano(w3)))
                        |> (w4 -> SceneNotes.step(w4))
                        |> (w5 -> ActiveDocs.step(World.activeDocs(w5), w5)),
                view = (ctx, w) -> checked_ecast(View.frame(ctx, w)),
                // 保存即反映で読み直す Doc たち（各 1 本の watchFile に展開される）。
                // 部屋はファイルの数だけ並ぶので、表は Controls が組む。
                reloads = Controls.reloadTable()
            })
                // 以下は App.game の外側の高度な口（戻り値の App に後ろから pipe で足す）。
                // 前後の World から鳴らす音を導く（World は音を鳴らさない）。
                |> App.withAudio(worlds -> checked_ecast(AudioView.cues(worlds)))
                // 女の子の字（油性マジックの手書き）。宣言した名前だけが view の
                // ctx#fontOf で引ける — 名前の綴りは Fonts が一手に持つ。
                |> App.withFonts(Fonts.extraNames())
                // ドット絵は 1 枚のアトラスに焼いて名前で渡す。これがあると View の
                // PxSprite.drawQuad が効いて、1 体 = 1 クアッドで描ける（矩形の数が桁で減る）。
                |> App.withSpriteAtlases(w ->
                    { texture = World.atlasName(), key = World.atlasKey(w),
                      baked = w#pxAtlas } :: Nil)
                |> App.reloadOn(GameEngine.Key.F1, Controls.reloadAll)
                // 走行中の POST /bake（Studio の「焼いて」）は Bake.all と同じ実体を呼ぶ。
                |> App.onBakeRequest(Bake.allShots)
                // 走行中の POST /scene（Studio の「ここから演じて」）— 脚本を読み直し、
                // 指したカットから実機で演じ始める（project.json の performUrl の実体）。
                // /health は繋がりの確認だけ。どちらも中身は SceneRemote が持つ。
                |> App.onRequest("/scene", SceneRemote.scene)
                |> App.onRequest("/health", SceneRemote.health)
                |> App.withDebug(App.debugFromEnv())
                |> App.launch
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
    }
