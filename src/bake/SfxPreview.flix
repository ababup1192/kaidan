// SfxPreview — 効果音の常駐する焼き係。エディタが「この値で焼いて」と頼むと、
// その場で 1 音だけ作り直して返す。
//
// なぜ常駐か: 焼き直しの待ちのほとんどは、毎回コンパイルして JVM を起こす時間だった。
// 立ち上げっぱなしにすれば、その待ちが最初の 1 回だけになり、以後は合成そのものの
// 時間（1 音ぶん）で済む。
//
// 焼くのはゲームと同じコード（SfxResynth）なので、**エディタで聴いた音と実機の音が同じ**。
// エディタ側に合成の写しを置くと、そちらが古びたときに黙って食い違う。
//
// 書き出す先は debug/sfx-preview/ — assets/sfx/ は正本（保存済みの Doc から焼いた物）で、
// 未保存のつまみで試聴しただけの音が正本を上書きしてはならない（bench の 34 件一致が崩れる）。
// 実機への反映は preview の仕事ではない: kaidan.sfxtune.json を保存すれば、走行中のゲームが
// 自分で焼き直して読み直す（Controls.applySfxTune → SfxBake.all + Audio.reloadAudio）。
// もし assets/sfx/ が汚れたら `make gallery-sounds` で正本（Doc）から焼き直せる。
mod SfxPreview {

    /// 1 音ぶんの頼まれごと: POST /sfx/preview?name=click
    /// 本文は、その音のつまみ（kaidan.sfxtune.json の 1 音ぶんと同じ形）。
    /// 応答は焼けた WAV そのもの。
    pub def main(): Unit \ IO =
        let port = BakeService.portFromEnv() |> Option.getWithDefault(8791);
        BakeService.serve(port, BakeService.idleSecondsFromEnv(), handle)

    def handle(req: BakeService.Request): BakeService.Reply \ IO =
        match (req#method, req#path) {
            case ("GET", "/health") =>
                BakeService.jsonReply(200, "{\"ok\":true,\"sounds\":${soundsJson()}}")
            case ("POST", "/sfx/preview") => preview(req)
            case _ =>
                BakeService.textReply(404, "text/plain; charset=utf-8", "not found\n")
        }

    def soundsJson(): String =
        World.soundNames() |> List.map(n -> "\"${n}\"") |> List.join(",") |> (s -> "[${s}]")

    /// 頼まれた 1 音を、渡されたつまみで焼き直して返す。
    /// 名前が分からない・記述が読めないときは、焼かずに理由を返す（常駐は死なせない）。
    def preview(req: BakeService.Request): BakeService.Reply \ IO =
        match Map.get("name", req#params) {
            case None => BakeService.textReply(400, "text/plain; charset=utf-8", "name が要ります\n")
            case Some(name) =>
                if (not List.memberOf(name, World.soundNames()))
                    BakeService.textReply(404, "text/plain; charset=utf-8", "知らない音: ${name}\n")
                else match (run { SfxDoc.load(SfxDoc.path()) } with Fs.FileRead.runWithIO) {
                    case None      =>
                        BakeService.textReply(500, "text/plain; charset=utf-8",
                            "${SfxDoc.path()} が読めません\n")
                    case Some(doc) => render(doc, name, req#body)
                }
        }

    /// WAV の書き出しは 0〜255 の並びで持つので、応答に載せる形（符号つき 1 バイト）へ写す。
    /// 128 以上は負の側へ回り込む（同じビット並びの別の読み方）。
    def toByteArray(bytes: List[Int32]): Array[Int8, Static] \ IO =
        let out = Array.empty(Static, List.length(bytes));
        bytes |> List.forEachWithIndex((i, b) -> {
            let v = Int32.bitwiseAnd(b, 0xFF);
            let signed = if (v >= 128) v - 256 else v;
            Array.put(Int32.tryToInt8(signed) |> Option.getWithDefault(0i8), i, out)
        });
        out

    /// 試聴用の書き置き場。assets/sfx/（正本）とは別 — 目聴・比較のために残すだけで、
    /// ゲームはここを読まない。
    def previewDir(): String = "debug/sfx-preview"

    /// 記述 + つまみ → WAV。debug の書き置き場へ焼いてから、そのバイト列を返す。
    def render(doc: SfxDoc.Doc, name: String, tuneJson: String): BakeService.Reply \ IO =
        let tune = SfxTuneDoc.tuneFromText(tuneJson);
        // 記述を借りている音（別名）は、借り元の記述を引く。
        let source = SfxBake.aliases()
            |> List.find(pair -> fst(pair) == name)
            |> Option.map(snd)
            |> Option.getWithDefault(name);
        match doc#sounds |> List.find(entry -> fst(entry) == source) {
            case None        =>
                BakeService.textReply(404, "text/plain; charset=utf-8",
                    "記述に無い音: ${source}\n")
            case Some(entry) => {
                let samples = SfxResynth.render(doc#sampleRate, doc#hop, tune, snd(entry));
                let cfg = { sampleRate = doc#sampleRate };
                let bytes = SfxSynth.wavBytes(cfg, samples);
                // bakeSet はディレクトリが無ければ作る（writeBytes は作らない）。
                SfxSynth.bakeSet(cfg, previewDir(), (name, samples) :: Nil);
                BakeService.bytesReply("audio/wav", toByteArray(bytes))
            }
        }
}
