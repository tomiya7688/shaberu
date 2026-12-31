# ローカル作業の保管（archive/local-work）

ゲーム本体は `main`。このブランチは作業環境にしか無かったものの控えで、マージしないこと。

## 中身
- `docs/koe-game/` 初期の文書
- `env/` 開発環境のセットアップ（`env-setup.sh` は環境に保存した版）
- `voice-data/` 認識の学習・評価スクリプト、候補の重み、評価レポート、アライメント
- `scratch-scripts/` 調査用の一時スクリプトと結果

## 入っていないもの（大きさやライセンスのため）
- 音声データ、特徴量（合計約17GB）: Common Voice ja、VocalSet などを再取得し、`voice-data/open/tools/` と `voice-data/work/scripts/` で作り直す
- ダウンロードしたモデルと Python 仮想環境

## 認識の現状
- `main`: 声の登録方式（合成音声で基本5音80%）。登録なしは当たらない。
- `task/model`, `trial/neural`: 登録なし用モデル。90%には未達。テスト1件（test_logits_match_python）が失敗する。
  重みは商用利用できるか不明な部品で作ったラベルに依存（`docs/voice-model-data.md`）。
- 未確認: Windows と Android の起動、実際の声での認識。
