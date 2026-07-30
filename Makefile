# ゲーム開発の入口。
#   make run    … ゲームを起動する（窓が開く）
#   make debug  … 保存即反映(watchFile)と F8、デバッグ HTTP(7777)を有効にして起動
#                 (POST /scene で走行中のゲームにイベントシーンを演じさせられる)
#   make test   … テストを実行する
#   make check  … 型検査だけ走らせる（一番速い確認）
#   make bake   … ギャラリー PNG を焼く（決定的。先に palette を作り直す）
#   make palette … Studio 用の色の写し(assets/kaidan.palette.json)を作り直す
#   make glow   … 手燭の見える範囲のテクスチャ(assets/glow_*.png)を焼き直す
#   make music  … 音楽室のピアノ(月光・鍵盤の叩きつけ)を楽譜から焼く
#                 (assets/kaidan.music.json → assets/sfx/moonlight.wav / slam.wav)
#   make lint-font … 画面に出す字がフォントで描けるか検査する（空のグリフを見張る）
#   make analyze-sfx … 録音素材（assets/sfx/source/）を分析して音の記述
#                      (assets/kaidan.sfx.json) を作り直す（要 numpy・ffmpeg）
#   make bench  … 焼いた絵と音を golden とバイト比較する
#   make golden … いまの gallery と assets/sfx を golden として祝福する
#   make atelier-preview … atelier/ の候補と assets/ の現行を debug/atelier/ に焼く
#   make font-candidates … atelier/fonts/*.ttf の候補を女の子の言葉の見本で debug/fonts/ に焼く
#   make cutscene … イベントシーン(assets/*.cutscene.json)を debug/cutscene/ に焼く
#   make cutscene-watch … 脚本の保存を見張って焼き直す(編集ループ用)
#   make cutscene-server … 常駐の焼き係(2 回目からは秒単位。curl で頼む)
#   make cutscene-grid … 各部屋を座標定規つきで debug/cutscene/grid/ に焼く
#   make hosts  … 焼き係(cutscene 8792 / sfx 8791)をまとめて起こす(冪等・非ブロッキング)。
#                 Studio の自動起動もこれを撃つ。止めるのは make hosts-stop。
#                 放置 10 分で自分からも消える(BakeService)。
#
# Flix コンパイラはエンジンリポの bin/flix ラッパ経由で呼ぶ（devbox shell の外でも動く）。
# ラッパが nix store の flix.jar 解決と JVM フラグ（-XstartOnFirstThread、test/Bake の
# headless）を面倒みるので、ここでは素の $(FLIX) を呼ぶだけでよい。
# エンジンの場所が違うときは `make run ENGINE=/path/to/flix_game_engine` で上書きする。
ENGINE ?= /Users/abab/Desktop/flix_game_engine
FLIX   := $(ENGINE)/bin/flix

.PHONY: run debug test build check bake glow music gallery-sounds bake-server bench golden atelier-preview font-candidates palette lint-font analyze-sfx cutscene cutscene-watch cutscene-server cutscene-grid hosts hosts-stop

run:
	$(FLIX) run

# デバッグ HTTP の口も一緒に開ける（DEBUG_HTTP_PORT）。project.json の performUrl
# （http://127.0.0.1:7777/scene）と同じ番号を明示する — 宣言と実物がずれない。
#   curl -X POST 'http://127.0.0.1:7777/scene?file=assets/prologue.cutscene.json&from=3'
DEBUG_HTTP_PORT ?= 7777

debug:
	DEBUG=true DEBUG_HTTP_PORT=$(DEBUG_HTTP_PORT) $(FLIX) run

test:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) test

build:
	$(FLIX) build

check:
	$(FLIX) check

lint-font:
	python3 tools/lint-font.py

# 記述（kaidan.sfx.json）は生成物。素材や切り出し秒数を変えたらここで作り直す。
# WAV へ焼くのは Flix 側（make bake の SfxBake）で、こちらは分析だけ。
analyze-sfx:
	/opt/homebrew/bin/python3 tools/sfx-analyze.py

