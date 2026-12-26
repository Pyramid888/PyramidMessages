$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$global:LASTEXITCODE = 0

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$releaseDir = Join-Path $root 'build\windows\x64\runner\Release'
$appExe = Join-Path $releaseDir 'bulle.exe'

if (-not (Test-Path -LiteralPath $appExe -PathType Leaf)) {
    throw "Windows release executable was not found: $appExe"
}

$bridgeExe = Join-Path $root 'build\phone-bridge\StrasseMessages.PhoneBridge.exe'
if (-not (Test-Path -LiteralPath $bridgeExe -PathType Leaf)) {
    throw "Bluetooth MAP bridge executable was not published: $bridgeExe"
}

$programFilesX86 = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
$programFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)

$vswhereCandidates = @(
    (Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe'),
    (Join-Path $programFiles 'Microsoft Visual Studio\Installer\vswhere.exe')
)
$vswhere = $vswhereCandidates |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
    Select-Object -First 1

if (-not $vswhere) {
    throw 'vswhere.exe was not found. Cannot locate the Visual C++ runtime.'
}

$vswhereOutput = Join-Path $env:TEMP 'strassemessages-vswhere.txt'
$vswhereError = Join-Path $env:TEMP 'strassemessages-vswhere-error.txt'
$vswhereProcess = Start-Process -FilePath $vswhere -ArgumentList @('-latest', '-products', '*', '-property', 'installationPath') -NoNewWindow -Wait -PassThru -RedirectStandardOutput $vswhereOutput -RedirectStandardError $vswhereError

$vsInstallPath = ''
if (Test-Path -LiteralPath $vswhereOutput -PathType Leaf) {
    $vsInstallPath = (Get-Content -LiteralPath $vswhereOutput -Raw).Trim()
}
Remove-Item -LiteralPath $vswhereOutput, $vswhereError -Force -ErrorAction SilentlyContinue

if ($vswhereProcess.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($vsInstallPath) -or
    -not (Test-Path -LiteralPath $vsInstallPath -PathType Container)) {
    throw 'A Visual Studio installation could not be located.'
}

$redistRoot = Join-Path $vsInstallPath 'VC\Redist\MSVC'
if (-not (Test-Path -LiteralPath $redistRoot -PathType Container)) {
    throw "Visual C++ redistributable directory was not found: $redistRoot"
}

$requiredRuntimeFiles = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$runtimeDirectory = $null
foreach ($versionDirectory in (Get-ChildItem -LiteralPath $redistRoot -Directory | Sort-Object Name -Descending)) {
    $candidate = Join-Path $versionDirectory.FullName 'x64\Microsoft.VC143.CRT'
    $allPresent = $true
    foreach ($fileName in $requiredRuntimeFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $candidate $fileName) -PathType Leaf)) {
            $allPresent = $false
            break
        }
    }
    if ($allPresent) {
        $runtimeDirectory = $candidate
        break
    }
}

if (-not $runtimeDirectory) {
    throw 'The required Visual C++ x64 runtime DLLs were not found.'
}

foreach ($fileName in $requiredRuntimeFiles) {
    Copy-Item -LiteralPath (Join-Path $runtimeDirectory $fileName) -Destination $releaseDir -Force
}

$compiler = $null
$isccCommand = Get-Command ISCC.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if ($isccCommand) {
    $compiler = $isccCommand.Source
}

$compilerCandidates = @(
    (Join-Path $programFilesX86 'Inno Setup 7\ISCC.exe'),
    (Join-Path $programFilesX86 'Inno Setup 6\ISCC.exe'),
    (Join-Path $programFiles 'Inno Setup 7\ISCC.exe'),
    (Join-Path $programFiles 'Inno Setup 6\ISCC.exe'),
    'C:\ProgramData\chocolatey\bin\ISCC.exe'
)

if (-not $compiler -or -not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
    $compiler = $compilerCandidates |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
}

if (-not $compiler) {
    $choco = Get-Command choco.exe -ErrorAction SilentlyContinue
    if ($choco) {
        & $choco.Source install innosetup --yes --no-progress
        if ($LASTEXITCODE -eq 0) {
            $compiler = $compilerCandidates |
                Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
                Select-Object -First 1
        }
    }
}

if (-not $compiler) {
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        & $winget.Source install --id JRSoftware.InnoSetup.7 -e -s winget --silent --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -eq 0) {
            $compiler = $compilerCandidates |
                Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
                Select-Object -First 1
        }
    }
}

if (-not $compiler -or -not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
    throw 'Inno Setup could not be located or installed. ISCC.exe is required.'
}

$versionLine = Select-String -LiteralPath (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(\S+)$' |
    Select-Object -First 1
if (-not $versionLine) {
    throw 'The Flutter version is missing from pubspec.yaml.'
}

$appVersion = $versionLine.Matches[0].Groups[1].Value.Trim('"').Trim("'").Split('+')[0]
if ($appVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw "Invalid application version in pubspec.yaml: $appVersion"
}

$outputDirectory = Join-Path $root 'build\installer'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$installerScript = Join-Path $root 'installer\StrasseMessages.iss'

& $compiler "/DAppVersion=$appVersion" $installerScript
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
}

$setupPath = Join-Path $outputDirectory 'StrasseMessages-Windows-Setup.exe'
if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) {
    throw "The installer was not generated: $setupPath"
}

$setup = Get-Item -LiteralPath $setupPath
Write-Host "Installer created: $($setup.FullName) ($($setup.Length) bytes)"
