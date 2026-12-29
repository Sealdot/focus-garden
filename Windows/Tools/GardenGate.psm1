# Optional status-only adapter. Import explicitly in the original tool.
# No command, script block, process launch, hook registration or retry.
function Get-GardenDigest([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','')
    } finally { $sha.Dispose() }
}

function Get-GardenDirectoryId {
    $location = Get-Location
    if ($location.Provider.Name -ne 'FileSystem' -or $location.ProviderPath -notmatch '^[A-Za-z]:\\') {
        throw 'Use a local project directory.'
    }
    $path = [IO.Path]::GetFullPath($location.ProviderPath)
    if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path)).DriveType -ne [IO.DriveType]::Fixed) {
        throw 'A local fixed drive is required.'
    }
    return (Get-GardenDigest $path.TrimEnd('\')).ToLowerInvariant()
}

function Close-GardenRequest {
    param([Parameter(Mandatory)]$Ticket)
    $Ticket.WindowMs = 0
    $Ticket.Pipe.Dispose()
}

function Invoke-GardenExchange($Ticket,[string]$Message) {
    if (!$Ticket.Pipe.IsConnected) { throw 'Disconnected. Check the original tool. Do not replay.' }
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Message+[char]10)
        if ($bytes.Length -gt 512) { throw 'Message too long.' }
        if (!$Ticket.Pipe.WriteAsync($bytes,0,$bytes.Length).Wait(2000)) { throw 'Write timed out.' }
        $response = [byte[]]::new(128)
        $length = 0
        do {
            $read = $Ticket.Pipe.ReadAsync($response,$length,$response.Length-$length)
            if (!$read.Wait(2000) -or $read.Result -eq 0) { throw 'Read failed.' }
            $length += $read.Result
        } while ($length -lt 128 -and $response[$length-1] -ne 10)
        if ($response[$length-1] -ne 10) { throw 'Truncated reply.' }
        $reply = [Text.Encoding]::ASCII.GetString($response,0,$length-1)
        if ($reply -cnotmatch '\A(queued\|[0-9a-f]{32}|wait\|[A-Za-z]+|ready|go\|[0-9]{1,4}|running|done|failed|returned|expired|lost)\z') {
            throw 'Invalid reply.'
        }
        if ($reply -in 'expired','lost','returned','done','failed') { Close-GardenRequest $Ticket }
        return $reply
    } catch {
        Close-GardenRequest $Ticket
        throw 'No reliable response. Check the original tool. Never auto-start or resubmit.'
    }
}

function Open-GardenRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[A-Za-z0-9\u3400-\u9fff][A-Za-z0-9\u3400-\u9fff ._()-]{0,39}\z')][string]$Project,
        [Parameter(Mandatory)][ValidateSet('Terminal','PowerShell','VisualStudio','MSBuild','Codex','Devin','Antigravity',IgnoreCase=$false)][string]$Tool,
        [Parameter(Mandatory)][ValidateSet('build','test','publish','pack','analyze',IgnoreCase=$false)][string]$Operation,
        [Parameter(Mandatory)][ValidateSet('win-x64','win-x86','win-arm64','AnyCPU',IgnoreCase=$false)][string]$Platform,
        [Parameter(Mandatory)][ValidateSet('Debug','Release',IgnoreCase=$false)][string]$Configuration,
        [ValidateRange(1,3600)][int]$TimeoutSeconds=1200
    )
    $id = Get-GardenDirectoryId
    $root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'Data')).TrimEnd('\').ToUpperInvariant()
    $name = 'FocusGarden.Work.1.'+(Get-GardenDigest $root).Substring(0,32)
    if (![Enum]::IsDefined([IO.Pipes.PipeOptions],'CurrentUserOnly')) {
        throw 'Use PowerShell 7 with CurrentUserOnly support.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        if ($null -eq $identity.User -or $identity.User -ne $identity.Owner) {
            throw 'Token owner differs from user. Start both Focus Garden and PowerShell 7 normally as the same user, without elevation. No job queued.'
        }
    } finally { $identity.Dispose() }
    $options = [IO.Pipes.PipeOptions]::Asynchronous -bor [IO.Pipes.PipeOptions]::CurrentUserOnly
    $pipe = [IO.Pipes.NamedPipeClientStream]::new('.',$name,[IO.Pipes.PipeDirection]::InOut,$options,
        [Security.Principal.TokenImpersonationLevel]::Identification)
    try {
        try { $pipe.Connect(1500) }
        catch [UnauthorizedAccessException] {
            throw 'Pipe access denied. Use the same standard Windows user for Focus Garden and PowerShell 7. Do not run as administrator. No job queued.'
        }
        $ticket = [pscustomobject]@{ Pipe=$pipe; DirectoryId=$id; Id=''; WindowMs=0; Clock=[Diagnostics.Stopwatch]::new() }
        $reply = Invoke-GardenExchange $ticket "FG1|$Project|$Tool|$Operation|$Platform|$Configuration|$id|$TimeoutSeconds"
        if (!$reply.StartsWith('queued|')) { throw 'Queue unavailable.' }
        $ticket.Id = $reply.Substring(7)
        return $ticket
    } catch { $pipe.Dispose(); throw }
}

function Get-GardenDecision {
    param([Parameter(Mandatory)]$Ticket)
    return Invoke-GardenExchange $Ticket 'poll'
}

function Confirm-GardenWindow {
    param([Parameter(Mandatory)]$Ticket)
    if ((Get-GardenDirectoryId) -cne $Ticket.DirectoryId) { Close-GardenRequest $Ticket; throw 'Project directory changed.' }
    $Ticket.Clock.Restart()
    $Ticket.WindowMs = 0
    $result = Invoke-GardenExchange $Ticket 'claim'
    if ($result.StartsWith('go|')) {
        $Ticket.WindowMs = [Math]::Min(7000,[int]$result.Substring(3))
        if (!(Test-GardenWindow $Ticket)) { Close-GardenRequest $Ticket; throw 'Slot expired.' }
        return 'go'
    }
    return $result
}

function Test-GardenWindow {
    param([Parameter(Mandatory)]$Ticket)
    return $Ticket.Pipe.IsConnected -and $Ticket.WindowMs -gt 0 -and
        (Get-GardenDirectoryId) -ceq $Ticket.DirectoryId -and $Ticket.Clock.ElapsedMilliseconds -lt $Ticket.WindowMs
}

function Send-GardenReceipt {
    param([Parameter(Mandatory)]$Ticket,
        [Parameter(Mandatory)][ValidateSet('started','pulse','done','failed','return',IgnoreCase=$false)][string]$Stage)
    $Ticket.WindowMs = 0
    return Invoke-GardenExchange $Ticket $Stage
}

Export-ModuleMember -Function Open-GardenRequest,Get-GardenDecision,Confirm-GardenWindow,Test-GardenWindow,Send-GardenReceipt,Close-GardenRequest
