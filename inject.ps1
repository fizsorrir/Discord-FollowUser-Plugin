$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Discord Fake Mute/Deafen Plugin Injector'

$ScriptDir = if ($env:FV_INJECTOR_DIR) { $env:FV_INJECTOR_DIR.TrimEnd('\') } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$PluginsSource = @(Get-ChildItem -LiteralPath $ScriptDir -Filter '*.plugin.js' -File -ErrorAction SilentlyContinue | Sort-Object Name)

function Write-Banner {
    Clear-Host
    Write-Host ''
    Write-Host '  ================================================' -ForegroundColor DarkCyan
    Write-Host '   Discord Fake Mute/Deafen Plugin Injector' -ForegroundColor Cyan
    Write-Host '   by btc' -ForegroundColor DarkGray
    Write-Host '  ================================================' -ForegroundColor DarkCyan
    Write-Host ''
    Write-Host '  Auto-installs Discord (if missing), BetterDiscord, and plugins.' -ForegroundColor Gray
    Write-Host '  Supports Stable, Canary, PTB, Development, and Portable builds.' -ForegroundColor Gray
    Write-Host '  Works with current Discord desktop builds (including newer Rust-based builds).' -ForegroundColor DarkGray
    Write-Host ''
}

function Get-DiscordTargets {
    $local = $env:LOCALAPPDATA
    $bdPlugins = Join-Path $env:APPDATA 'BetterDiscord\plugins'

    return @(
        [pscustomobject]@{
            Key         = 'stable'
            Name        = 'Discord Stable'
            Channel     = 'stable'
            InstallRoot = Join-Path $local 'Discord'
            ProcessName = 'Discord'
            ExeName     = 'Discord.exe'
            BdPlugins   = $bdPlugins
            DownloadUrl = 'https://discord.com/api/downloads/distributions/app/installers/latest?arch=x64&channel=stable&platform=win'
            SetupName   = 'DiscordSetup.exe'
        }
        [pscustomobject]@{
            Key         = 'canary'
            Name        = 'Discord Canary'
            Channel     = 'canary'
            InstallRoot = Join-Path $local 'DiscordCanary'
            ProcessName = 'DiscordCanary'
            ExeName     = 'DiscordCanary.exe'
            BdPlugins   = $bdPlugins
            DownloadUrl = 'https://discord.com/api/downloads/distributions/app/installers/latest?arch=x64&channel=canary&platform=win'
            SetupName   = 'DiscordCanarySetup.exe'
        }
        [pscustomobject]@{
            Key         = 'ptb'
            Name        = 'Discord PTB'
            Channel     = 'ptb'
            InstallRoot = Join-Path $local 'DiscordPTB'
            ProcessName = 'DiscordPTB'
            ExeName     = 'DiscordPTB.exe'
            BdPlugins   = $bdPlugins
            DownloadUrl = 'https://discord.com/api/downloads/distributions/app/installers/latest?arch=x64&channel=ptb&platform=win'
            SetupName   = 'DiscordPTBSetup.exe'
        }
        [pscustomobject]@{
            Key         = 'dev'
            Name        = 'Discord Development'
            Channel     = 'development'
            InstallRoot = Join-Path $local 'DiscordDevelopment'
            ProcessName = 'DiscordDevelopment'
            ExeName     = 'DiscordDevelopment.exe'
            BdPlugins   = $bdPlugins
            DownloadUrl = 'https://discord.com/api/downloads/distributions/app/installers/latest?arch=x64&channel=development&platform=win'
            SetupName   = 'DiscordDevelopmentSetup.exe'
        }
    )
}

function Ensure-Dir([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return }
    if (-not (Test-Path -LiteralPath $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
}

function Pause-Continue {
    Write-Host ''
    Read-Host '  Press Enter to continue' | Out-Null
}

function Get-LatestAppDir([string]$root) {
    if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root)) { return $null }
    $apps = @(Get-ChildItem -LiteralPath $root -Directory -Filter 'app-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    foreach ($app in $apps) {
        $resources = Join-Path $app.FullName 'resources'
        $hasAppAsar = Test-Path -LiteralPath (Join-Path $resources 'app.asar')
        $hasBdAsar = Test-Path -LiteralPath (Join-Path $resources 'betterdiscord.app.asar')
        if ($hasAppAsar -or $hasBdAsar) { return $app.FullName }
    }
    foreach ($app in $apps) {
        $resources = Join-Path $app.FullName 'resources'
        if (Test-Path -LiteralPath $resources) { return $app.FullName }
    }
    if ($apps.Count -gt 0) { return $apps[0].FullName }
    return $null
}

function Get-ResourcesDir([string]$root) {
    if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root)) { return $null }

    $app = Get-LatestAppDir $root
    if ($app) {
        $res = Join-Path $app 'resources'
        if (Test-Path -LiteralPath $res) { return $res }
    }

    $direct = Join-Path $root 'resources'
    if (Test-Path -LiteralPath $direct) { return $direct }

    return $null
}