# 音楽室から漏れてくるピアノ（月光・鍵盤の叩きつけ）を楽譜から焼く。
# 効果音（SfxBake）と分けてある — こちらは十万サンプルあって焼くのに数秒かかるので、
# つまみを触るたびに焼き直す SfxBake の道には乗せない。
music:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint MusicBake.all

palette:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint Palette.write

# 手燭の見える範囲を作る 2 枚（穴あき暗幕・暖色のにじみ）。決定的な生成物なので
# 画素の式（src/bake/Glow.flix）を触ったときだけ焼き直せばよい。
glow:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint GlowBake.all


bake: palette
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint Bake.all

# 音だけを焼き直す。Studio の「焼き直す」から呼ばれる —
# 絵まで焼くと待ち時間が長く、つまみを詰める手が止まる。
gallery-sounds:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint SfxBake.all

# 常駐の焼き係。エディタが立ち上げっぱなしにして「この値で焼いて」と頼む口。
# 立ち上げ（コンパイル + JVM）が 1 回で済むので、2 回目以降は合成の時間だけになる。
# 画面もフォントもテクスチャも持たないので、ゲーム本体よりずっと軽い。
# 10 分放置すると自分から終わる（BakeService）。
# メモリの上限は掛けない: flix run は同じ JVM でコンパイルもするので、
# 焼くのに十分な上限でもコンパイラが窒息する（上限を掛けるならビルド済みの成果物に）。
bake-server:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint SfxPreview.main

