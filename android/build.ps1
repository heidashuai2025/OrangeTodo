<#
  橙子待办 · APK 构建脚本（Windows / PowerShell 7）

  用法：
    pwsh -File build.ps1                          # 打包 1.0 版
    pwsh -File build.ps1 -Version 1.1             # 打包 1.1 版
    pwsh -File build.ps1 -Version 1.1 -SdkRoot D:\android-sdk

  签名口令：
    不写在源码里。首次使用时设置一次环境变量，或每次用 -StorePass 传入：
      $env:ORANGE_KS_PASS = "你的口令"
      pwsh -File build.ps1 -StorePass "你的口令"

  说明：
    · 首次运行若没有工具链，会自动从国内镜像下载 JDK17 + build-tools + platform，
      解压到本目录下的 .toolchain（已加入 .gitignore），约 300MB，后续复用。
    · 会自动把上级目录的 index.html 同步进 assets，改完网页直接跑本脚本即可。
    · APK 输出到 release 目录，使用「签名密钥-release.jks」签名；密钥不存在则新建。
#>

param(
    [string]$Version  = "1.0",
    [string]$SdkRoot  = "",
    [string]$Keystore = "",
    [string]$StorePass = $env:ORANGE_KS_PASS,
    [string]$Alias     = "orange"
)

$ErrorActionPreference = 'Stop'
$here    = $PSScriptRoot
$projRoot = Split-Path -Parent $here
$work    = Join-Path $here 'build'
$dist    = Join-Path $projRoot 'release'
$assets  = Join-Path $here 'assets'

function Write-Step([string]$msg){ Write-Host "==> $msg" -ForegroundColor Cyan }

# ---------- 1. 工具链 ----------
function Get-Toolchain([string]$root){
    if(-not (Test-Path -LiteralPath $root)){ New-Item -ItemType Directory -Force -Path $root | Out-Null }

    $jdk = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
           Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'bin\javac.exe') } |
           Select-Object -First 1

    $aapt2 = Get-ChildItem -LiteralPath $root -Recurse -Filter 'aapt2.exe' -ErrorAction SilentlyContinue |
             Select-Object -First 1

    $jar = Get-ChildItem -LiteralPath $root -Recurse -Filter 'android.jar' -ErrorAction SilentlyContinue |
           Select-Object -First 1

    if($jdk -and $aapt2 -and $jar){
        return [pscustomobject]@{
            Jdk  = $jdk.FullName
            Bt   = $aapt2.DirectoryName
            Plat = $jar.FullName
        }
    }
    return $null
}

function Invoke-Download([string]$url, [string]$out){
    Write-Step "下载 $(Split-Path $out -Leaf)"
    if(Get-Command curl.exe -ErrorAction SilentlyContinue){
        & curl.exe -L --retry 3 --retry-delay 3 --max-time 1800 -o $out $url -s -w "    http=%{http_code} size=%{size_download}`n"
        if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $out) -or (Get-Item $out).Length -lt 1MB){
            throw "下载失败：$url"
        }
    }else{
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing -TimeoutSec 1800
    }
}

