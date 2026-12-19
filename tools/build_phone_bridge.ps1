$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$global:LASTEXITCODE = 0
$ProgressPreference = 'SilentlyContinue'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildRoot = Join-Path $root 'build'
$sourceRoot = Join-Path $buildRoot 'phone-bridge-source'
$outputRoot = Join-Path $buildRoot 'phone-bridge'
$sourceCommit = '5d9d4f426f43fed324fde514898a793d17e814f3'
$archivePath = Join-Path $env:TEMP "adit-$sourceCommit.zip"
$archiveUrl = "https://codeload.github.com/dannyisbad/adit/zip/$sourceCommit"

New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
if (Test-Path -LiteralPath $sourceRoot) {
    Remove-Item -LiteralPath $sourceRoot -Recurse -Force
}
if (Test-Path -LiteralPath $outputRoot) {
    Remove-Item -LiteralPath $outputRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $sourceRoot, $outputRoot -Force | Out-Null

# Phone Link's private MAP assemblies are needed at build time.
$phoneLinkPackage = Get-AppxPackage -Name 'Microsoft.YourPhone' |
    Sort-Object Version -Descending |
    Select-Object -First 1

if (-not $phoneLinkPackage) {
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $winget) {
        throw 'Phone Link is not installed and winget.exe is unavailable on this Windows runner.'
    }

    & $winget.Source install --id 9NMPJ99VJBWV --source msstore --exact --silent --accept-package-agreements --accept-source-agreements
    $installExitCode = $LASTEXITCODE
    if ($installExitCode -ne 0) {
        throw "Phone Link could not be installed from Microsoft Store (winget exit code $installExitCode)."
    }

    $phoneLinkPackage = Get-AppxPackage -Name 'Microsoft.YourPhone' |
        Sort-Object Version -Descending |
        Select-Object -First 1
}

if (-not $phoneLinkPackage -or [string]::IsNullOrWhiteSpace($phoneLinkPackage.InstallLocation)) {
    throw 'The Microsoft.YourPhone package was not registered for the build user. The MAP bridge cannot be compiled without the Phone Link assemblies.'
}

$phoneLinkInstallDir = $phoneLinkPackage.InstallLocation
$probeAssembly = Get-ChildItem -LiteralPath $phoneLinkInstallDir -Filter 'Microsoft.Internal.Bluetooth.Map.dll' -File -Recurse -ErrorAction SilentlyContinue |
    Select-Object -First 1

if (-not $probeAssembly) {
    $nearbyAssemblies = Get-ChildItem -LiteralPath $phoneLinkInstallDir -Filter '*.dll' -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'Bluetooth|Map|PhoneLink' } |
        Select-Object -First 80 -ExpandProperty FullName
    Write-Host 'Phone Link package DLLs matching Bluetooth, MAP, or PhoneLink:'
    $nearbyAssemblies | ForEach-Object { Write-Host $_ }

    $windowsApps = Join-Path $env:ProgramFiles 'WindowsApps'
    if (Test-Path -LiteralPath $windowsApps -PathType Container) {
        $otherMapAssembly = Get-ChildItem -LiteralPath $windowsApps -Filter 'Microsoft.Internal.Bluetooth.Map.dll' -File -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($otherMapAssembly) {
            $probeAssembly = $otherMapAssembly
        }
    }
}

if (-not $probeAssembly) {
    throw "Phone Link package $($phoneLinkPackage.Version) does not contain Microsoft.Internal.Bluetooth.Map.dll. The native MAP bridge cannot be compiled against this package."
}

$phoneLinkInstallDir = $probeAssembly.Directory.FullName

$env:PhoneLinkInstallDir = $phoneLinkInstallDir
$env:PHONE_LINK_INSTALL_DIR = $phoneLinkInstallDir

Write-Host "Using Phone Link package: $($phoneLinkPackage.Version)"
Write-Host "Phone Link install location: $phoneLinkInstallDir"

Invoke-WebRequest -Uri $archiveUrl -OutFile $archivePath
Expand-Archive -LiteralPath $archivePath -DestinationPath $sourceRoot -Force
$sourceDirectory = Get-ChildItem -LiteralPath $sourceRoot -Directory | Select-Object -First 1
if (-not $sourceDirectory) {
    throw 'The pinned Adit source archive did not contain a repository directory.'
}
$sourcePath = $sourceDirectory.FullName

