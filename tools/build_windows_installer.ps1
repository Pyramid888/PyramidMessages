$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$releaseDir = Join-Path $root 'build\windows\x64\runner\Release'
$appExe = Join-Path $releaseDir 'bulle.exe'

if (-not (Test-Path -LiteralPath $appExe -PathType Leaf)) {
    throw "Le binaire Windows bulle.exe est introuvable : $appExe"
}

# Flutter Windows executables need the Visual C++ runtime DLLs beside the app.
$vswhereCandidates = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'),
    (Join-Path $env:ProgramFiles 'Microsoft Visual Studio\Installer\vswhere.exe')
)
$vswhere = $vswhereCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $vswhere) {
    throw 'vswhere.exe est introuvable : impossible de localiser le runtime Visual C++ installé avec Visual Studio.'
}

$vsInstallPath = (& $vswhere -latest -products '*' -property installationPath | Select-Object -First 1)
if ($LASTEXITCODE -ne 0 -or -not $vsInstallPath -or -not (Test-Path -LiteralPath $vsInstallPath -PathType Container)) {
    throw 'Installation Visual Studio introuvable pour récupérer le runtime Visual C++.'
}

$redistRoot = Join-Path $vsInstallPath 'VC\Redist\MSVC'
if (-not (Test-Path -LiteralPath $redistRoot -PathType Container)) {
    throw "Dossier de redistribuables Visual C++ introuvable : $redistRoot"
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
    throw 'Les trois DLL du runtime Visual C++ x64 sont introuvables dans Visual Studio.'
}
foreach ($fileName in $requiredRuntimeFiles) {
    Copy-Item -LiteralPath (Join-Path $runtimeDirectory $fileName) -Destination $releaseDir -Force
}

# Locate Inno Setup; Windows runners commonly have it preinstalled.
$compiler = (Get-Command ISCC.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
$compilerCandidates = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 7\ISCC.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
    'C:\ProgramData\chocolatey\bin\ISCC.exe'
)
if (-not $compiler -or -not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
    $compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}

if (-not $compiler) {
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) {
        throw 'Inno Setup est absent et winget.exe ne permet pas de l’installer.'
    }
    & $winget.Source install --id JRSoftware.InnoSetup.7 -e -s winget --silent --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) {
        throw "L’installation d’Inno Setup a échoué (code $LASTEXITCODE)."
    }
    $compilerCandidates += (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe')
    $compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}

if (-not $compiler) {
    throw 'Le compilateur ISCC.exe reste introuvable après installation d’Inno Setup.'
}

$versionLine = Select-String -LiteralPath (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(\S+)$' | Select-Object -First 1
if (-not $versionLine) {
    throw 'La version Flutter est absente de pubspec.yaml.'
}
$appVersion = $versionLine.Matches[0].Groups[1].Value.Trim('"').Trim("'").Split('+')[0]
if ($appVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw "Format de version invalide dans pubspec.yaml : $appVersion"
}

$outputDirectory = Join-Path $root 'build\installer'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$installerScript = Join-Path $root 'installer\PyramidMessages.iss'

& $compiler "/DAppVersion=$appVersion" $installerScript
if ($LASTEXITCODE -ne 0) {
    throw "La compilation Inno Setup a échoué (code $LASTEXITCODE)."
}

$setupPath = Join-Path $outputDirectory 'PyramidMessages-Setup.exe'
if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) {
    throw "L’installateur n’a pas été généré : $setupPath"
}
$setup = Get-Item -LiteralPath $setupPath
Write-Host "Installateur créé : $($setup.FullName) ($($setup.Length) octets)"
