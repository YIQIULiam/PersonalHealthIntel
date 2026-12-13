# Install only to a single, explicitly USB-authorized physical phone.
[CmdletBinding()]
param([switch]$CheckOnly)
$ErrorActionPreference = 'Stop'
$apk = Join-Path (Split-Path -Parent $PSScriptRoot) 'release\PersonalHealthIntel-Android-1.0.0.apk'
$hash = ((Get-Content -Raw -LiteralPath "$apk.sha256").Trim() -split '\s+')[0]
if ($hash -ne (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash) { throw 'APK checksum mismatch.' }
$adb = "$env:LOCALAPPDATA\PersonalHealthIntel\tools\adb\platform-tools\adb.exe"
if (!(Test-Path -LiteralPath $adb)) { $adb = (Get-Command adb.exe -ErrorAction Stop).Source }
if ($CheckOnly) {
    Write-Output 'APK checksum OK. No device changed.'
    & $adb devices -l
    exit $LASTEXITCODE
}
$serial = & $adb -d get-serialno
if ($LASTEXITCODE -ne 0 -or !$serial -or $serial -eq 'unknown') {
    throw 'Connect exactly one phone via USB and authorize this computer on the phone.'
}
& $adb -s $serial install -r $apk
if ($LASTEXITCODE -ne 0) { throw 'Installation failed. Keep the installed app and its data.' }
Write-Output 'Installation complete.'
