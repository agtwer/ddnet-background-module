# ddnet-background-module - installer (Windows / PowerShell)
#
# Applies the custom-background feature to a DDNet source tree (supported bases: DDNet official 20.1 - 20.3).
#
#   powershell -ExecutionPolicy Bypass -File apply.ps1 -Target C:\path\to\client
#
# Options:
#   -Target <dir>   source tree to patch (default: current directory)
#   -CheckOnly      only test whether the patch applies cleanly
#   -Revert         remove the feature again (reverse-apply)
#   -Reject         apply what fits and leave .rej files for the rest
#                   (use this when some hunks do not apply)
param(
    [string]$Target = ".",
    [switch]$CheckOnly,
    [switch]$Revert,
    [switch]$Reject
)

$ErrorActionPreference = 'Stop'
$moduleDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$patch = Join-Path $moduleDir 'patch\ddnet-20.1.patch'

if (-not (Test-Path $patch)) { throw "patch not found: $patch" }
if (-not (Test-Path $Target)) { throw "target not found: $Target" }
$Target = (Resolve-Path $Target).Path


# --- pick the patch for this tree's version (20.2+ needs the Tooltips API fix) ---
$verFile = Join-Path $Target 'src\game\version.h'
$ver = ''
if (Test-Path $verFile) {
    $m = Select-String -Path $verFile -Pattern '#define\s+GAME_RELEASE_VERSION_INTERNAL\s+(\S+)' | Select-Object -First 1
    if ($m) { $ver = $m.Matches[0].Groups[1].Value }
}
if ($ver -match '^20\.(2|2\.1|3)$') { $patch = Join-Path $moduleDir 'patch\ddnet-20.2.patch' }
Write-Host "Detected DDNet version: $(if ($ver) { $ver } else { 'unknown' }) -> $(Split-Path -Leaf $patch)" -ForegroundColor Cyan
if (-not (Test-Path $patch)) { throw "patch not found: $patch" }
# --- sanity + base detection -------------------------------------------------
$marker = Join-Path $Target 'src\game\client\components\menus.cpp'
if (-not (Test-Path $marker)) {
    throw "'$Target' does not look like a DDNet-family client source tree (src\game\client\components\menus.cpp missing)"
}
$isTClient = Test-Path (Join-Path $Target 'src\engine\shared\config_variables_tclient.h')
$base = if ($isTClient) { 'TClient / other fork' } else { 'DDNet official' }
Write-Host "Detected base: $base" -ForegroundColor Cyan
if ($isTClient -and -not $CheckOnly) {
    Write-Host "[i] this module ships patches for DDNet official 20.1 - 20.3." -ForegroundColor Yellow
    Write-Host "    On other bases run with -Reject to apply the parts that fit, then fix the rest by hand." -ForegroundColor Yellow
}
$already = Test-Path (Join-Path $Target 'src\game\client\components\custom_background.cpp')
if ($already -and -not $Revert) {
    Write-Host "[!] this tree already contains the background feature (custom_background.cpp present)." -ForegroundColor Yellow
    Write-Host "    Nothing to do. Use -Revert to remove it." -ForegroundColor Yellow
    exit 0
}

# --- apply / check / revert --------------------------------------------------
Push-Location $Target
try {
    $gitArgs = @('apply', '--verbose', '--whitespace=nowarn')
    if ($Revert)    { $gitArgs += '-R' }
    if ($CheckOnly) { $gitArgs += '--check' }
    if ($Reject)    { $gitArgs += '--reject' }
    if ($already -or $Revert) { $gitArgs += '--3way' }
    $gitArgs += $patch
    Write-Host "> git $($gitArgs -join ' ')" -ForegroundColor DarkGray
    & git @gitArgs
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}

if ($code -ne 0) {
    if ($Reject) {
        $rej = Get-ChildItem $Target -Recurse -Filter '*.rej' -ErrorAction SilentlyContinue
        Write-Host ""
        Write-Host "[!] partial apply: $($rej.Count) hunk(s) rejected and written to .rej files." -ForegroundColor Yellow
        foreach ($r in $rej) { Write-Host "    $($r.FullName.Replace($Target + '\', ''))" -ForegroundColor Yellow }
        Write-Host "    Fix them by hand using the hunk context in $patch, then delete the .rej files." -ForegroundColor Yellow
        exit 0
    }
    Write-Host ""
    Write-Host "[x] git apply failed (exit $code)." -ForegroundColor Red
    Write-Host "    Common causes: the tree is not a supported DDNet official version (20.1 - 20.3), or it already" -ForegroundColor Red
    Write-Host "    has local modifications in the touched files. Re-run with -Reject to see which hunks clash." -ForegroundColor Red
    exit $code
}

if ($CheckOnly) { Write-Host "[ok] patch applies cleanly." -ForegroundColor Green; exit 0 }
if ($Revert)    { Write-Host "[ok] feature removed (files deleted, hooks reverted)." -ForegroundColor Green; exit 0 }

Write-Host "[ok] background module installed into $Target" -ForegroundColor Green
Write-Host ""
Write-Host "Next steps" -ForegroundColor Cyan
Write-Host "  1) FFmpeg (video only): replace the ddnet-libs FFmpeg DLLs with the BtbN 8.1 shared build"
Write-Host "     (avcodec-62, avformat-62, avutil-60, swresample-6, swscale-9); cmake/FindFFMPEG.cmake is already"
Write-Host "     patched to those names. Without it, images work but video files cannot be opened."
Write-Host "  2) Build:  cmake -A x64 -DVULKAN=OFF -DDOWNLOAD_GTEST=OFF .   then   cmake --build . --config Release --target game-client"
Write-Host "  3) Run, then: Settings -> Background, and put your files into <save dir>\Background"
Write-Host "     (Windows save dir: %APPDATA%\DDNet)"