# 音も絵と同じくバイト比較する。bakeSet は乱数を持たない(番号のハッシュだけ)ので、
# 焼き直せば必ず同じバイトになる — 形づけ(SfxShape)を触ったのに音を変えたつもりが無い、
# という取り違えはここで止まる。
bench: bake
	@ok=1; for f in gallery/*.png; do \
		name=$$(basename $$f); \
		if cmp -s $$f golden/$$name; then echo "bench OK: $$name"; \
		else echo "bench DIFF: $$name"; ok=0; fi; \
	done; \
	for f in assets/sfx/*.wav; do \
		name=$$(basename $$f); \
		if cmp -s $$f golden/sfx/$$name; then echo "bench OK: sfx/$$name"; \
		else echo "bench DIFF: sfx/$$name"; ok=0; fi; \
	done; [ $$ok -eq 1 ]

golden:
	cp gallery/*.png golden/
	mkdir -p golden/sfx && cp assets/sfx/*.wav golden/sfx/
	@echo "blessed: golden/*.png and golden/sfx/*.wav updated"

font-candidates:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint Bake.fontCandidates

atelier-preview:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint Bake.atelier

# イベントシーン(assets/*.cutscene.json)を debug/cutscene/ に GIF＋コマ別 PNG で焼く
# (golden の外。脚本を保存 → 焼く → 目視、の編集ループ用)。
# 1 本だけ焼くなら: make cutscene FILE=assets/prologue.cutscene.json
cutscene:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" CUTSCENE_FILE="$(FILE)" \
	  $(FLIX) run --entrypoint CutsceneBake.all

# 常駐のイベントシーン焼き係(SfxPreview の bake-server と同じ流儀)。
# 立ち上げ(コンパイル + JVM + フォント/アトラスの仕度)が 1 回で済むので、
# 2 回目からは演じて焼く時間だけ = 秒単位で編集ループが回る。10 分放置で自分から終わる。
# 使い方:
#   make cutscene-server &   # 立ち上げ(初回は分の単位。listening が出たら準備完了)
#   curl -X POST 'http://127.0.0.1:8792/cutscene?file=assets/prologue.cutscene.json'
#   curl -X POST 'http://127.0.0.1:8792/cutscene'   # 全シーン
#   curl -X POST 'http://127.0.0.1:8792/cutscene?file=…&draft=1'   # 下書き(等倍+粗い間引き。debug/cutscene/draft/ へ)
#   curl -X POST 'http://127.0.0.1:8792/cutscene/frame?file=…&cut=3'   # カット 3 の最初の拍を PNG 1 枚
# 応答は {"baked":[{"gif":…,"frames":…,"pngFrames":…,"stride":…,"draft":…,"notes":[…]}]}
# (notes = 飛ばしたカットの報せ)。/cutscene/frame は {"png":…,"cut":…,"notes":[…]}。
# ポートは CUTSCENE_PORT で変えられる(既定 8792)。
cutscene-server:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint CutscenePreview.main

# 各部屋を座標定規つき(上端に x・左端に y の数字)で debug/cutscene/grid/ に焼く。
# 脚本の start / at のマスを数える下敷き(golden の外)。
cutscene-grid:
	JAVA_TOOL_OPTIONS="-Djava.awt.headless=true" $(FLIX) run --entrypoint CutsceneBake.grid

# 焼き係(常駐サーバ)をまとめて起こす(冪等・非ブロッキング)。
# /health への疎通が無い係だけ nohup で起こし、すぐ戻る — 起動完了は待たない
# (初回はコンパイル込みで分の単位。debug/*.log に listening が出たら準備完了)。
# Studio の bakeCmd もこれを撃つ(冪等なので毎回撃ってよい)。
# 止めるのは make hosts-stop。放置 10 分で自分からも消える(BakeService)。
CUTSCENE_PORT ?= 8792
SFX_PORT      ?= 8791

hosts:
	@mkdir -p debug
	@if curl -s -m 1 "http://127.0.0.1:$(CUTSCENE_PORT)/health" > /dev/null 2>&1; then \
	  echo "cutscene 焼き係: 既に稼働中 (port $(CUTSCENE_PORT))"; \
	elif pgrep -qf "make cutscene-server" 2>/dev/null; then \
	  echo "cutscene 焼き係: 起こし中 (コンパイル待ち。debug/cutscene-server.log 参照)"; \
	else \
	  CUTSCENE_PORT=$(CUTSCENE_PORT) nohup $(MAKE) cutscene-server > debug/cutscene-server.log 2>&1 & \
	  echo "cutscene 焼き係: 起こした (port $(CUTSCENE_PORT))。準備完了は debug/cutscene-server.log の listening を待つ"; \
	fi
	@if curl -s -m 1 "http://127.0.0.1:$(SFX_PORT)/health" > /dev/null 2>&1; then \
	  echo "sfx 焼き係: 既に稼働中 (port $(SFX_PORT))"; \
	elif pgrep -qf "make bake-server" 2>/dev/null; then \
	  echo "sfx 焼き係: 起こし中 (コンパイル待ち。debug/bake-server.log 参照)"; \
	else \
	  BAKE_PORT=$(SFX_PORT) nohup $(MAKE) bake-server > debug/bake-server.log 2>&1 & \
	  echo "sfx 焼き係: 起こした (port $(SFX_PORT))。準備完了は debug/bake-server.log の listening を待つ"; \
	fi

# 焼き係を止める。ポートで LISTEN しているプロセスを特定して kill する。
hosts-stop:
	@for p in $(CUTSCENE_PORT) $(SFX_PORT); do \
	  pids=$$(lsof -ti:$$p 2>/dev/null); \
	  if [ -n "$$pids" ]; then kill $$pids && echo "port $$p: 止めた (pid $$pids)"; \
	  else echo "port $$p: 稼働なし"; fi; \
	done

# 脚本の保存を見張り、変わったファイルだけ焼き直す(2 秒ごとのポーリング。Ctrl-C で止める)。
# 検知は 2 秒だが、焼き直し 1 回はコンパイル込みで分の単位 — 待ちが要る。
cutscene-watch:
	@mkdir -p debug/cutscene/.stamp; while true; do \
	  for f in assets/*.cutscene.json; do \
	    b=$$(basename $$f); st="debug/cutscene/.stamp/$$b.sum"; s=$$(cksum "$$f"); \
	    if [ "$$s" != "$$(cat $$st 2>/dev/null)" ]; then \
	      echo "$$s" > "$$st"; $(MAKE) cutscene FILE="$$f"; fi; \
	  done; sleep 2; done
