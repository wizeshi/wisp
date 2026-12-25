# scripts/windows/setup.ps1
$ErrorActionPreference = 'Stop'

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-Admin {
    param([Parameter(Mandatory)][string]$Requirement)
    if (-not (Test-Admin)) {
        Write-Error "Administrator permissions are required to install $Requirement. Re-run from an elevated PowerShell."
        exit 1
    }
}

# ---------------------------------------------------------------------------
# VS Build Tools: "Desktop development with C++" workload, MSVC v142, ATL
# ---------------------------------------------------------------------------
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"

$vcToolsWorkloadId = "Microsoft.VisualStudio.Workload.VCTools"
$msvcV142Id        = "Microsoft.VisualStudio.ComponentGroup.VC.Tools.142.x86.x64"
$atlId             = "Microsoft.VisualStudio.Component.VC.ATL"

function Test-VCToolsInstalled {
    if (-not (Test-Path $vswhere)) { return $false }

    foreach ($id in @($vcToolsWorkloadId, $msvcV142Id, $atlId)) {
        # -products * checks every installed VS year — 2022, 2026, anything else present
        $result = & $vswhere -latest -products * -requires $id -property installationPath
        if ([string]::IsNullOrWhiteSpace($result)) {
            Write-Host "Missing VS component: $id"
            return $false
        }
    }
    return $true
}

if (Test-VCToolsInstalled) {
    Write-Host "A suitable VS install (any year) already has everything needed. Skipping download."
} else {
    Assert-Admin "VS2022 Build Tools"
    Write-Host "No existing VS install satisfies the requirements. Installing VS2022 Build Tools (confirmed to carry MSVC v142)..."
    $override = "--passive --wait --norestart " +
                "--add $vcToolsWorkloadId --add $msvcV142Id --add $atlId --includeRecommended"

    winget install --id Microsoft.VisualStudio.2022.BuildTools --exact `
        --accept-package-agreements --accept-source-agreements --override $override

    if (-not (Test-VCToolsInstalled)) {
        Write-Error "Install finished but the expected components still aren't detected."
        exit 1
    }
}

# ---------------------------------------------------------------------------
# NuGet CLI
# ---------------------------------------------------------------------------
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$toolsDir = Join-Path $PSScriptRoot "tools"
$nugetExe = Join-Path $toolsDir "nuget.exe"

$existingNuget = Get-Command nuget.exe -ErrorAction SilentlyContinue

if ($existingNuget) {
    Write-Host "NuGet already on PATH at $($existingNuget.Source). Skipping."
} elseif (Test-Path $nugetExe) {
    Write-Host "NuGet already downloaded at $nugetExe. Skipping download."
} else {
    Write-Host "Downloading NuGet CLI..."
    New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
    Invoke-WebRequest -Uri "https://dist.nuget.org/win-x86-commandline/latest/nuget.exe" -OutFile $nugetExe -UseBasicParsing
}

if (-not $existingNuget) {
    # Make it available for the rest of this session immediately...
    $env:Path = "$toolsDir;$env:Path"
    # ...and persist it for future sessions/terminals.
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$toolsDir*") {
        [Environment]::SetEnvironmentVariable("Path", "$toolsDir;$userPath", "User")
    }
}

# ---------------------------------------------------------------------------
# 7-Zip SFX tools (ip7z/7zip 26.06 LZMA SDK: 7zr.exe + 7zSD.sfx)
# ---------------------------------------------------------------------------
$sevenZipDir = Join-Path $toolsDir "7zip"
$sevenZrExe  = Join-Path $sevenZipDir "7zr.exe"
$sfxModule   = Join-Path $sevenZipDir "7zSD.sfx"

if ((Test-Path $sevenZrExe) -and (Test-Path $sfxModule)) {
    Write-Host "7-Zip SFX tools already installed at $sevenZipDir. Skipping."
} else {
    Write-Host "Downloading 7-Zip SFX tools (LZMA SDK 26.06)..."
    New-Item -ItemType Directory -Force -Path $sevenZipDir | Out-Null

    $tempDir = Join-Path $env:TEMP ("wisp_7z_setup_" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

    try {
        $lzmaArchive = Join-Path $tempDir "lzma2606.7z"
        Invoke-WebRequest `
            -Uri "https://github.com/ip7z/7zip/releases/download/26.06/lzma2606.7z" `
            -OutFile $lzmaArchive `
            -UseBasicParsing

        $extractor = $null
        $cmd7z = Get-Command 7z.exe -ErrorAction SilentlyContinue
        if ($cmd7z) {
            $extractor = $cmd7z.Source
        } elseif (Test-Path "C:\Program Files\7-Zip\7z.exe") {
            $extractor = "C:\Program Files\7-Zip\7z.exe"
        } else {
            Write-Host "No system 7z.exe found. Downloading bootstrap 7zr.exe..."
            $extractor = Join-Path $tempDir "7zr.exe"
            Invoke-WebRequest `
                -Uri "https://github.com/ip7z/7zip/releases/download/26.06/7zr.exe" `
                -OutFile $extractor `
                -UseBasicParsing
        }

        & $extractor e $lzmaArchive "-o$sevenZipDir" "bin\x64\7zr.exe" "bin\7zSD.sfx" -y
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to extract 7-Zip SFX tools from $lzmaArchive (exit code $LASTEXITCODE)."
        }
    } finally {
        if (Test-Path $tempDir) {
            Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    if (-not ((Test-Path $sevenZrExe) -and (Test-Path $sfxModule))) {
        Write-Error "7-Zip SFX tool extraction finished but 7zr.exe or 7zSD.sfx wasn't found in $sevenZipDir."
        exit 1
    }
}

# ---------------------------------------------------------------------------
# rcedit (icon, version metadata, and UAC manifest stamping for 7zSD.sfx)
# ---------------------------------------------------------------------------
$rceditExe = Join-Path $toolsDir "rcedit-x64.exe"

if (Test-Path $rceditExe) {
    Write-Host "rcedit-x64.exe already installed at $rceditExe. Skipping."
} else {
    Write-Host "Downloading rcedit-x64.exe (v2.0.0)..."
    New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
    Invoke-WebRequest `
        -Uri "https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe" `
        -OutFile $rceditExe `
        -UseBasicParsing

    if (-not (Test-Path $rceditExe)) {
        Write-Error "rcedit-x64.exe download finished but file wasn't found at $rceditExe."
        exit 1
    }
}

Write-Host "`nSetup complete."
