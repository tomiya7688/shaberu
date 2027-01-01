# 引き継ぎ（2027-01-01 時点）

## 現状
- `main` が最新（`dev` と同じ）。テスト: 単体297件と結合テストは失敗0。
- テスト: `godot --headless --import` の後に `godot --headless -s tests/run_tests.gd` と `tests/run_integration.gd`。
- ビルド: `scripts/build.sh debug`。残りの作業は `docs/roadmap.md`。

## 依頼者の決定
- 操作: あ=小ジャンプ、ん=大ジャンプ、お=しゃがむ、や=反転、え=止まる。製品版にキーボード操作は無し。
- 進め方は効率優先。小さな作業は直接行う。サブエージェントを使う場合のモデルは haiku。
- リポジトリは開発中は公開、開発終了後に非公開。

## 直近の作業: 主人公の見た目
- 女の子（既定）とロボ（切り替え可）。64x64、斜め右向き。左向きはゲーム側で反転。
- 生成スクリプト: `art/girl/source.py`、`art/robo/source.py`。依頼者のドット絵エディタ tomiya7688/dot_editor の Python API を使う。
- 女の子の元絵は `art/girl/reference.webp`（公開前に扱いを確認。ゲーム本体には含まれない）。
- 依頼者の直近の指摘と対応: 口は赤にせず線だけ、輪郭は1色に統一（対応済み、返事待ち）。
- 依頼者の好み: 元絵をよく見る、目と口は小さめ、頬は薄め、横の髪は顔より手前、向きが分かること。

## 未確認・保留
- 実際の人の声とマイクでの動作、Windows と Android の起動は未確認（実機が必要）。
- 登録なしの認識は精度が低く（約18%）、改良は新しいデータが手に入るまで停止。実験は `task/model`、`trial/neural`、`archive/local-work` ブランチ。
- アプリ名「しゃべる」と ID `com.tomiya7688.shaberu` は仮。
