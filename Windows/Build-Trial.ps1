param(
    [string] $Output = (Join-Path $PSScriptRoot 'artifacts\trial')
)
$ErrorActionPreference = 'Stop'
$Output = [IO.Path]::GetFullPath($Output)
$package = 'FocusGarden-Windows-M1'
$folder = Join-Path $Output $package
$zip = Join-Path $Output ($package + '-win-x64.zip')
if ((Test-Path -LiteralPath $folder) -or (Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath "$zip.sha256")) {
    throw 'Choose a new output directory. Existing trials and their data are never overwritten.'
}

Push-Location $PSScriptRoot
try {
    $project = 'src/FocusGarden.Windows/FocusGarden.Windows.csproj'
    dotnet build $project -c Release
    if ($LASTEXITCODE) { throw 'Build failed' }
    dotnet test tests/FocusGarden.Tests -c Release --logger 'trx;LogFileName=core.trx' --results-directory artifacts/tests
    if ($LASTEXITCODE) { throw 'Tests failed' }
    dotnet publish $project -c Release -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -o $folder
    if ($LASTEXITCODE) { throw 'Publish failed' }
    Copy-Item -LiteralPath 'TRIAL.txt' -Destination (Join-Path $folder 'README.txt')
    foreach ($runtime in 'FocusGarden.Windows.exe','coreclr.dll','PresentationFramework.dll') {
        if (!(Test-Path -LiteralPath (Join-Path $folder $runtime))) { throw "Missing $runtime" }
    }
    $unexpected = Get-ChildItem -LiteralPath $folder -Recurse -Force | Where-Object {
        $_.Name -in 'Data','.git','.env','desktop.json','focus.json' -or
        $_.Extension -in '.bak','.pfx','.key','.pdb','.tmp','.log','.cs','.user','.trx'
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
