[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$WorkbookPath,

    [string]$DashboardSheet = 'Dashboard',

    [string]$ScratchCell = 'Z1',

    [string]$DispatcherPath
)

$ErrorActionPreference = 'Stop'

$adapterRoot = Join-Path $PSScriptRoot 'powershell'
if (-not (Test-Path -LiteralPath $adapterRoot)) {
    throw "Excel adapter directory not found: $adapterRoot"
}
$env:APP_HARNESS_ADAPTERS = $adapterRoot

if ([string]::IsNullOrWhiteSpace($DispatcherPath)) {
    if (-not [string]::IsNullOrWhiteSpace($env:APP_HARNESS_PS1)) {
        $DispatcherPath = $env:APP_HARNESS_PS1
    }
}

if ([string]::IsNullOrWhiteSpace($DispatcherPath)) {
    throw 'Set APP_HARNESS_PS1 or pass -DispatcherPath with the path to AppHarness.ps1.'
}

function Invoke-AppHarness {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Action,

        [hashtable]$Payload = @{}
    )

    $payloadJson = $Payload | ConvertTo-Json -Compress -Depth 10
    $global:LASTEXITCODE = 0
    $raw = & $DispatcherPath -Action $Action -PayloadJson $payloadJson
    $exitCode = $global:LASTEXITCODE
    $text = (($raw | Out-String).Trim())

    if ([string]::IsNullOrWhiteSpace($text)) {
        throw "$Action returned no output (exit code $exitCode)"
    }

    try {
        $response = $text | ConvertFrom-Json
    }
    catch {
        throw "$Action returned invalid JSON (exit code $exitCode): $text"
    }

    if ($exitCode -ne 0 -or -not $response.ok) {
        $message = if ($response.error.message) { $response.error.message } else { $text }
        throw "$Action failed: $message"
    }

    return $response
}

function Format-Value {
    param($Value)

    if ($null -eq $Value) { return '' }
    return [string]$Value
}

if (-not (Test-Path -LiteralPath $DispatcherPath)) {
    Write-Output "FAIL: dispatcher not found: $DispatcherPath"
    exit 1
}

if (-not (Test-Path -LiteralPath $WorkbookPath)) {
    Write-Output "FAIL: workbook not found: $WorkbookPath"
    exit 1
}

$DispatcherPath = (Resolve-Path -LiteralPath $DispatcherPath).ProviderPath
$resolvedWorkbook = (Resolve-Path -LiteralPath $WorkbookPath).ProviderPath
$marker = 'APP_HARNESS_SMOKE_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
$tempPath = Join-Path ([IO.Path]::GetTempPath()) (
    'app_harness_excel_smoke_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.xlsx'
)
$originalWorkbook = $null
$copyWorkbook = $null
$passed = $false

try {
    $open = Invoke-AppHarness -Action 'excel_open' -Payload @{ path = $resolvedWorkbook }
    $originalWorkbook = [string]$open.data.workbook
    if ([string]::IsNullOrWhiteSpace($originalWorkbook)) {
        $originalWorkbook = [IO.Path]::GetFileName($resolvedWorkbook)
    }
    Write-Output "opened: $originalWorkbook"

    $info = Invoke-AppHarness -Action 'excel_info' -Payload @{ workbook = $originalWorkbook }
    Write-Output ('sheets: ' + (@($info.data.sheets) -join ', '))
    Write-Output ('active sheet: ' + [string]$info.data.active_sheet)

    $read = Invoke-AppHarness -Action 'excel_read' -Payload @{
        workbook = $originalWorkbook
        sheet = $DashboardSheet
        range = 'A1:B5'
    }
    Write-Output "$DashboardSheet!A1:B5:"
    foreach ($row in @($read.data.values)) {
        $cells = @($row) | ForEach-Object { Format-Value $_ }
        Write-Output ('  ' + ($cells -join "`t"))
    }

    $null = Invoke-AppHarness -Action 'excel_write' -Payload @{
        workbook = $originalWorkbook
        sheet = $DashboardSheet
        range = $ScratchCell
        values = @(,@($marker))
    }
    Write-Output "wrote $DashboardSheet!$ScratchCell"

    $null = Invoke-AppHarness -Action 'excel_save' -Payload @{
        workbook = $originalWorkbook
        path = $tempPath
    }
    if (-not (Test-Path -LiteralPath $tempPath)) {
        throw "excel_save did not create $tempPath"
    }
    Write-Output "saved copy: $tempPath"

    $null = Invoke-AppHarness -Action 'excel_close' -Payload @{
        path = $tempPath
        save = $false
    }
    $originalWorkbook = $null

    $copyOpen = Invoke-AppHarness -Action 'excel_open' -Payload @{ path = $tempPath }
    $copyWorkbook = [string]$copyOpen.data.workbook
    if ([string]::IsNullOrWhiteSpace($copyWorkbook)) {
        $copyWorkbook = [IO.Path]::GetFileName($tempPath)
    }

    $verify = Invoke-AppHarness -Action 'excel_read' -Payload @{
        workbook = $copyWorkbook
        sheet = $DashboardSheet
        range = $ScratchCell
    }
    $verifyRows = @($verify.data.values)
    if ($verifyRows.Count -lt 1) {
        throw "read-back returned no rows for $DashboardSheet!$ScratchCell"
    }
    $actual = [string](@($verifyRows[0])[0])

    if ($actual -ne $marker) {
        throw "read-back mismatch: expected '$marker', got '$actual'"
    }

    $passed = $true
}
catch {
    Write-Output ('FAIL: ' + $_.Exception.Message)
}
finally {
    if ($null -ne $copyWorkbook) {
        try {
            $null = Invoke-AppHarness -Action 'excel_close' -Payload @{
                workbook = $copyWorkbook
                quit = $true
                save = $false
            }
        }
        catch {
            Write-Output ('WARN: could not close copy: ' + $_.Exception.Message)
        }
    }

    if ($null -ne $originalWorkbook) {
        try {
            $null = Invoke-AppHarness -Action 'excel_close' -Payload @{
                workbook = $originalWorkbook
                quit = $true
                save = $false
            }
        }
        catch {
            Write-Output ('WARN: could not close original: ' + $_.Exception.Message)
        }
    }
}

if ($passed) {
    Write-Output "PASS: wrote $marker to $DashboardSheet!$ScratchCell and read it back from $tempPath"
    exit 0
}

Write-Output 'FAIL: smoke test did not complete'
exit 1
