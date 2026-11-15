param(
    [Parameter(Mandatory = $true)]
    [string]$Action,

    [string]$PayloadJson = '{}'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function ConvertTo-AppHarnessSimpleObject {
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $result = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $result[$key] = ConvertTo-AppHarnessSimpleObject $Value[$key]
        }
        return $result
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = @()
        foreach ($item in $Value) {
            $items += ,(ConvertTo-AppHarnessSimpleObject $item)
        }
        return ,$items
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $result = [ordered]@{}
        foreach ($property in $Value.PSObject.Properties) {
            $result[$property.Name] = ConvertTo-AppHarnessSimpleObject $property.Value
        }
        return $result
    }
    return $Value
}

$payload = @{}
try {
    if (-not [string]::IsNullOrWhiteSpace($PayloadJson)) {
        $parsed = $PayloadJson | ConvertFrom-Json
        if ($parsed -is [System.Management.Automation.PSCustomObject]) {
            foreach ($property in $parsed.PSObject.Properties) {
                $payload[$property.Name] = $property.Value
            }
        }
    }
}
catch {
    $failure = [ordered]@{
        ok = $false
        action = $Action
        error = [ordered]@{
            type = 'PayloadParseError'
            message = $_.Exception.Message
            detail = $_.ScriptStackTrace
        }
    }
    Write-Output ($failure | ConvertTo-Json -Depth 20 -Compress)
    exit 2
}

try {
    $modulePath = Join-Path $PSScriptRoot 'AppHarness.psm1'
    Import-Module $modulePath -Force
    $data = Invoke-AppHarnessAction -Action $Action -Payload $payload
    $result = [ordered]@{
        ok = $true
        action = $Action
        data = ConvertTo-AppHarnessSimpleObject $data
    }
    Write-Output ($result | ConvertTo-Json -Depth 30 -Compress)
}
catch {
    $failure = [ordered]@{
        ok = $false
        action = $Action
        error = [ordered]@{
            type = $_.Exception.GetType().Name
            message = $_.Exception.Message
            detail = $_.ScriptStackTrace
        }
    }
    Write-Output ($failure | ConvertTo-Json -Depth 20 -Compress)
    exit 1
}
