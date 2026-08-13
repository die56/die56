# PC環境の棚卸し

現在のPC環境（内蔵ストレージ・外付け機器・周辺機器）に無駄がないかを確認し、
改善点を洗い出すための収集スクリプトとチェックリストです。

## 使い方

### 1. 情報を集める

お使いのOSに合わせて、以下のいずれかを実行してください。
**いずれも情報を読むだけで、設定変更・ファイル削除・最適化は一切行いません。**

**Windows**

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\collect-windows.ps1
```

管理者として実行すると、SMART情報（SSDの消耗度・HDDの通電時間）など取得できる項目が増えます。
デスクトップに `pc-report.txt` が出力されます。

**macOS**

```bash
chmod +x scripts/collect-macos.sh
./scripts/collect-macos.sh
```

`brew install smartmontools` を入れておくと、SSDの消耗度まで取得できます。

**Linux**

```bash
chmod +x scripts/collect-linux.sh
sudo ./scripts/collect-linux.sh
```

### 2. 結果を読む

[`docs/pc-environment-checklist.md`](docs/pc-environment-checklist.md) に、
項目ごとの判断基準（「空き20%以上」「通電4〜5年で交換検討」など）と対処法をまとめてあります。
レポートの値と突き合わせて確認してください。

迷った場合は、チェックリスト末尾の**優先順位**から着手するのが効率的です。
上位5項目は費用ゼロ〜ケーブル代程度で効果が出るものです。

## 出力されるレポートについて

レポートにはシリアル番号・ユーザー名・ファイルパスなどが含まれます。
第三者に共有する際は、必要な部分だけを抜き出すか、該当箇所を伏せてください。
