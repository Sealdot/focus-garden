param(
    [string] $Output = (Join-Path $PSScriptRoot 'artifacts\trial-1.11.0')
)
$ErrorActionPreference = 'Stop'
$Output = [IO.Path]::GetFullPath($Output)
$project = Join-Path $PSScriptRoot 'src/FocusGarden.Windows/FocusGarden.Windows.csproj'
$version = ([xml](Get-Content -LiteralPath $project -Raw -Encoding UTF8)).Project.PropertyGroup.Version
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Missing numeric trial version' }
$package = "FocusGarden-Windows-$version"
$folder = Join-Path $Output $package
$zip = Join-Path $Output ($package + '-win-x64.zip')
if ((Test-Path -LiteralPath $folder) -or (Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath "$zip.sha256")) {
    throw 'Choose a new output directory. Existing trials and their data are never overwritten.'
}

Push-Location $PSScriptRoot
try {
    dotnet build $project -c Release -m:1 -p:UseSharedCompilation=false
    if ($LASTEXITCODE) { throw 'Build failed' }
    dotnet test tests/FocusGarden.Tests -c Release -m:1 -p:UseSharedCompilation=false --logger 'trx;LogFileName=core.trx' --results-directory (Join-Path $Output 'tests')
    if ($LASTEXITCODE) { throw 'Tests failed' }
    dotnet publish $project -c Release -m:1 -p:UseSharedCompilation=false -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -p:IncludeSourceRevisionInInformationalVersion=false -o $folder
    if ($LASTEXITCODE) { throw 'Publish failed' }
    Copy-Item -LiteralPath 'TRIAL.txt' -Destination (Join-Path $folder 'README.txt')
    Copy-Item -LiteralPath 'Tools/GardenGate.psm1','WORK-GATE.md' -Destination $folder
    foreach ($runtime in 'FocusGarden.Windows.exe','coreclr.dll','PresentationFramework.dll') {
        if (!(Test-Path -LiteralPath (Join-Path $folder $runtime))) { throw "Missing $runtime" }
    }
    $unexpected = Get-ChildItem -LiteralPath $folder -Recurse -Force | Where-Object {
        $_.Name -in 'Data','.git','.env' -or
        ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (!$_.PSIsContainer -and $_.Extension -notin '.dll','.exe' -and
            $_.Name -notin 'README.txt','GardenGate.psm1','WORK-GATE.md','FocusGarden.Windows.runtimeconfig.json','FocusGarden.Windows.deps.json')
    }
    if ($unexpected) { throw "Review unexpected files before packaging: $unexpected" }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($folder,$zip,[IO.Compression.CompressionLevel]::Optimal,$true)
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash
    "$hash  $([IO.Path]::GetFileName($zip))" | Set-Content -LiteralPath "$zip.sha256" -Encoding Ascii
    Get-Item -LiteralPath $folder,$zip | Select-Object FullName,Length
    Write-Output "SHA256 $hash"
}
finally { Pop-Location }