$coreProject = Join-Path $sourcePath 'src\Adit.Core\Adit.Core.csproj'
$daemonProject = Join-Path $sourcePath 'src\Adit.Daemon\Adit.Daemon.csproj'
$buildTargets = Join-Path $sourcePath 'Directory.Build.targets'
$programPath = Join-Path $sourcePath 'src\Adit.Daemon\Program.cs'
$licensePath = Join-Path $sourcePath 'LICENSE'

foreach ($requiredPath in @($coreProject, $daemonProject, $buildTargets, $programPath, $licensePath)) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw "The pinned Phone Link bridge source is incomplete: $requiredPath"
    }
}

# Load Microsoft's internal Phone Link assemblies from their own installation.
$targetsText = Get-Content -LiteralPath $buildTargets -Raw
$targetsText = [regex]::Replace(
    $targetsText,
    '(?s)(<HintPath>.*?</HintPath>)(\s*)(</Reference>)',
    '$1$2<Private>false</Private>$2$3'
)
if ($targetsText -notmatch '<Private>false</Private>') {
    throw 'Could not configure Phone Link references for runtime loading.'
}
Set-Content -LiteralPath $buildTargets -Value $targetsText -Encoding utf8

$programText = Get-Content -LiteralPath $programPath -Raw
if ($programText -notmatch 'PHONE_LINK_INSTALL_DIR') {
    $programText = $programText.Replace(
        'using Windows.Devices.Enumeration;',
        ('using Windows.Devices.Enumeration;' + [Environment]::NewLine + 'using System.Runtime.Loader;')
    )

    $resolver = @'
var phoneLinkInstallLocation = Environment.GetEnvironmentVariable("PHONE_LINK_INSTALL_DIR")
    ?? Environment.GetEnvironmentVariable("PhoneLinkInstallDir");
if (!string.IsNullOrWhiteSpace(phoneLinkInstallLocation))
{
    AssemblyLoadContext.Default.Resolving += (context, assemblyName) =>
    {
        if (string.IsNullOrWhiteSpace(assemblyName.Name))
        {
            return null;
        }

        var assemblyPath = Path.Combine(phoneLinkInstallLocation, assemblyName.Name + ".dll");
        if (!File.Exists(assemblyPath))
        {
            return null;
        }

        try
        {
            return context.LoadFromAssemblyPath(assemblyPath);
        }
        catch
        {
            return null;
        }
    };
}

'@
    $anchor = 'var eventJsonOptions ='
    if (-not $programText.Contains($anchor)) {
        throw 'Could not locate the Adit daemon startup point for Phone Link assembly resolution.'
    }
    $programText = $programText.Replace($anchor, $resolver + $anchor)
}
Set-Content -LiteralPath $programPath -Value $programText -Encoding utf8

$dotnetSdks = & dotnet --list-sdks
$dotnetExitCode = $LASTEXITCODE
if ($dotnetExitCode -ne 0 -or -not ($dotnetSdks | Where-Object { $_ -match '^10\.' })) {
    throw 'The .NET 10 SDK is required to build the Phone Link bridge.'
}

$publishArgs = @(
    'publish',
    $daemonProject,
    '--configuration', 'Release',
    '--runtime', 'win-x64',
    '--self-contained', 'true',
    '-p:WindowsAppSDKSelfContained=true',
    '-p:PublishSingleFile=false',
    '--output', $outputRoot
)
& dotnet @publishArgs
$publishExitCode = $LASTEXITCODE
if ($publishExitCode -ne 0) {
    throw "The Phone Link bridge publish failed (dotnet exit code $publishExitCode)."
}

$daemonExe = Join-Path $outputRoot 'Adit.Daemon.exe'
if (-not (Test-Path -LiteralPath $daemonExe -PathType Leaf)) {
    throw "The Phone Link bridge executable was not published: $daemonExe"
}

$thirdPartyDirectory = Join-Path $outputRoot 'THIRD-PARTY-NOTICES'
New-Item -ItemType Directory -Path $thirdPartyDirectory -Force | Out-Null
Copy-Item -LiteralPath $licensePath -Destination (Join-Path $thirdPartyDirectory 'Adit-MIT-LICENSE.txt') -Force
@{
    project = 'dannyisbad/adit'
    commit = $sourceCommit
    license = 'MIT'
    executable = 'Adit.Daemon.exe'
    phoneLinkPackage = 'Microsoft.YourPhone'
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $outputRoot 'bridge-build.json') -Encoding utf8

$publishedFiles = @(Get-ChildItem -LiteralPath $outputRoot -File -Recurse)
$totalBytes = ($publishedFiles | Measure-Object -Property Length -Sum).Sum
Write-Host "Phone Link bridge published: $daemonExe"
Write-Host "Published files: $($publishedFiles.Count); total size: $totalBytes bytes"
