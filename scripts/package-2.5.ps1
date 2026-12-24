param(
    [Parameter(Mandatory)][string]$BuiltDirectory,
    [Parameter(Mandatory)][string]$WorkDirectory,
    [string]$OutputDirectory,
    [Alias('Config')][string]$ConfigFile = 'config/orca-2.5.4.json'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$config = Get-Content (Join-Path $repo $ConfigFile) -Raw | ConvertFrom-Json
if (!$OutputDirectory) { $OutputDirectory = "release/$($config.Version)" }
$built = (Resolve-Path $BuiltDirectory).Path
New-Item -ItemType Directory -Force $WorkDirectory, $OutputDirectory | Out-Null
$work = (Resolve-Path $WorkDirectory).Path
$output = (Resolve-Path $OutputDirectory).Path
$archive = Join-Path $work 'official.zip'
$headers = @{Accept='application/octet-stream'}
# GitHub's hosted runners share a small anonymous API limit.
if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
if (!(Test-Path $archive)) { Invoke-WebRequest $config.OfficialArchive -Headers $headers -OutFile $archive -MaximumRetryCount 4 -RetryIntervalSec 3 }
if ((Get-FileHash $archive).Hash -ne $config.OfficialArchiveSha256) { throw 'Official archive checksum mismatch.' }
$clean = Join-Path $work 'official'
if (Test-Path $clean) { throw 'Use a fresh package work directory.' }
Expand-Archive -LiteralPath $archive -DestinationPath $clean
$officialExe = @(Get-ChildItem $clean -Filter orca-slicer.exe -Recurse)
if ($officialExe.Count -ne 1) { throw 'Cannot locate unique official OrcaSlicer executable.' }
$clean = $officialExe[0].DirectoryName
$payload = Join-Path $work 'payload'
$root = Join-Path $payload 'root'
New-Item -ItemType Directory -Force $root | Out-Null
$paths = @('orca-slicer.exe', 'OrcaSlicer.dll',
    'resources/profiles/Creality.json',
    'resources/profiles/Creality/machine/Creality Hi.json',
    'resources/profiles/Creality/machine/Creality Hi 0.4 nozzle.json',
    'resources/profiles/Creality/machine/Creality Hi 0.6 nozzle.json',
    'resources/profiles/Creality/machineList.json')
# A plaintext vendor index takes precedence over the official .opc vendor cache.
# Include the COMPLETE vendor tree so every indexed preset and parent is present.
$paths += Get-ChildItem (Join-Path $built 'resources/profiles/Creality') -File -Recurse |
    ForEach-Object { [IO.Path]::GetRelativePath($built, $_.FullName).Replace('\','/') }
$paths += Get-ChildItem $built -File -Recurse | Where-Object Extension -In @('.dll','.pyd','.exe') |
    ForEach-Object { [IO.Path]::GetRelativePath($built, $_.FullName).Replace('\','/') }
$paths += Get-ChildItem (Join-Path $built 'resources/web/deviceMgr') -File -Recurse |
    ForEach-Object { [IO.Path]::GetRelativePath($built, $_.FullName).Replace('\','/') }
$paths = @($paths | Sort-Object -Unique)
$manifest = [ordered]@{
    PatchId = $config.PatchId
    Name = "Creality Hi / CFS Patch for OrcaSlicer $($config.Version)"
    TargetVersion = $config.Version
    TargetCommit = $config.Commit
    ExpectedCleanCore = [ordered]@{}
    AdditionalCleanCores = @($config.AdditionalCleanCores)
    Files = @()
}
foreach ($core in @('orca-slicer.exe', 'OrcaSlicer.dll')) {
    $manifest.ExpectedCleanCore[$core] = (Get-FileHash (Join-Path $clean $core)).Hash
}
if ((Get-FileHash (Join-Path $built 'OrcaSlicer.dll')).Hash -eq $manifest.ExpectedCleanCore['OrcaSlicer.dll']) {
    throw 'The supplied build is unpatched.'
}
foreach ($path in $paths) {
    $source = Join-Path $built $path
    $dest = Join-Path $root $path
    New-Item -ItemType Directory -Force (Split-Path -Parent $dest) | Out-Null
    Copy-Item -LiteralPath $source -Destination $dest
    $manifest.Files += [ordered]@{
        RelativePath = $path
        Size = (Get-Item $dest).Length
        Sha256 = (Get-FileHash $dest).Hash
    }
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $payload 'manifest.json') -Encoding utf8NoBOM
# Exact earlier payloads of the same target version that may be upgraded in place.
foreach ($legacy in @($config.LegacyManifests)) {
    if ($legacy) { Copy-Item (Join-Path $repo $legacy) (Join-Path $payload ('manifest-legacy-' + [IO.Path]::GetFileName($legacy))) }
}
python (Join-Path $repo 'scripts/prepare-optional-profiles.py') --payload $payload
if ($LASTEXITCODE -ne 0) { throw 'Optional profile variant preparation failed.' }
python (Join-Path $repo 'tests/test_payload_profiles.py') --payload $payload
if ($LASTEXITCODE -ne 0) { throw 'Packaged vendor profiles are incomplete.' }
& (Join-Path $PSScriptRoot 'rebuild-installer.ps1') -PayloadDirectory $payload -OutputDirectory $output
$installer = Join-Path $output "Creality-OrcaSlicer-$($config.Version)-Patch-Installer.exe"
if (!(Test-Path $installer)) { throw 'Installer was not generated.' }
& (Join-Path $PSScriptRoot 'test-installer.ps1') -Installer $installer -CleanDirectory $clean -ManifestPath (Join-Path $payload 'manifest-no-profiles.json') -WorkDirectory (Join-Path $work 'test-base') -SmokeTest
& (Join-Path $PSScriptRoot 'test-installer.ps1') -Installer $installer -CleanDirectory $clean -ManifestPath (Join-Path $payload 'manifest.json') -WorkDirectory (Join-Path $work 'test-profiles') -IncludeProfiles
& (Join-Path $repo 'tests/test_optional_profiles.ps1') -Installer $installer -CleanDirectory $clean -WorkDirectory (Join-Path $work 'test-options')
Copy-Item (Join-Path $payload 'manifest.json') (Join-Path $output 'payload-manifest.json')
Copy-Item (Join-Path $repo $config.Patch) $output
Get-ChildItem $output -File | Where-Object Name -ne 'SHA256SUMS.txt' |
    ForEach-Object { "$((Get-FileHash $_.FullName).Hash)  $($_.Name)" } |
    Set-Content (Join-Path $output 'SHA256SUMS.txt') -Encoding ascii
