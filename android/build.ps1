# Windows PowerShell 5.1+ or pwsh, JDK 17 and Android SDK 35 and Node.js 24+.
[CmdletBinding()]
param(
    [string]$JavaHome = $env:JAVA_HOME,
    [string]$Sdk = $env:ANDROID_HOME,
    [string]$ToolsVersion = '35.0.0',
    [switch]$InitSigningKey
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Join-Path $env:LOCALAPPDATA 'PersonalHealthIntel'
if (!$JavaHome) {
    $JavaHome = (Get-ChildItem -Directory "$root\tools\jdk" | Select-Object -First 1).FullName
}
if ($Sdk) {
    $bt = "$Sdk\build-tools\$ToolsVersion"
    $platform = "$Sdk\platforms\android-35\android.jar"
} else {
    $bt = "$root\tools\build-tools\android-15"
    $platform = "$root\tools\platform\android-35\android.jar"
}
$src = "$PSScriptRoot\app\src\main"
$sign = "$root\signing"
$out = "$PSScriptRoot\build"
$dist = Join-Path (Split-Path -Parent $PSScriptRoot) 'release'
$apk = "$dist\PersonalHealthIntel-Android-1.2.1.apk"
foreach ($file in @("$JavaHome\bin\javac.exe","$bt\aapt2.exe","$bt\lib\d8.jar","$bt\lib\apksigner.jar",$platform)) {
    if (!(Test-Path -LiteralPath $file)) { throw "Required tool is missing: $file" }
}
function Invoke-BuildTool([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Build failed in $Program ($LASTEXITCODE)" }
}
# Use a fresh output directory to avoid carrying stale classes into the APK.
$work = Join-Path $out ([guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path "$work\classes","$work\dex",$sign,$dist | Out-Null
$web = "$PSScriptRoot\web"
if (!(Test-Path -LiteralPath "$web\node_modules\esbuild\package.json") -or !(Test-Path -LiteralPath "$web\node_modules\@noble\ciphers\package.json") -or !(Test-Path -LiteralPath "$web\node_modules\qrcode-generator\package.json")) {
    Invoke-BuildTool "npm.cmd" @('ci','--prefix',$web,'--ignore-scripts','--no-audit','--no-fund')
}
Invoke-BuildTool "node.exe" @("$web\build.mjs","$work\web-assets")
Invoke-BuildTool "$bt\aapt2.exe" @('compile','--dir',"$src\res",'-o',"$work\resources.zip")
Invoke-BuildTool "$bt\aapt2.exe" @('link','-o',"$work\unsigned.apk",'-I',$platform,'--manifest',"$src\AndroidManifest.xml",'-A',"$src\assets",'-A',"$work\web-assets","$work\resources.zip")
$files = @(Get-ChildItem "$src\java" -Recurse -Filter *.java | ForEach-Object { $_.FullName })
Invoke-BuildTool "$JavaHome\bin\javac.exe" (@('-encoding','UTF-8','--release','8','-classpath',$platform,'-d',"$work\classes") + $files)
Invoke-BuildTool "$JavaHome\bin\jar.exe" @('cf',"$work\classes.jar",'-C',"$work\classes",'.')
Invoke-BuildTool "$JavaHome\bin\java.exe" @('-cp',"$bt\lib\d8.jar",'com.android.tools.r8.D8','--min-api','28','--lib',$platform,'--output',"$work\dex","$work\classes.jar")
Invoke-BuildTool "$JavaHome\bin\jar.exe" @('uf',"$work\unsigned.apk",'-C',"$work\dex",'classes.dex')
Invoke-BuildTool "$bt\zipalign.exe" @('-p','4',"$work\unsigned.apk","$work\aligned.apk")
$key = "$sign\release.p12"
$pass = "$sign\password.dpapi"
try {
    if (!(Test-Path -LiteralPath $key)) {
        if (!$InitSigningKey -or (Test-Path -LiteralPath $pass) -or (Test-Path -LiteralPath $apk)) {
            throw 'Missing release key. Restore the original key to issue updates. Only for a new app use -InitSigningKey.'
        }
        $bytes = New-Object byte[] 32
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        $rng.GetBytes($bytes)
        $rng.Dispose()
        $env:PHI_SIGN_SECRET = [Convert]::ToBase64String($bytes)
        ConvertTo-SecureString $env:PHI_SIGN_SECRET -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $pass -Encoding ASCII
        Invoke-BuildTool "$JavaHome\bin\keytool.exe" @('-genkeypair','-keystore',$key,'-storetype','PKCS12','-storepass:env','PHI_SIGN_SECRET','-alias','phi','-keyalg','RSA','-keysize','3072','-validity','11000','-dname','CN=Personal Health Intel')
    } else {
        $secure = Get-Content -LiteralPath $pass | ConvertTo-SecureString
        $env:PHI_SIGN_SECRET = [Net.NetworkCredential]::new('', $secure).Password
    }
    $signer = @('-jar',"$bt\lib\apksigner.jar")
    Invoke-BuildTool "$JavaHome\bin\java.exe" ($signer + @('sign','--min-sdk-version','24','--ks',$key,'--ks-pass','env:PHI_SIGN_SECRET','--ks-key-alias','phi','--v4-signing-enabled','false','--out',"$work\signed.apk","$work\aligned.apk"))
    Invoke-BuildTool "$JavaHome\bin\java.exe" ($signer + @('verify','--min-sdk-version','24','--verbose','--print-certs',"$work\signed.apk"))
    Invoke-BuildTool "$bt\zipalign.exe" @('-c','4',"$work\signed.apk")
    Copy-Item -LiteralPath "$work\signed.apk" -Destination $apk -Force
    $hash = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $(Split-Path -Leaf $apk)" | Set-Content -LiteralPath "$apk.sha256" -Encoding ASCII
    Write-Output "$apk  SHA256 $hash"
} finally {
    Remove-Item Env:\PHI_SIGN_SECRET -ErrorAction SilentlyContinue
}
