#!/usr/bin/env bash
#
# PC環境の棚卸し用に、読み取り専用で情報を収集するスクリプト (macOS)。
#
# 使い方:
#   chmod +x collect-macos.sh
#   ./collect-macos.sh              # ~/Desktop/pc-report.txt に出力
#   ./collect-macos.sh /path/to/out.txt
#
# このスクリプトは情報を読むだけです。設定変更・削除は一切行いません。

set -uo pipefail

OUT="${1:-$HOME/Desktop/pc-report.txt}"

# 見出しを付けてコマンドを実行する。失敗しても止めない。
section() {
  local title="$1"; shift
  printf '\n===== %s =====\n' "$title"
  "$@" 2>&1 || printf '  (取得できませんでした)\n'
}

# シェル構文を含むものはこちら経由で。
section_sh() {
  local title="$1"; shift
  printf '\n===== %s =====\n' "$title"
  bash -c "$1" 2>&1 || printf '  (取得できませんでした)\n'
}

{
  printf 'PC環境レポート  生成日時: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"

  section 'OS / 基本情報' sw_vers
  section '起動からの経過時間' uptime
  section 'ハードウェア概要' system_profiler SPHardwareDataType

  section 'メモリ (スロット別: 空きスロット / 増設可否の確認用)' \
    system_profiler SPMemoryDataType

  section 'ストレージ (NVMe / SATA / 種別)' \
    system_profiler SPNVMeDataType SPSerialATADataType SPStorageDataType

  section 'ディスク一覧' diskutil list
  section 'APFS コンテナ構成' diskutil apfs list

  section_sh 'ボリューム空き容量 (空き 10-20% 未満だと性能・安定性に影響)' \
    'df -h | grep -v "^map"'

  section_sh 'SMART 健康度' \
    'for d in /dev/disk[0-9]*; do
       case "$d" in *s*) continue;; esac
       echo "--- $d ---"
       diskutil info "$d" | grep -Ei "Device / Media Name|Solid State|SMART|Disk Size|Protocol|Removable"
     done'

  section_sh 'smartctl による詳細 (brew install smartmontools が必要)' \
    'if command -v smartctl >/dev/null 2>&1; then
       for d in /dev/disk[0-9]*; do
         case "$d" in *s*) continue;; esac
         echo "--- $d ---"
         smartctl -a "$d" 2>&1 | grep -Ei "Model|Capacity|Percentage Used|Power On Hours|Power Cycles|Data Units Written|Temperature|Available Spare|Media and Data Integrity"
       done
     else
       echo "smartctl 未インストール (brew install smartmontools で SSD の消耗度が見られます)"
     fi'

  section 'TRIM の有効/無効' \
    bash -c 'system_profiler SPNVMeDataType SPSerialATADataType 2>/dev/null | grep -i -A1 "TRIM"'

  section 'ログイン項目 (起動時に自動実行)' \
    osascript -e 'tell application "System Events" to get the name of every login item'

  section_sh 'LaunchAgents / LaunchDaemons (常駐)' \
    'for p in ~/Library/LaunchAgents /Library/LaunchAgents /Library/LaunchDaemons; do
       echo "--- $p ---"
       ls -1 "$p" 2>/dev/null || echo "(なし)"
     done'

  section_sh 'ホーム直下のフォルダ別サイズ' \
    'du -sh ~/* 2>/dev/null | sort -hr | head -25'

  section_sh '大きいファイル Top 30 (ホーム配下)' \
    'find "$HOME" -type f -size +500M 2>/dev/null -exec du -h {} + | sort -hr | head -30'

  section_sh 'キャッシュ・一時領域' \
    'for p in ~/Library/Caches /Library/Caches ~/Library/Developer/Xcode/DerivedData ~/.Trash; do
       [ -d "$p" ] && du -sh "$p" 2>/dev/null
     done'

  section_sh 'Time Machine スナップショット (ローカルスナップショットが容量を食う)' \
    'tmutil listlocalsnapshots / 2>/dev/null; echo "--- 設定 ---"; tmutil destinationinfo 2>/dev/null'

  section 'インストール済みアプリ' \
    bash -c 'ls -1 /Applications ~/Applications 2>/dev/null'

  section 'USB 接続機器 (速度・帯域の確認用)' system_profiler SPUSBDataType
  section 'Thunderbolt / PCIe' system_profiler SPThunderboltDataType SPPCIDataType
  section 'ディスプレイ (解像度・リフレッシュレート)' system_profiler SPDisplaysDataType
  section 'ネットワーク (リンク速度)' \
    bash -c 'networksetup -listallhardwareports; echo "--- ---"; ifconfig | grep -E "^[a-z0-9]+:|media:"'
  section '電源 / バッテリー' system_profiler SPPowerDataType

  printf '\n===== レポートここまで =====\n'
} >"$OUT" 2>&1

echo "レポートを出力しました: $OUT"
