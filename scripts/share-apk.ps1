<#
  Share the signed APK over a temporary HTTPS tunnel.
  Run from the repo root in PowerShell:

      powershell -ExecutionPolicy Bypass -File .\scripts\share-apk.ps1

  Needs: cloudflared in PATH, and either Python or Node (npx) for the server.
  The link changes every run and stops working when you close this window.
  Your PC must stay on and awake.
#>

param(
    [string]$ApkPath = ".\flutter\build\app\outputs\flutter-apk\app-release.apk",
    [int]$Port = 8000
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ApkPath)) {
    Write-Host "APK not found: $ApkPath" -ForegroundColor Red
    Write-Host "Build it first:" -ForegroundColor Yellow
    Write-Host "  cd flutter"
    Write-Host "  flutter build apk --release --split-per-abi"
    exit 1
}

$shareDir = Join-Path (Get-Location) "share"
New-Item -ItemType Directory -Force -Path $shareDir | Out-Null
Copy-Item $ApkPath (Join-Path $shareDir "studysync.apk") -Force
Write-Host "APK copied to .\share\studysync.apk"

# Pick a static file server.
$server = $null
$serverArgs = @()
if (Get-Command python -ErrorAction SilentlyContinue) {
    $server = "python"
    $serverArgs = @("-m", "http.server", "$Port")
} elseif (Get-Command npx -ErrorAction SilentlyContinue) {
    $server = "cmd.exe"
    $serverArgs = @("/c", "npx --yes serve -l $Port .")
} elseif (Get-Command py -ErrorAction SilentlyContinue) {
    $server = "py"
    $serverArgs = @("-m", "http.server", "$Port")
} else {
    Write-Host "No python or npx found. Install Python from python.org, then retry." -ForegroundColor Red
    exit 1
}

if (-not (Get-Command cloudflared -ErrorAction SilentlyContinue)) {
    Write-Host "cloudflared is not installed." -ForegroundColor Yellow
    Write-Host "Install it with:  winget install --id Cloudflare.cloudflared"
    Write-Host "Then run this script again."
    exit 1
}

Write-Host "Starting file server on port $Port ..."
$serverProcess = Start-Process -FilePath $server -ArgumentList $serverArgs `
    -WorkingDirectory $shareDir -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2

Write-Host "Opening Cloudflare quick tunnel ..."
$logFile = Join-Path $env:TEMP "studysync-tunnel.log"
if (Test-Path $logFile) { Remove-Item $logFile -Force }

$tunnelProcess = Start-Process -FilePath "cloudflared" `
    -ArgumentList @("tunnel", "--url", "http://localhost:$Port", "--no-autoupdate") `
    -RedirectStandardError $logFile -RedirectStandardOutput "$logFile.out" `
    -PassThru -WindowStyle Hidden

$url = $null
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 750
    if (Test-Path $logFile) {
        $match = Select-String -Path $logFile -Pattern "https://[a-z0-9-]+\.trycloudflare\.com" -AllMatches |
            Select-Object -First 1
        if ($match) {
            $url = $match.Matches[0].Value
            break
        }
    }
}

if (-not $url) {
    Write-Host "Could not read the tunnel URL. Check $logFile" -ForegroundColor Red
    Stop-Process -Id $serverProcess.Id -ErrorAction SilentlyContinue
    Stop-Process -Id $tunnelProcess.Id -ErrorAction SilentlyContinue
    exit 1
}

$apkUrl = "$url/studysync.apk"
Write-Host ""
Write-Host "Share this link (valid only while this window is open):" -ForegroundColor Green
Write-Host "  $apkUrl" -ForegroundColor Cyan
Write-Host ""
Write-Host "Scan with the phone camera:"

# Terminal QR code without extra modules: use a tiny embedded ASCII table.
function Write-Qr {
    param([string]$Text)
    if (Get-Command qrencode -ErrorAction SilentlyContinue) {
        qrencode -t ANSIUTF8 $Text
        return
    }
    Write-Host "(Install qrencode for a QR code, or type the link on the phone.)" -ForegroundColor Yellow
}
Write-Qr -Text $apkUrl

Write-Host ""
Write-Host "Press Enter to stop sharing."
Read-Host | Out-Null
Stop-Process -Id $tunnelProcess.Id -ErrorAction SilentlyContinue
Stop-Process -Id $serverProcess.Id -ErrorAction SilentlyContinue
Write-Host "Sharing stopped."
