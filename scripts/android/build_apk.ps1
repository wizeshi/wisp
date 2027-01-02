[CmdletBinding()]
param(
    [string]$BuildName,
    [string]$BuildNumber,
    [switch]$BumpBuild
)

$ErrorActionPreference = 'Stop'

$repoRoot   = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$appDir     = Join-Path $repoRoot "apps\wisp_app"
$releaseDir = Join-Path $repoRoot "dist\release"
$outputApk  = Join-Path $releaseDir "wisp_android_arm64.apk"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error "flutter not found on PATH. Install it or run from a shell where it's available."
    exit 1
}

Write-Host "[build_apk] Resolving workspace dependencies..."
Push-Location $repoRoot
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
} finally {
    Pop-Location
}

Push-Location $appDir
try {
    if ($BumpBuild) {
        if (Get-Command cider -ErrorAction SilentlyContinue) {
            Write-Host "[build_apk] Bumping build number with cider..."
            try {
                cider bump build
            } catch {
                Write-Warning "[build_apk] cider bump build failed. Continuing..."
            }
        } else {
            Write-Warning "[build_apk] cider not found on PATH; skipping -BumpBuild."
        }
    }

    # Keep --split-per-abi with android-arm64 so Flutter applies the expected
    # ABI-split versionCode offset (2000 + buildNumber) for in-place upgrades.
    $buildArgs = @("build", "apk", "--release", "--target-platform", "android-arm64", "--split-per-abi")
    if ($BuildName)   { $buildArgs += @("--build-name=$BuildName") }
    if ($BuildNumber) { $buildArgs += @("--build-number=$BuildNumber") }

    Write-Host "[build_apk] Building wisp_app for Android arm64 (release)..."
    flutter @buildArgs
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed" }
} finally {
    Pop-Location
}

$builtApk = Join-Path $appDir "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
if (-not (Test-Path $builtApk)) {
    Write-Error "Expected built APK at $builtApk, but it wasn't found."
    exit 1
}

New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
Write-Host "[build_apk] Copying APK to $outputApk..."
Copy-Item -Path $builtApk -Destination $outputApk -Force

Write-Host "`n[build_apk] Android arm64 APK ready: $outputApk"