function Test-DiscordInstall([string]$root) {
    if ([string]::IsNullOrWhiteSpace($root)) { return $false }
    if (-not (Test-Path -LiteralPath $root)) { return $false }

    $resources = Get-ResourcesDir $root
    if ($resources) { return $true }

    $exe = Get-ChildItem -LiteralPath $root -Filter '*.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^Discord' } |
        Select-Object -First 1
    return ($null -ne $exe)
}

function Test-BetterDiscordInjected([string]$resourcesDir) {
    if ([string]::IsNullOrWhiteSpace($resourcesDir)) { return $false }
    $index = Join-Path $resourcesDir 'app\index.js'
    $pkg = Join-Path $resourcesDir 'app\package.json'
    $preserved = Join-Path $resourcesDir 'betterdiscord.app.asar'
    return ((Test-Path -LiteralPath $index) -and (Test-Path -LiteralPath $pkg) -and (Test-Path -LiteralPath $preserved))
}

function Test-BetterDiscordDataPresent {
    $bdAsar = Join-Path $env:APPDATA 'BetterDiscord\data\betterdiscord.asar'
    return (Test-Path -LiteralPath $bdAsar)
}

function Get-BetterDiscordStatus {
    $bdRoot = Join-Path $env:APPDATA 'BetterDiscord'
    $bdAsar = Join-Path $bdRoot 'data\betterdiscord.asar'
    if ((Test-Path -LiteralPath $bdRoot) -and (Test-Path -LiteralPath $bdAsar)) {
        return 'BetterDiscord core installed'
    }
    if (Test-Path -LiteralPath $bdRoot) {
        return 'BetterDiscord folder found (core asar missing)'
    }
    return 'BetterDiscord not installed'
}

function Get-InstallStatus([object]$target) {
    $resources = Get-ResourcesDir $target.InstallRoot
    if ($resources) {
        $app = Split-Path -Parent $resources
        $appName = Split-Path -Leaf $app
        $bd = Test-BetterDiscordInjected $resources
        if ($bd) { return "found ($appName, BD injected)" }
        return "found ($appName)"
    }
    if (Test-DiscordInstall $target.InstallRoot) { return 'found' }
    return 'not found'
}

function Download-File([string]$url, [string]$outPath) {
    Ensure-Dir (Split-Path -Parent $outPath)
    if (Test-Path -LiteralPath $outPath) {
        Remove-Item -LiteralPath $outPath -Force -ErrorAction SilentlyContinue
    }

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source -L --fail --progress-bar -o $outPath $url
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $outPath)) { return $true }
        if (Test-Path -LiteralPath $outPath) { Remove-Item -LiteralPath $outPath -Force -ErrorAction SilentlyContinue }
    }

    try {
        $iwc = Get-Command Invoke-WebRequest -ErrorAction SilentlyContinue
        if ($iwc) {
            try {
                Invoke-WebRequest -Uri $url -OutFile $outPath -UseBasicParsing -ErrorAction Stop | Out-Null
            } catch {
                Invoke-WebRequest -Uri $url -OutFile $outPath -ErrorAction Stop | Out-Null
            }
            if (Test-Path -LiteralPath $outPath) { return $true }
        }
    } catch {
        if (Test-Path -LiteralPath $outPath) { Remove-Item -LiteralPath $outPath -Force -ErrorAction SilentlyContinue }
        throw
    }

    throw 'No download method available (curl.exe/Invoke-WebRequest).'
}