$tc = $null
if(-not [string]::IsNullOrWhiteSpace($SdkRoot)){
    $tc = Get-Toolchain $SdkRoot
    if(-not $tc){ throw "指定的工具链不完整：$SdkRoot（需要 JDK、build-tools、platform）" }
}else{
    $candidates = @(
        $env:ANDROID_SDK_ROOT,
        $env:ANDROID_HOME,
        (Join-Path $here '.toolchain'),
        (Join-Path $env:TEMP 'android-build\sdk'),
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach($cand in $candidates){
        if(-not (Test-Path -LiteralPath $cand)){ continue }
        $found = Get-Toolchain $cand
        if($found){ $SdkRoot = $cand; $tc = $found; break }
    }
    if(-not $tc){ $SdkRoot = Join-Path $here '.toolchain' }
}
if(-not $tc){
    Write-Step "未找到完整工具链，开始准备到 $SdkRoot"
    New-Item -ItemType Directory -Force -Path $SdkRoot | Out-Null
    $dl = Join-Path $SdkRoot 'dl'
    New-Item -ItemType Directory -Force -Path $dl | Out-Null

    $pkgs = @(
        @{u='https://mirrors.tuna.tsinghua.edu.cn/Adoptium/17/jdk/x64/windows/OpenJDK17U-jdk_x64_windows_hotspot_17.0.21.1_2.zip'; f='jdk17.zip'},
        @{u='https://mirrors.cloud.tencent.com/AndroidSDK/build-tools_r34-windows.zip'; f='build-tools.zip'},
        @{u='https://mirrors.cloud.tencent.com/AndroidSDK/platform-35_r01.zip'; f='platform.zip'}
    )
    foreach($p in $pkgs){
        $out = Join-Path $dl $p.f
        if(-not (Test-Path -LiteralPath $out) -or (Get-Item $out).Length -lt 1MB){
            Invoke-Download $p.u $out
        }
    }

    Write-Step '解压工具链'
    & tar.exe -xf (Join-Path $dl 'jdk17.zip') -C $SdkRoot
    New-Item -ItemType Directory -Force -Path (Join-Path $SdkRoot 'build-tools'),(Join-Path $SdkRoot 'platforms') | Out-Null
    & tar.exe -xf (Join-Path $dl 'build-tools.zip') -C (Join-Path $SdkRoot 'build-tools')
    & tar.exe -xf (Join-Path $dl 'platform.zip') -C (Join-Path $SdkRoot 'platforms')

    $tc = Get-Toolchain $SdkRoot
    if(-not $tc){ throw '工具链解压后仍不完整，请检查下载包' }
}

$env:JAVA_HOME = $tc.Jdk
$env:Path = "$($tc.Jdk)\bin;$($tc.Bt);$env:Path"
Write-Step "JDK: $($tc.Jdk)"
Write-Step "build-tools: $($tc.Bt)"

# ---------- 2. 同步网页 ----------
$srcHtml = Join-Path $projRoot 'index.html'
if(Test-Path -LiteralPath $srcHtml){
    New-Item -ItemType Directory -Force -Path $assets | Out-Null
    Copy-Item -LiteralPath $srcHtml -Destination (Join-Path $assets 'index.html') -Force
    Write-Step '已同步 index.html -> assets\index.html'
}else{
    throw "找不到上级目录的 index.html"
}

# ---------- 3. 资源 ----------
New-Item -ItemType Directory -Force -Path $work,$dist | Out-Null
$resZip = Join-Path $work 'res.zip'
$aapt2   = Join-Path $tc.Bt 'aapt2.exe'
$baseApk = Join-Path $work 'base.apk'
$genDir  = Join-Path $work 'gen'

Write-Step '编译资源'
& $aapt2 compile --dir (Join-Path $here 'res') -o $resZip
if($LASTEXITCODE -ne 0){ throw 'aapt2 compile 失败' }

$verCode = [int]([double]$Version * 10)
Write-Step "链接资源（v$Version / code $verCode）"
& $aapt2 link -o $baseApk -I $tc.Plat --manifest (Join-Path $here 'AndroidManifest.xml') `
    --java $genDir -A $assets --min-sdk-version 21 --target-sdk-version 34 `
    --version-code $verCode --version-name $Version $resZip
if($LASTEXITCODE -ne 0){ throw 'aapt2 link 失败' }

# ---------- 4. Java ----------
Write-Step '编译 Java'
$srcs = @(Get-ChildItem (Join-Path $here 'src'),$genDir -Recurse -Filter *.java -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
if($srcs.Count -eq 0){ throw '未找到 Java 源码' }
$classesDir = Join-Path $work 'classes'
& (Join-Path $tc.Jdk 'bin\javac.exe') -encoding UTF-8 -nowarn -source 11 -target 11 -classpath $tc.Plat -d $classesDir $srcs
if($LASTEXITCODE -ne 0){ throw 'javac 失败' }

Write-Step '转换为 dex'
$classesJar = Join-Path $work 'classes.jar'
& (Join-Path $tc.Jdk 'bin\jar.exe') cf $classesJar -C $classesDir .
if($LASTEXITCODE -ne 0){ throw 'jar 打包失败' }
$dexDir = Join-Path $work 'dex'
New-Item -ItemType Directory -Force -Path $dexDir | Out-Null
& (Join-Path $tc.Bt 'd8.bat') --min-api 21 --lib $tc.Plat --output $dexDir $classesJar
if($LASTEXITCODE -ne 0){ throw 'd8 失败' }

# ---------- 5. 合入 dex ----------
Write-Step '合入 classes.dex'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($baseApk,'Update')
$old = $zip.GetEntry('classes.dex')
if($old){ $old.Delete() }
[void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $dexDir 'classes.dex'), 'classes.dex', [System.IO.Compression.CompressionLevel]::Optimal)
$zip.Dispose()

# ---------- 6. 对齐 + 签名 ----------
$aapt2Align = Join-Path $tc.Bt 'zipalign.exe'
$aligned = Join-Path $work 'aligned.apk'
Write-Step '对齐'
& $aapt2Align -f -p 4 $baseApk $aligned
if($LASTEXITCODE -ne 0){ throw 'zipalign 失败' }

if([string]::IsNullOrWhiteSpace($Keystore)){
    foreach($cand in @((Join-Path $projRoot '签名密钥-release.jks'), (Join-Path $here '签名密钥-release.jks'))){
        if(Test-Path -LiteralPath $cand){ $Keystore = $cand; break }
    }
    if([string]::IsNullOrWhiteSpace($Keystore)){ $Keystore = Join-Path $here '签名密钥-release.jks' }
}

if([string]::IsNullOrWhiteSpace($StorePass)){
    throw '缺少签名口令：请先设置环境变量 ORANGE_KS_PASS，或用 -StorePass 传入。'
}

if(-not (Test-Path -LiteralPath $Keystore)){
    Write-Step '生成签名密钥'
    & (Join-Path $tc.Jdk 'bin\keytool.exe') -genkeypair -keystore $Keystore -alias $Alias -keyalg RSA -keysize 2048 `
        -validity 10000 -storepass $StorePass -keypass $StorePass `
        -dname "CN=Orange Todo, O=Orange, L=Changsha, ST=Hunan, C=CN"
    if($LASTEXITCODE -ne 0){ throw 'keytool 失败' }
}

Write-Step '签名'
$outApk = Join-Path $dist ("orange-todo-v$Version.apk")
& (Join-Path $tc.Bt 'apksigner.bat') sign --ks $Keystore --ks-key-alias $Alias `
    --ks-pass "pass:$StorePass" --key-pass "pass:$StorePass" `
    --v1-signing-enabled true --v2-signing-enabled true --v4-signing-enabled false --min-sdk-version 21 `
    --out $outApk $aligned
if($LASTEXITCODE -ne 0){ throw 'apksigner 签名失败' }

& (Join-Path $tc.Bt 'apksigner.bat') verify --min-sdk-version 21 $outApk
if($LASTEXITCODE -ne 0){ throw '签名校验失败' }

$size = [math]::Round((Get-Item $outApk).Length / 1KB, 1)
Write-Host ""
Write-Host "打包完成：$outApk（$size KB）" -ForegroundColor Green
