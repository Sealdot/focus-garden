# Run a synthetic, in-process calculation only. A fresh private desktop hosts the test server.
param(
    [Parameter(Mandatory)][string]$Driver,
    [Parameter(Mandatory)][string]$Module,
    [Parameter(Mandatory)][string]$Output
)
$ErrorActionPreference = 'Stop'
$Driver = (Resolve-Path -LiteralPath $Driver).ProviderPath
$folder = (New-Item -ItemType Directory -Path $Output).FullName
$copy = Join-Path $folder 'GardenGate.psm1'
Copy-Item -LiteralPath $Module -Destination $copy
Import-Module $copy -Force
Push-Location -LiteralPath $folder
$ticket = $null
try {
    $child = Start-Process -FilePath "$env:DOTNET_ROOT\dotnet.exe" -ArgumentList ('"{0}" adapter "{1}"' -f $Driver,$folder) -PassThru -WindowStyle Hidden -RedirectStandardOutput "$folder\out.txt" -RedirectStandardError "$folder\err.txt"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path -LiteralPath 'adapter.log') -or !(Select-String -Path 'adapter.log' -SimpleMatch 'adapter fixture ready' -Quiet)) {
        if ($child.HasExited -or $clock.Elapsed.TotalSeconds -ge 15) { throw 'Fixture did not start.' }
        Start-Sleep -Milliseconds 100
    }
    Start-Sleep -Milliseconds 300
    $ticket = Open-GardenRequest -Project Fixture -Tool PowerShell -Operation build -Platform win-x64 -Configuration Release
    if ($ticket.Id.Length -ne 32) { throw 'No receipt ID.' }
    $clock.Restart()
    do {
        Start-Sleep -Milliseconds 200
        $decision = Get-GardenDecision $ticket
        if ($clock.Elapsed.TotalSeconds -ge 12) { throw 'No offer.' }
    } while ($decision -like 'wait|*')
    if ($decision -cne 'ready' -or (Confirm-GardenWindow $ticket) -cne 'go' -or !(Test-GardenWindow $ticket)) {
        throw 'No current window.'
    }
    $fixture = [Collections.Generic.List[int]]::new()
    $fixture.Add(1)
    if ((Send-GardenReceipt $ticket started) -cne 'running' -or (Test-GardenWindow $ticket)) { throw 'Bad start receipt.' }
    $fixture.Add(2)
    if ((Send-GardenReceipt $ticket pulse) -cne 'running') { throw 'Bad heartbeat.' }
    if ($fixture.Count -ne 2 -or (Send-GardenReceipt $ticket done) -cne 'done') { throw 'Missing confirmation.' }
    if (!$child.WaitForExit(10000) -or $child.ExitCode -ne 0) { throw 'Fixture failed.' }
    Get-Content -LiteralPath 'adapter.log'
    'Verified module receipts against the private desktop fixture.'
} finally {
    if ($ticket) { Close-GardenRequest $ticket }
    Pop-Location
    Remove-Module GardenGate
}
