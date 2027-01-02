[CmdletBinding()]
param(
    [switch]$SkipAppBuild,
    [string]$Version = "0.0.0"
)

$ErrorActionPreference = 'Stop'

$repoRoot        = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$installerDir    = Join-Path $repoRoot "apps\wisp_installer"
$appPayloadDir   = Join-Path $repoRoot "dist\windows\app"
$installerBuildRoot = Join-Path $installerDir "build\windows\x64\runner\Release"
$releaseDir         = Join-Path $repoRoot "dist\release"
$toolsDir           = Join-Path $PSScriptRoot "tools"
$sevenZrExe         = Join-Path $toolsDir "7zip\7zr.exe"
$sfxStub            = Join-Path $toolsDir "7zip\7zSD.sfx"
$rceditExe          = Join-Path $toolsDir "rcedit-x64.exe"
$sfxManifest        = Join-Path $PSScriptRoot "extras\sfx.manifest"
$installerIcon      = Join-Path $installerDir "windows\runner\resources\app_icon.ico"

& (Join-Path $PSScriptRoot "setup.ps1")

if (-not $SkipAppBuild) {
    & (Join-Path $PSScriptRoot "build_app.ps1") -SkipSetup
}

if (-not (Test-Path $appPayloadDir)) {
    Write-Error "No app build found at $appPayloadDir. Run build_app.ps1 first, or omit -SkipAppBuild."
    exit 1
}

# --- Build the installer app itself ------------------------------------
Write-Host "Building wisp_installer for Windows (release)..."
Push-Location $repoRoot
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
} finally {
    Pop-Location
}

Push-Location $installerDir
try {
    try {
        cider bump build;
    } catch {
        Write-Warning "cider bump build failed. Continuing with flutter build..."
    }
    flutter build windows --release --build-name="$Version"
    if ($LASTEXITCODE -ne 0) { throw "flutter build windows (installer) failed" }
} finally {
    Pop-Location
}

if (-not (Test-Path $installerBuildRoot)) {
    Write-Error "Expected installer build output at $installerBuildRoot but it wasn't found."
    exit 1
}

Write-Host "Copying VC++ runtime DLLs into the installer build output..."
$vcRuntimeDlls = @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
foreach ($dll in $vcRuntimeDlls) {
    Copy-Item -Path (Join-Path "$env:SystemRoot\System32" $dll) -Destination $installerBuildRoot -Force
}

# --- Stage the app payload next to the raw installer exe ----------------
$payloadTarget = Join-Path $installerBuildRoot "payload"
Write-Host "Staging app payload into $payloadTarget..."
if (Test-Path $payloadTarget) { Remove-Item $payloadTarget -Recurse -Force }
Copy-Item -Path $appPayloadDir -Destination $payloadTarget -Recurse -Force

# --- Pack as 7-Zip Self-Extracting Executable ----------------------------
foreach ($requiredTool in @($sevenZrExe, $sfxStub, $rceditExe)) {
    if (-not (Test-Path $requiredTool)) {
        Write-Error "$requiredTool not found. Run setup.ps1 first."
        exit 1
    }
}
foreach ($requiredAsset in @($sfxManifest, $installerIcon)) {
    if (-not (Test-Path $requiredAsset)) {
        Write-Error "Required asset not found: $requiredAsset"
        exit 1
    }
}

New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
$outputExe = Join-Path $releaseDir "wisp_windows_x64.exe"

$sfxWorkDir = Join-Path $env:TEMP ("wisp_sfx_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $sfxWorkDir | Out-Null

try {
    $stagedSfx = Join-Path $sfxWorkDir "7zSD.sfx"
    Copy-Item -Path $sfxStub -Destination $stagedSfx -Force

    # Derive a numeric 4-part version (e.g. 1.2.3.0) so pre-release suffixes
    # like "1.2.3-beta.1" don't fail rcedit's fixed version header check.
    $numericVersion = "0.0.0.0"
    if ($Version -match '^(\d+(?:\.\d+){0,3})') {
        $parts = @($Matches[1].Split('.'))
        while ($parts.Count -lt 4) { $parts += "0" }
        $numericVersion = ($parts[0..3] -join '.')
    }

    Write-Host "Stamping icon, version info, and manifest onto 7zSD.sfx..."
    & $rceditExe $stagedSfx `
        --set-icon $installerIcon `
        --application-manifest $sfxManifest `
        --set-file-version $numericVersion `
        --set-product-version $numericVersion `
        --set-version-string "CompanyName" "dev.wizeshi" `
        --set-version-string "FileDescription" "wisp Setup" `
        --set-version-string "InternalName" "wisp_installer" `
        --set-version-string "LegalCopyright" "Copyright © 2026 dev.wizeshi." `
        --set-version-string "OriginalFilename" "wisp_windows_x64.exe" `
        --set-version-string "ProductName" "wisp Setup" `
        --set-version-string "ProductVersion" $Version
    if ($LASTEXITCODE -ne 0) { throw "rcedit failed (exit code $LASTEXITCODE)" }

    $archive7z = Join-Path $sfxWorkDir "payload.7z"
    Write-Host "Compressing installer and app payload into 7z archive..."
    Push-Location $installerBuildRoot
    try {
        & $sevenZrExe a -t7z -m0=lzma2 -mx=5 -md=32m -ms=on -mmt=on $archive7z *
        if ($LASTEXITCODE -ne 0) { throw "7zr archive creation failed (exit code $LASTEXITCODE)" }
    } finally {
        Pop-Location
    }

    $configTxt = Join-Path $sfxWorkDir "config.txt"
    $configContent = @(
        ';!@Install@!UTF-8!'
        'Title="wisp Setup"'
        'Progress="yes"'
        'RunProgram="wisp_installer.exe"'
        ';!@InstallEnd@!'
    ) -join "`r`n"
    $configContent += "`r`n"
    # UTF-8 without BOM is required so 7zSD.sfx finds the raw marker bytes.
    [System.IO.File]::WriteAllText($configTxt, $configContent, [System.Text.UTF8Encoding]::new($false))

    Write-Host "Assembling self-extracting installer at $outputExe..."
    $outStream = [System.IO.File]::Create($outputExe)
    try {
        foreach ($part in @($stagedSfx, $configTxt, $archive7z)) {
            $inStream = [System.IO.File]::OpenRead($part)
            try {
                $inStream.CopyTo($outStream)
            } finally {
                $inStream.Dispose()
            }
        }
    } finally {
        $outStream.Dispose()
    }
} finally {
    if (Test-Path $sfxWorkDir) {
        Remove-Item -Path $sfxWorkDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if (-not (Test-Path $outputExe)) {
    Write-Error "Packing reported success but $outputExe wasn't produced."
    exit 1
}

Write-Host "Verifying self-extracting archive integrity..."
& $sevenZrExe t $outputExe
if ($LASTEXITCODE -ne 0) { throw "7zr archive verification failed (exit code $LASTEXITCODE)" }

Write-Host "`nSelf-contained installer built: $outputExe"