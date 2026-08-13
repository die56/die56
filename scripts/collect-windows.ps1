<#
.SYNOPSIS
  PC環境の棚卸し用に、読み取り専用で情報を収集するスクリプト (Windows)。

.DESCRIPTION
  ストレージ (SSD/HDD/NVMe/USB)、メモリ、起動プログラム、周辺機器などの
  現状を集めて 1 つのテキストにまとめます。

  このスクリプトは「情報を読むだけ」です。設定変更・削除・最適化は一切行いません。

.EXAMPLE
  # 実行ポリシーを一時的に緩めて実行 (推奨)
  powershell -ExecutionPolicy Bypass -File .\collect-windows.ps1

  # 管理者権限で実行すると SMART やディスク健康度など取得できる項目が増えます
#>

[CmdletBinding()]
param(
    # 出力先。既定はデスクトップ。
    [string]$OutputPath = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'pc-report.txt')
)

$ErrorActionPreference = 'Continue'

# 各セクションを「見出し + 中身」で出力する。失敗しても止めずに理由を残す。
function Write-Section {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][scriptblock]$Body
    )
    "`n===== $Title ====="
    try {
        & $Body | Out-String -Width 200
    } catch {
        "  (取得できませんでした: $($_.Exception.Message))"
    }
}

$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$report = & {

    "PC環境レポート  生成日時: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    "管理者権限: $(if ($isAdmin) { 'あり' } else { 'なし (一部項目は取得できません)' })"

    Write-Section 'OS / 基本情報' {
        Get-CimInstance Win32_OperatingSystem |
            Select-Object Caption, Version, BuildNumber, OSArchitecture,
                @{n = 'InstallDate'; e = { $_.InstallDate } },
                @{n = 'LastBootUpTime'; e = { $_.LastBootUpTime } },
                @{n = 'UptimeDays'; e = { [math]::Round(((Get-Date) - $_.LastBootUpTime).TotalDays, 1) } } |
            Format-List
    }

    Write-Section 'マザーボード / 機種' {
        Get-CimInstance Win32_ComputerSystem |
            Select-Object Manufacturer, Model, SystemType,
                @{n = 'RAM_GB'; e = { [math]::Round($_.TotalPhysicalMemory / 1GB, 1) } } |
            Format-List
        Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer, Product | Format-List
    }

    Write-Section 'CPU' {
        Get-CimInstance Win32_Processor |
            Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed |
            Format-List
    }

    Write-Section 'メモリ (スロット別: 空きスロット / シングルチャネル運用の確認用)' {
        Get-CimInstance Win32_PhysicalMemory |
            Select-Object DeviceLocator, BankLabel,
                @{n = 'Size_GB'; e = { [math]::Round($_.Capacity / 1GB, 1) } },
                @{n = 'Speed_MTs'; e = { $_.Speed } },
                ConfiguredClockSpeed, Manufacturer, PartNumber |
            Format-Table -AutoSize

        $slots = (Get-CimInstance Win32_PhysicalMemoryArray |
            Measure-Object -Property MemoryDevices -Sum).Sum
        $used = @(Get-CimInstance Win32_PhysicalMemory).Count
        "メモリスロット: 全 $slots / 使用中 $used"
    }

    Write-Section '物理ディスク (SSD/HDD の種別・接続方式・健康度)' {
        # MediaType が SSD/HDD、BusType が NVMe/SATA/USB。組み合わせで無駄が見える。
        Get-PhysicalDisk |
            Select-Object DeviceId, FriendlyName, MediaType, BusType,
                @{n = 'Size_GB'; e = { [math]::Round($_.Size / 1GB, 1) } },
                HealthStatus, OperationalStatus,
                @{n = 'SpindleSpeed_RPM'; e = { $_.SpindleSpeed } } |
            Format-Table -AutoSize
    }

    Write-Section 'ディスク健康度カウンタ (電源投入時間・書き込み量・温度・摩耗)' {
        # Wear は SSD の消耗度 (0-100 に近づくほど寿命)。PowerOnHours は HDD の年齢判断に。
        Get-PhysicalDisk | ForEach-Object {
            $disk = $_
            $c = $disk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
            [pscustomobject]@{
                Disk            = $disk.FriendlyName
                MediaType       = $disk.MediaType
                PowerOnHours    = $c.PowerOnHours
                PowerOnYears    = if ($c.PowerOnHours) { [math]::Round($c.PowerOnHours / 8760, 1) } else { $null }
                Wear            = $c.Wear
                Temperature_C   = $c.Temperature
                TempMax_C       = $c.TemperatureMax
                ReadErrorsTotal = $c.ReadErrorsTotal
                WriteErrorsTotal = $c.WriteErrorsTotal
                StartStopCycles = $c.StartStopCycleCount
            }
        } | Format-Table -AutoSize
        if (-not $isAdmin) { '  ※ 管理者権限で実行すると値が埋まります' }
    }

    Write-Section 'ボリューム (空き容量: SSD は空き 10-20% 未満だと性能低下)' {
        Get-Volume |
            Where-Object { $_.DriveLetter -or $_.FileSystemLabel } |
            Select-Object DriveLetter, FileSystemLabel, FileSystem, DriveType,
                @{n = 'Size_GB'; e = { [math]::Round($_.Size / 1GB, 1) } },
                @{n = 'Free_GB'; e = { [math]::Round($_.SizeRemaining / 1GB, 1) } },
                @{n = 'Free_%'; e = { if ($_.Size) { [math]::Round($_.SizeRemaining / $_.Size * 100, 1) } } },
                HealthStatus |
            Sort-Object DriveLetter |
            Format-Table -AutoSize
    }

    Write-Section 'パーティション ↔ 物理ディスク の対応' {
        Get-Partition |
            Select-Object DiskNumber, PartitionNumber, DriveLetter,
                @{n = 'Size_GB'; e = { [math]::Round($_.Size / 1GB, 1) } },
                Type |
            Sort-Object DiskNumber, PartitionNumber |
            Format-Table -AutoSize
    }

    Write-Section 'TRIM 設定 (SSD で有効になっているか)' {
        # DisableDeleteNotify = 0 なら TRIM 有効。
        fsutil behavior query DisableDeleteNotify
    }

    Write-Section '最適化スケジュール (SSD にデフラグがかかっていないか)' {
        Get-Volume | Where-Object DriveLetter | ForEach-Object {
            $v = $_
            $pd = Get-Partition -DriveLetter $v.DriveLetter -ErrorAction SilentlyContinue |
                Get-Disk -ErrorAction SilentlyContinue |
                ForEach-Object { Get-PhysicalDisk -ErrorAction SilentlyContinue |
                    Where-Object DeviceId -eq $_.Number }
            [pscustomobject]@{
                Drive     = $v.DriveLetter
                MediaType = $pd.MediaType
            }
        } | Format-Table -AutoSize
        '--- defrag スケジュール ---'
        schtasks /query /tn "\Microsoft\Windows\Defrag\ScheduledDefrag" /v /fo LIST 2>&1 |
            Select-String -Pattern 'タスク名|TaskName|状態|Status|次回|Next Run'
    }

    Write-Section 'ページファイル' {
        Get-CimInstance Win32_PageFileUsage |
            Select-Object Name,
                @{n = 'AllocatedBase_GB'; e = { [math]::Round($_.AllocatedBaseSize / 1024, 1) } },
                @{n = 'CurrentUsage_GB'; e = { [math]::Round($_.CurrentUsage / 1024, 1) } },
                @{n = 'PeakUsage_GB'; e = { [math]::Round($_.PeakUsage / 1024, 1) } } |
            Format-Table -AutoSize
        Get-CimInstance Win32_ComputerSystem |
            Select-Object AutomaticManagedPagefile | Format-List
    }

    Write-Section '休止状態ファイル (hiberfil.sys)' {
        $h = Get-Item 'C:\hiberfil.sys' -Force -ErrorAction SilentlyContinue
        if ($h) {
            "hiberfil.sys: $([math]::Round($h.Length / 1GB, 1)) GB"
        } else {
            'hiberfil.sys: なし (休止状態は無効)'
        }
        powercfg /a 2>&1
    }

    Write-Section '電源プラン' {
        powercfg /list 2>&1
    }

    Write-Section '起動時に自動実行されるプログラム' {
        Get-CimInstance Win32_StartupCommand |
            Select-Object Name, Command, Location, User |
            Format-Table -AutoSize -Wrap
    }

    Write-Section 'ディスク使用量が大きいフォルダ (ユーザープロファイル直下)' {
        Get-ChildItem $env:USERPROFILE -Directory -Force -ErrorAction SilentlyContinue |
            ForEach-Object {
                $size = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue |
                    Measure-Object -Property Length -Sum).Sum
                [pscustomobject]@{
                    Folder  = $_.Name
                    Size_GB = [math]::Round(($size / 1GB), 2)
                }
            } |
            Sort-Object Size_GB -Descending |
            Select-Object -First 20 |
            Format-Table -AutoSize
    }

    Write-Section '大きいファイル Top 30 (ユーザープロファイル配下)' {
        Get-ChildItem $env:USERPROFILE -Recurse -File -Force -ErrorAction SilentlyContinue |
            Sort-Object Length -Descending |
            Select-Object -First 30 @{n = 'Size_GB'; e = { [math]::Round($_.Length / 1GB, 2) } }, FullName |
            Format-Table -AutoSize -Wrap
    }

    Write-Section 'インストール済みアプリ (レジストリ由来)' {
        $paths = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        Get-ItemProperty $paths -ErrorAction SilentlyContinue |
            Where-Object DisplayName |
            Select-Object DisplayName, DisplayVersion, Publisher, InstallDate,
                @{n = 'Size_MB'; e = { if ($_.EstimatedSize) { [math]::Round($_.EstimatedSize / 1024, 1) } } } |
            Sort-Object Size_MB -Descending |
            Format-Table -AutoSize -Wrap
    }

    Write-Section 'USB コントローラ (2.0 か 3.x か)' {
        Get-CimInstance Win32_USBController |
            Select-Object Name, Manufacturer, Status |
            Format-Table -AutoSize -Wrap
    }

    Write-Section '接続中のディスクドライブ (外付け含む・インタフェース種別)' {
        Get-CimInstance Win32_DiskDrive |
            Select-Object Index, Model, InterfaceType, MediaType,
                @{n = 'Size_GB'; e = { [math]::Round($_.Size / 1GB, 1) } },
                SerialNumber |
            Format-Table -AutoSize -Wrap
    }

    Write-Section 'ディスプレイ / モニタ' {
        Get-CimInstance -Namespace root\wmi WmiMonitorID -ErrorAction SilentlyContinue |
            ForEach-Object {
                [pscustomobject]@{
                    Manufacturer = -join [char[]]($_.ManufacturerName | Where-Object { $_ -ne 0 })
                    Name         = -join [char[]]($_.UserFriendlyName | Where-Object { $_ -ne 0 })
                    Serial       = -join [char[]]($_.SerialNumberID | Where-Object { $_ -ne 0 })
                    YearOfManufacture = $_.YearOfManufacture
                }
            } | Format-Table -AutoSize

        Get-CimInstance Win32_VideoController |
            Select-Object Name, CurrentHorizontalResolution, CurrentVerticalResolution,
                CurrentRefreshRate, VideoModeDescription,
                @{n = 'VRAM_GB'; e = { [math]::Round($_.AdapterRAM / 1GB, 1) } },
                DriverVersion, DriverDate |
            Format-List
    }

    Write-Section 'ネットワークアダプタ (リンク速度)' {
        Get-NetAdapter -ErrorAction SilentlyContinue |
            Select-Object Name, InterfaceDescription, Status, LinkSpeed, MediaType |
            Format-Table -AutoSize -Wrap
    }

    Write-Section '問題のあるデバイス (ドライバ未導入・エラー)' {
        Get-CimInstance Win32_PnPEntity |
            Where-Object { $_.ConfigManagerErrorCode -ne 0 } |
            Select-Object Name, DeviceID, ConfigManagerErrorCode, Status |
            Format-Table -AutoSize -Wrap
    }

    Write-Section 'ストレージセンサー / 一時ファイル領域' {
        $temp = @(
            $env:TEMP,
            "$env:LOCALAPPDATA\Temp",
            'C:\Windows\Temp',
            "$env:LOCALAPPDATA\Microsoft\Windows\INetCache",
            'C:\Windows\SoftwareDistribution\Download'
        ) | Select-Object -Unique

        $temp | ForEach-Object {
            $p = $_
            if (Test-Path $p) {
                $s = (Get-ChildItem $p -Recurse -File -Force -ErrorAction SilentlyContinue |
                    Measure-Object -Property Length -Sum).Sum
                [pscustomobject]@{ Path = $p; Size_GB = [math]::Round($s / 1GB, 2) }
            }
        } | Format-Table -AutoSize
    }

    Write-Section '復元ポイント / シャドウコピーの領域' {
        vssadmin list shadowstorage 2>&1
    }

    "`n===== レポートここまで ====="
}

$report | Out-File -FilePath $OutputPath -Encoding utf8
Write-Host "レポートを出力しました: $OutputPath" -ForegroundColor Green
if (-not $isAdmin) {
    Write-Host '※ 管理者として実行すると、SMART やシャドウコピーなど取得項目が増えます。' -ForegroundColor Yellow
}
