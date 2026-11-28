param(
    [string]$Template = "$PSScriptRoot\fpsgraph.apk",   # 含 META-INF/xposed 与 assets/xposed_init 的模板包
    [string]$SrcDir   = "$PSScriptRoot\src",
    [string]$Out      = "$PSScriptRoot\fpsgraph_build.apk"
)

# 重建模块 APK：
#   1) smali -> classes.dex
#   2) 以模板包为底逐条重打 zip（resources.arsc 必须 STORED，否则 PMS 报 -124）
#   3) zipalign -f 4  4) apksigner（debug.keystore）
# 注意：build-tools 目录里的 exe 在自身目录写文件会报“数据无效(13)”，
# 所以 zipalign 先复制到可写目录再执行；apksigner.bat 必须留在原目录（依赖 ../framework）。

$ErrorActionPreference = 'Stop'

$Java     = 'C:\Program Files (x86)\Common Files\Oracle\Java\java8path\java.exe'
$SmaliDir = 'C:\Users\Dohn\AppData\Local\Temp\buildtools_smali'
$BuildTools = 'C:\Users\Dohn\Desktop\DSH\tools\bt34\android-14'
$Keystore = "$PSScriptRoot\debug.keystore"

$Work = Join-Path $env:TEMP ("fpsbuild_" + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Path $Work | Out-Null
$Dex = Join-Path $Work 'classes.dex'

# 1) 编译 dex
$cp = @(
    "$SmaliDir\smali.jar", "$SmaliDir\dexlib2.jar", "$SmaliDir\guava.jar",
    "$SmaliDir\antlr.jar", "$SmaliDir\antlr3.jar", "$SmaliDir\jcommander.jar", "$SmaliDir\util.jar"
) -join ';'
& $Java -cp $cp org.jf.smali.Main assemble -a 28 -o $Dex $SrcDir
if (-not (Test-Path $Dex)) { throw 'smali assemble failed' }

# 2) 重打 zip
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$Unsigned = Join-Path $Work 'unsigned.apk'
$src = [IO.Compression.ZipFile]::OpenRead($Template)
try {
    $fs  = [IO.File]::Create($Unsigned)
    $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    foreach ($e in $src.Entries) {
        $n = $e.FullName
        # 丢掉旧签名文件，让 apksigner 重新签
        if ($n -like 'META-INF/ANDROID*' -or $n -eq 'META-INF/MANIFEST.MF') { continue }
        $level = if ($n -eq 'resources.arsc') { [IO.Compression.CompressionLevel]::NoCompression }
                 else { [IO.Compression.CompressionLevel]::Optimal }
        $ne = $zip.CreateEntry($n, $level)
        $ne.LastWriteTime = [DateTimeOffset]::new(1981, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
        if ($n -eq 'classes.dex') { $bytes = [IO.File]::ReadAllBytes($Dex) }
        else {
            $ms = New-Object IO.MemoryStream
            $s = $e.Open(); $s.CopyTo($ms); $s.Dispose()
            $bytes = $ms.ToArray(); $ms.Dispose()
        }
        $t = $ne.Open(); $t.Write($bytes, 0, $bytes.Length); $t.Dispose()
    }
    $zip.Dispose(); $fs.Dispose()
} finally { $src.Dispose() }

# 3) 对齐（zipalign 拷到可写目录再跑）
$ZipAlign = Join-Path $Work 'zipalign.exe'
Copy-Item "$BuildTools\zipalign.exe" $ZipAlign -Force
$Aligned = Join-Path $Work 'aligned.apk'
& $ZipAlign -f 4 $Unsigned $Aligned
if ($LASTEXITCODE -ne 0) { throw 'zipalign failed' }

# 4) 签名
& "$BuildTools\apksigner.bat" sign `
    --ks $Keystore `
    --ks-pass pass:android `
    --key-pass pass:android `
    --ks-key-alias androiddebugkey `
    --out $Out $Aligned
if ($LASTEXITCODE -ne 0) { throw 'apksigner failed' }

& "$BuildTools\apksigner.bat" verify --print-certs $Out | Select-Object -First 2

Write-Output "Signed APK: $Out ($((Get-Item $Out).Length) bytes)"
Write-Output "工作目录（可删）：$Work"