function Wait-ForDiscordInstall([string]$root, [int]$timeoutSeconds) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSeconds) {
        $resources = Get-ResourcesDir $root
        if ($resources) {
            $appAsar = Join-Path $resources 'app.asar'
            $bdAsar = Join-Path $resources 'betterdiscord.app.asar'
            if ((Test-Path -LiteralPath $appAsar) -or (Test-Path -LiteralPath $bdAsar)) {
                return $true
            }
        }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Stop-DiscordTarget([object]$target) {
    if (-not $target -or [string]::IsNullOrWhiteSpace($target.ProcessName)) { return $false }
    $procs = @(Get-Process -Name $target.ProcessName -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) { return $false }

    foreach ($p in $procs) {
        try {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        } catch {}
    }
    Start-Sleep -Milliseconds 800
    return $true
}

function Ask-CloseRunning([object[]]$targets) {
    $running = @()
    foreach ($t in $targets) {
        if (-not $t -or [string]::IsNullOrWhiteSpace($t.ProcessName)) { continue }
        $p = @(Get-Process -Name $t.ProcessName -ErrorAction SilentlyContinue)
        if ($p.Count -gt 0) { $running += $t }
    }

    if ($running.Count -eq 0) { return $true }

    Write-Host ''
    Write-Host '  Running Discord targets detected:' -ForegroundColor Yellow
    foreach ($t in $running) {
        Write-Host "   - $($t.Name)" -ForegroundColor Yellow
    }
    $ans = Read-Host '  Close them now? (Y/N, default Y)'
    if ([string]::IsNullOrWhiteSpace($ans) -or $ans -match '^(y|yes)$') {
        foreach ($t in $running) {
            $stopped = Stop-DiscordTarget $t
            if ($stopped) {
                Write-Host "  [+] Closed: $($t.Name)" -ForegroundColor Green
            }
        }
        return $true
    }

    Write-Host '  [!] Continuing without closing Discord. Injection may fail if files are locked.' -ForegroundColor Yellow
    return $false
}

function Install-DiscordBuild([object]$target) {
    if (-not $target.DownloadUrl) {
        Write-Host "  [!] No automatic installer URL for $($target.Name)." -ForegroundColor Yellow
        return $false
    }

    Write-Host ''
    Write-Host "  [*] $($target.Name) not found. Downloading official installer..." -ForegroundColor Cyan
    Write-Host "      URL: $($target.DownloadUrl)" -ForegroundColor DarkGray

    $temp = Join-Path $env:TEMP $target.SetupName
    try {
        Download-File -url $target.DownloadUrl -outPath $temp
    } catch {
        Write-Host "  [!] Failed to download Discord installer: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    if (-not (Test-Path -LiteralPath $temp)) {
        Write-Host '  [!] Installer download failed.' -ForegroundColor Red
        return $false
    }

    Write-Host "  [+] Downloaded installer: $temp" -ForegroundColor Green
    Write-Host "  [*] Launching $($target.Name) installer..." -ForegroundColor Cyan
    Write-Host '      Complete Discord setup if a window appears.' -ForegroundColor DarkGray

    try {
        $p = Start-Process -FilePath $temp -PassThru
        try { $p.WaitForExit() } catch {}
    } catch {
        Write-Host "  [!] Failed to launch installer: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    Write-Host "  [*] Waiting for $($target.Name) files..." -ForegroundColor Cyan
    $ok = Wait-ForDiscordInstall -root $target.InstallRoot -timeoutSeconds 240
    if ($ok) {
        Write-Host "  [+] $($target.Name) installation detected." -ForegroundColor Green
        return $true
    }

    Write-Host "  [!] Could not confirm $($target.Name) installation yet." -ForegroundColor Yellow
    Write-Host '      If Discord is still installing/updating, wait for it to finish and run the injector again.' -ForegroundColor Yellow
    return $false
}

function Ensure-DiscordTarget([object]$target) {
    if (Test-DiscordInstall $target.InstallRoot) { return $true }

    $ans = Read-Host "  $($target.Name) is not installed. Download and install it now? (Y/N, default Y)"
    if (-not ([string]::IsNullOrWhiteSpace($ans) -or $ans -match '^(y|yes)$')) {
        Write-Host "  [!] Skipped Discord install for $($target.Name)." -ForegroundColor Yellow
        return $false
    }

    $installed = Install-DiscordBuild $target
    if ($installed) { return $true }

    # One more check in case install finished but process wait was odd
    return (Test-DiscordInstall $target.InstallRoot)
}

function Get-BdCliPath {
    $cmd = Get-Command bdcli.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $cmd = Get-Command bdcli -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $local = Join-Path $env:LOCALAPPDATA 'BetterDiscordCLI\bdcli.exe'
    if (Test-Path -LiteralPath $local) { return $local }

    $candidates = @(
        (Join-Path $env:ProgramFiles 'BetterDiscordCLI\bdcli.exe')
    )
    $pf86 = ${env:ProgramFiles(x86)}
    if ($pf86) { $candidates += (Join-Path $pf86 'BetterDiscordCLI\bdcli.exe') }

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }

    return $null
}

function Install-BdCli {
    $existing = Get-BdCliPath
    if ($existing) { return $existing }

    Write-Host ''
    Write-Host '  [*] BetterDiscord CLI (bdcli) not found. Downloading...' -ForegroundColor Cyan

    $arch = $env:PROCESSOR_ARCHITECTURE
    $asset = 'bdcli_1.0.0_windows_amd64.zip'
    if ($arch -eq 'ARM64') { $asset = 'bdcli_1.0.0_windows_arm64.zip' }

    $urls = @(
        "https://github.com/BetterDiscord/cli/releases/latest/download/$asset",
        "https://github.com/BetterDiscord/cli/releases/download/v1.0.0/$asset"
    )

    $zip = Join-Path $env:TEMP 'bdcli_latest.zip'
    $extract = Join-Path $env:TEMP 'bdcli_latest_extract'
    $destDir = Join-Path $env:LOCALAPPDATA 'BetterDiscordCLI'
    $destExe = Join-Path $destDir 'bdcli.exe'

    try {
        if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue }

        $downloaded = $false
        foreach ($url in $urls) {
            try {
                Download-File -url $url -outPath $zip
                if (Test-Path -LiteralPath $zip) { $downloaded = $true; break }
            } catch {
                if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
            }
        }
        if (-not $downloaded) { throw 'Could not download bdcli from GitHub releases.' }

        Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
        $exe = Get-ChildItem -LiteralPath $extract -Recurse -Filter 'bdcli.exe' -File | Select-Object -First 1
        if (-not $exe) { throw 'bdcli.exe not found in archive.' }

        Ensure-Dir $destDir
        Copy-Item -LiteralPath $exe.FullName -Destination $destExe -Force
        Write-Host "  [+] Installed bdcli: $destExe" -ForegroundColor Green
        return $destExe
    } catch {
        Write-Host "  [!] Could not download bdcli: $($_.Exception.Message)" -ForegroundColor Yellow
        return $null
    } finally {
        try { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue } catch {}
        try { Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    }
}

function Invoke-BdCliInstall([object]$target, [string]$bdcliPath) {
    if (-not $bdcliPath -or -not (Test-Path -LiteralPath $bdcliPath)) { return $false }
    $channel = $target.Channel
    if ([string]::IsNullOrWhiteSpace($channel)) { return $false }

    # bdcli supports stable/ptb/canary channels; development needs path/manual install
    if ($channel -notin @('stable', 'ptb', 'canary')) { return $false }

    Write-Host "  [*] Running BetterDiscord install for channel: $channel" -ForegroundColor Cyan
    try {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $bdcliPath --silent install --channel $channel 2>&1 | ForEach-Object {
            $line = ($_ | Out-String).TrimEnd()
            if (-not [string]::IsNullOrWhiteSpace($line)) { Write-Host "      $line" -ForegroundColor DarkGray }
        }
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($code -eq 0) {
            Write-Host "  [+] BetterDiscord injected for $($target.Name)." -ForegroundColor Green
            return $true
        }
        Write-Host "  [!] bdcli install exited with code $code" -ForegroundColor Yellow
        return $false
    } catch {
        Write-Host "  [!] bdcli install failed: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

function Ensure-BetterDiscordCore {
    $bdRoot = Join-Path $env:APPDATA 'BetterDiscord'
    $bdData = Join-Path $bdRoot 'data'
    $bdPlugins = Join-Path $bdRoot 'plugins'
    $bdThemes = Join-Path $bdRoot 'themes'
    $bdAsar = Join-Path $bdData 'betterdiscord.asar'

    Ensure-Dir $bdData
    Ensure-Dir $bdPlugins
    Ensure-Dir $bdThemes

    if (Test-Path -LiteralPath $bdAsar) {
        return $bdAsar
    }

    Write-Host '  [*] Downloading BetterDiscord core (betterdiscord.asar)...' -ForegroundColor Cyan
    Download-File -url 'https://betterdiscord.app/Download/betterdiscord.asar' -outPath $bdAsar
    if (-not (Test-Path -LiteralPath $bdAsar)) {
        throw 'Failed to download betterdiscord.asar.'
    }
    Write-Host "  [+] Downloaded BetterDiscord core: $bdAsar" -ForegroundColor Green
    return $bdAsar
}

function Install-BetterDiscordManual([object]$target) {
    $resources = Get-ResourcesDir $target.InstallRoot
    if (-not $resources) {
        Write-Host "  [!] Could not locate resources folder for $($target.Name)." -ForegroundColor Yellow
        return $false
    }

    try {
        Ensure-BetterDiscordCore | Out-Null
    } catch {
        Write-Host "  [!] Failed to prepare BetterDiscord core: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    $appAsar = Join-Path $resources 'app.asar'
    $bdAppAsar = Join-Path $resources 'betterdiscord.app.asar'
    $appDir = Join-Path $resources 'app'
    $indexJs = Join-Path $appDir 'index.js'
    $pkgJson = Join-Path $appDir 'package.json'

    try {
        if (Test-Path -LiteralPath $appAsar) {
            if (Test-Path -LiteralPath $bdAppAsar) {
                Remove-Item -LiteralPath $bdAppAsar -Force -ErrorAction Stop
            }
            Rename-Item -LiteralPath $appAsar -NewName 'betterdiscord.app.asar' -ErrorAction Stop
            Write-Host "  [+] Preserved original app.asar -> betterdiscord.app.asar" -ForegroundColor Green
        } elseif (-not (Test-Path -LiteralPath $bdAppAsar)) {
            Write-Host "  [!] No app.asar found in $resources" -ForegroundColor Red
            return $false
        } else {
            Write-Host '  [=] Existing BetterDiscord app.asar backup found.' -ForegroundColor DarkGray
        }

        Ensure-Dir $appDir

        $pkg = '{"name":"betterdiscord","main":"index.js"}'
        $index = @'
// BetterDiscord injection loader
const path = require("path");
const electron = require("electron");

try {
    let userConfig = path.join(electron.app.getPath("userData"), "..");
    if (process.platform !== "win32" && process.platform !== "darwin") {
        const homeDir = process.env.HOME || require("os").homedir();
        userConfig = process.env.XDG_CONFIG_HOME || path.join(homeDir, ".config");
    }
    require(path.join(userConfig, "BetterDiscord", "data", "betterdiscord.asar"));
} catch (error) {
    console.error("Failed to load BetterDiscord:", error);
}

module.exports = require("../betterdiscord.app.asar");
'@

        Set-Content -LiteralPath $pkgJson -Value $pkg -Encoding ASCII -ErrorAction Stop
        Set-Content -LiteralPath $indexJs -Value $index -Encoding UTF8 -ErrorAction Stop

        if ((Test-Path -LiteralPath $indexJs) -and (Test-Path -LiteralPath $pkgJson) -and (Test-Path -LiteralPath $bdAppAsar)) {
            Write-Host "  [+] BetterDiscord shim injected for $($target.Name)." -ForegroundColor Green
            return $true
        }

        Write-Host "  [!] Injection verification failed for $($target.Name)." -ForegroundColor Red
        return $false
    } catch {
        Write-Host "  [!] Manual BetterDiscord injection failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host '      Tip: close Discord completely and rerun the injector.' -ForegroundColor Yellow
        return $false
    }
}

function Ensure-BetterDiscord([object]$target) {
    $resources = Get-ResourcesDir $target.InstallRoot
    if (-not $resources) {
        Write-Host "  [!] Cannot find resources folder for $($target.Name)." -ForegroundColor Yellow
        return $false
    }

    if ((Test-BetterDiscordInjected $resources) -and (Test-BetterDiscordDataPresent)) {
        Write-Host "  [=] BetterDiscord already injected for $($target.Name)." -ForegroundColor DarkGray
        return $true
    }

    $bdcli = Get-BdCliPath
    if (-not $bdcli) { $bdcli = Install-BdCli }

    $ok = $false
    if ($bdcli) {
        $ok = Invoke-BdCliInstall -target $target -bdcliPath $bdcli
    }

    $resources = Get-ResourcesDir $target.InstallRoot
    if (-not $ok) {
        $ok = Install-BetterDiscordManual -target $target
    }

    $resources = Get-ResourcesDir $target.InstallRoot
    if ($ok -and $resources -and (Test-BetterDiscordInjected $resources) -and (Test-BetterDiscordDataPresent)) {
        return $true
    }

    Write-Host "  [!] BetterDiscord setup could not be fully confirmed for $($target.Name)." -ForegroundColor Yellow
    return $false
}

function Install-PluginsToBetterDiscord {
    if (-not $PluginsSource -or $PluginsSource.Count -eq 0) {
        Write-Host ''
        Write-Host '  [!] No .plugin.js files found next to this injector.' -ForegroundColor Yellow
        Write-Host "      Folder: $ScriptDir" -ForegroundColor DarkGray
        return $false
    }

    $bd = Join-Path $env:APPDATA 'BetterDiscord\plugins'
    Ensure-Dir $bd

    Write-Host ''
    Write-Host '  Plugins to install:' -ForegroundColor Cyan
    foreach ($p in $PluginsSource) {
        Write-Host "   - $($p.Name)" -ForegroundColor White
    }

    Write-Host ''
    Write-Host '  BetterDiscord plugins folder:' -ForegroundColor Cyan
    Write-Host "   $bd" -ForegroundColor DarkGray
    Write-Host "   $(Get-BetterDiscordStatus)" -ForegroundColor DarkGray

    Write-Host ''
    foreach ($p in $PluginsSource) {
        $dest = Join-Path $bd $p.Name
        Copy-Item -LiteralPath $p.FullName -Destination $dest -Force
        Write-Host "  [+] Installed: $($p.Name)" -ForegroundColor Green
    }

    return $true
}

function Process-Target([object]$target, [switch]$AllowInstall) {
    Write-Host ''
    Write-Host "  === $($target.Name) ===" -ForegroundColor Cyan

    $installed = Test-DiscordInstall $target.InstallRoot
    if (-not $installed) {
        if ($AllowInstall) {
            $installed = Ensure-DiscordTarget $target
        } else {
            Write-Host "  [!] $($target.Name) not found: $($target.InstallRoot)" -ForegroundColor Yellow
        }
    }

    if (-not $installed) {
        Write-Host "  [!] Skipping $($target.Name) (Discord not installed)." -ForegroundColor Yellow
        return $false
    }

    Ask-CloseRunning @($target) | Out-Null

    $bdOk = Ensure-BetterDiscord $target
    if (-not $bdOk) {
        Write-Host "  [!] BetterDiscord was not confirmed for $($target.Name). Plugin copy will still continue." -ForegroundColor Yellow
    }

    $copied = Install-PluginsToBetterDiscord
    if ($copied) {
        Write-Host ''
        Write-Host "  [+] Done for $($target.Name)." -ForegroundColor Green
        Write-Host '      Restart Discord and enable the plugin in Settings > Plugins (BetterDiscord).' -ForegroundColor Gray
    }
    return $copied
}

function Install-ToPortable {
    Write-Host ''
    $path = Read-Host '  Enter Discord portable/custom path (folder or Discord.exe)'
    if ([string]::IsNullOrWhiteSpace($path)) { return }

    $path = $path.Trim('"').Trim()
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $path = Split-Path -Parent $path
    }

    if (-not (Test-Path -LiteralPath $path)) {
        Write-Host '  [!] Path not found.' -ForegroundColor Red
        return
    }

    $name = Split-Path -Leaf $path
    $proc = $null
    $exe = Get-ChildItem -LiteralPath $path -Filter '*.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^Discord' } |
        Select-Object -First 1
    if ($exe) { $proc = [System.IO.Path]::GetFileNameWithoutExtension($exe.Name) }

    $fake = [pscustomobject]@{
        Key         = 'portable'
        Name        = "Discord Portable/Custom ($name)"
        Channel     = ''
        InstallRoot = $path
        ProcessName = $proc
        ExeName     = ''
        BdPlugins   = (Join-Path $env:APPDATA 'BetterDiscord\plugins')
        DownloadUrl = $null
        SetupName   = $null
    }

    Process-Target -target $fake
}

function Show-Menu {
    $targets = Get-DiscordTargets

    while ($true) {
        Write-Banner

        if ($PluginsSource -and $PluginsSource.Count -gt 0) {
            Write-Host "  Found $($PluginsSource.Count) plugin(s) in injector folder:" -ForegroundColor DarkGray
            foreach ($p in $PluginsSource) {
                Write-Host "   - $($p.Name)" -ForegroundColor DarkGray
            }
        } else {
            Write-Host '  No .plugin.js files found in injector folder.' -ForegroundColor Yellow
        }

        Write-Host ''
        Write-Host '  Select target:' -ForegroundColor White

        for ($i = 0; $i -lt $targets.Count; $i++) {
            $t = $targets[$i]
            $status = Get-InstallStatus $t
            $label = "  [$($i + 1)] $($t.Name) ($status)"
            if ($status -like 'found*') {
                Write-Host $label -ForegroundColor Gray
            } else {
                Write-Host $label -ForegroundColor DarkGray
            }
        }

        Write-Host '  [5] Discord Portable / Custom path' -ForegroundColor Gray
        Write-Host '  [6] All detected Discord installs (auto-setup BD + install plugins)' -ForegroundColor Gray
        Write-Host '  [7] Install missing Discord build + auto-setup + install plugins' -ForegroundColor Gray
        Write-Host '  [0] Exit' -ForegroundColor Gray
        Write-Host ''

        $choice = Read-Host '  Choice'
        switch ($choice) {
            '1' { Process-Target -target $targets[0] -AllowInstall; Pause-Continue }
            '2' { Process-Target -target $targets[1] -AllowInstall; Pause-Continue }
            '3' { Process-Target -target $targets[2] -AllowInstall; Pause-Continue }
            '4' { Process-Target -target $targets[3] -AllowInstall; Pause-Continue }
            '5' { Install-ToPortable; Pause-Continue }
            '6' {
                $found = @($targets | Where-Object { Test-DiscordInstall $_.InstallRoot })
                if ($found.Count -eq 0) {
                    Write-Host ''
                    Write-Host '  [!] No Discord installs detected. Use option 1-4 or 7 to install one automatically.' -ForegroundColor Yellow
                } else {
                    foreach ($t in $found) { Process-Target -target $t }
                }
                Pause-Continue
            }
            '7' {
                Write-Host ''
                Write-Host '  Which build do you want to install if missing?' -ForegroundColor White
                Write-Host '  [1] Discord Stable' -ForegroundColor Gray
                Write-Host '  [2] Discord Canary' -ForegroundColor Gray
                Write-Host '  [3] Discord PTB' -ForegroundColor Gray
                Write-Host '  [4] Discord Development' -ForegroundColor Gray
                Write-Host '  [5] All (Stable + Canary + PTB + Development)' -ForegroundColor Gray
                Write-Host '  [0] Back' -ForegroundColor Gray
                $pick = Read-Host '  Choice'
                switch ($pick) {
                    '1' { Process-Target -target $targets[0] -AllowInstall; Pause-Continue }
                    '2' { Process-Target -target $targets[1] -AllowInstall; Pause-Continue }
                    '3' { Process-Target -target $targets[2] -AllowInstall; Pause-Continue }
                    '4' { Process-Target -target $targets[3] -AllowInstall; Pause-Continue }
                    '5' { foreach ($t in $targets) { Process-Target -target $t -AllowInstall }; Pause-Continue }
                    default { }
                }
            }
            '0' { return }
            default { }
        }
    }
}

try {
    Show-Menu
} catch {
    Write-Host ''
    Write-Host "  [ERROR] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ''
    Read-Host '  Press Enter to exit' | Out-Null
}
