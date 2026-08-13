#!/usr/bin/env bash
#
# PC環境の棚卸し用に、読み取り専用で情報を収集するスクリプト (Linux)。
#
# 使い方:
#   chmod +x collect-linux.sh
#   ./collect-linux.sh              # ~/pc-report.txt に出力
#   sudo ./collect-linux.sh         # SMART やメモリスロット情報も取得できる
#
# このスクリプトは情報を読むだけです。設定変更・削除は一切行いません。

set -uo pipefail

OUT="${1:-$HOME/pc-report.txt}"

# 見出しを付けて実行。コマンドが無い/失敗しても止めない。
section() {
  local title="$1"; shift
  printf '\n===== %s =====\n' "$title"
  bash -c "$1" 2>&1 || printf '  (取得できませんでした)\n'
}

{
  printf 'PC環境レポート  生成日時: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
  if [ "$(id -u)" -eq 0 ]; then
    printf 'root 権限: あり\n'
  else
    printf 'root 権限: なし (SMART / メモリスロット等は sudo で実行すると取得できます)\n'
  fi

  section 'OS / カーネル' \
    'cat /etc/os-release 2>/dev/null; echo "---"; uname -a; echo "---"; uptime'

  section 'CPU' 'lscpu | grep -Ev "^(Flags|フラグ)"'

  section 'メモリ (使用状況)' 'free -h'

  section 'メモリ (スロット別: 空きスロット / シングルチャネル運用の確認用)' \
    'if command -v dmidecode >/dev/null 2>&1 && [ "$(id -u)" -eq 0 ]; then
       dmidecode -t memory | grep -E "Size|Locator|Speed|Configured|Manufacturer|Part Number|Number Of Devices"
     else
       echo "(sudo + dmidecode が必要)"
     fi'

  section 'ブロックデバイス (SSD/HDD・接続方式・サイズ)' \
    'lsblk -o NAME,MODEL,SIZE,ROTA,TYPE,TRAN,MOUNTPOINT,FSTYPE,DISC-MAX
     echo
     echo "ROTA=1 は回転体(HDD)、0 は SSD。TRAN は接続方式 (nvme/sata/usb)。"
     echo "DISC-MAX が 0B の場合 TRIM/discard が効いていない可能性があります。"'

  section 'ボリューム空き容量 (空き 10-20% 未満だと性能・安定性に影響)' \
    'df -hT -x tmpfs -x devtmpfs -x squashfs'

  section 'inode 使用状況' 'df -i -x tmpfs -x devtmpfs -x squashfs'

  section 'マウントオプション (SSD の discard / noatime の確認)' \
    'findmnt -t ext4,xfs,btrfs,f2fs,vfat,ntfs3 -o TARGET,SOURCE,FSTYPE,OPTIONS'

  section 'SMART (電源投入時間・書き込み量・消耗度)' \
    'if command -v smartctl >/dev/null 2>&1; then
       for d in $(lsblk -dno NAME,TYPE | awk "\$2==\"disk\" {print \$1}"); do
         echo "--- /dev/$d ---"
         smartctl -a "/dev/$d" 2>&1 | grep -Ei "Model|User Capacity|Rotation Rate|Percentage Used|Power_On_Hours|Power On Hours|Power_Cycle|Power Cycles|Data Units Written|Total_LBAs_Written|Temperature|Reallocated|Available Spare|SMART overall-health|Media and Data Integrity"
       done
     else
       echo "smartctl 未インストール (apt install smartmontools / dnf install smartmontools)"
     fi'

  section 'fstrim タイマー (SSD の TRIM が定期実行されているか)' \
    'systemctl status fstrim.timer --no-pager 2>&1 | head -15'

  section 'スワップ' 'swapon --show; echo "---"; cat /proc/sys/vm/swappiness'

  section '起動時間の内訳 (遅い場合の犯人探し)' \
    'systemd-analyze 2>&1; echo "--- 遅いユニット Top 20 ---"; systemd-analyze blame 2>&1 | head -20'

  section '自動起動サービス (有効化されているもの)' \
    'systemctl list-unit-files --state=enabled --no-pager 2>&1 | head -60'

  section 'ユーザーの自動起動' \
    'systemctl --user list-unit-files --state=enabled --no-pager 2>&1 | head -30
     echo "--- ~/.config/autostart ---"
     ls -1 ~/.config/autostart 2>/dev/null || echo "(なし)"'

  section 'ホーム直下のフォルダ別サイズ' \
    'du -sh ~/* ~/.[!.]* 2>/dev/null | sort -hr | head -25'

  section '大きいファイル Top 30 (ホーム配下)' \
    'find "$HOME" -type f -size +500M 2>/dev/null -exec du -h {} + | sort -hr | head -30'

  section 'キャッシュ領域' \
    'for p in ~/.cache /var/cache /var/log; do
       [ -d "$p" ] && du -sh "$p" 2>/dev/null
     done'

  section 'USB 機器 (速度・帯域の確認用)' \
    'if command -v lsusb >/dev/null 2>&1; then lsusb -t; echo "---"; lsusb; else echo "(usbutils 未インストール)"; fi'

  section 'PCI 機器 (NVMe のレーン数など)' \
    'if command -v lspci >/dev/null 2>&1; then lspci -nn | grep -Ei "vga|nvme|sata|usb|ethernet|network"; else echo "(pciutils 未インストール)"; fi'

  section 'ディスプレイ (解像度・リフレッシュレート)' \
    'if command -v xrandr >/dev/null 2>&1; then xrandr 2>&1 | head -40; else echo "(xrandr なし / Wayland の場合は別途確認)"; fi'

  section 'ネットワーク (リンク速度)' \
    'ip -br link; echo "---"
     for i in $(ls /sys/class/net | grep -v lo); do
       echo -n "$i: "; cat "/sys/class/net/$i/speed" 2>/dev/null || echo "(不明)"
     done'

  section '温度センサー (サーマルスロットリングの確認)' \
    'if command -v sensors >/dev/null 2>&1; then sensors; else echo "(lm-sensors 未インストール)"; fi'

  printf '\n===== レポートここまで =====\n'
} >"$OUT" 2>&1

echo "レポートを出力しました: $OUT"
