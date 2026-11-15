$script:ModuleRoot = $PSScriptRoot

$uiaModule = Join-Path $PSScriptRoot 'Uia.psm1'
$screenshotModule = Join-Path $PSScriptRoot 'Screenshot.psm1'
$excelModule = Join-Path $PSScriptRoot 'ExcelAdapter.psm1'

function Import-AppHarnessUia {
    if (Test-Path $uiaModule) { Import-Module $uiaModule -Force; return }
    throw "UIA adapter not found: $uiaModule"
}

function Import-AppHarnessScreenshot {
    if (Test-Path $screenshotModule) { Import-Module $screenshotModule -Force; return }
    throw "Screenshot adapter not found: $screenshotModule"
}

function Import-AppHarnessExcel {
    if (Test-Path $excelModule) { Import-Module $excelModule -Force; return }
    throw "Excel adapter not found: $excelModule"
}

function ConvertTo-AppHarnessHashtable {
    param($Value)

    if ($null -eq $Value) { return @{} }
    if ($Value -is [hashtable]) { return $Value }

    $result = @{}
    foreach ($property in $Value.PSObject.Properties) {
        $result[$property.Name] = $property.Value
    }
    return $result
}

function Get-AppHarnessPayloadValue {
    param($Payload, [string]$Name, $Default = $null)

    if ($null -eq $Payload) { return $Default }
    if ($Payload -is [hashtable]) {
        if ($Payload.ContainsKey($Name)) { return $Payload[$Name] }
        return $Default
    }
    $property = $Payload.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }
    return $property.Value
}

function Invoke-AppHarnessAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Action,
        $Payload = @{}
    )

    $payloadTable = ConvertTo-AppHarnessHashtable $Payload
    $normalizedAction = $Action.ToLowerInvariant()

    switch ($normalizedAction) {
        'list_windows' {
            Import-AppHarnessUia
            return @{ windows = @(Get-AppHarnessWindows) }
        }
        'snapshot' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                MaxDepth = Get-AppHarnessPayloadValue $payloadTable 'max_depth' 8
                MaxElements = Get-AppHarnessPayloadValue $payloadTable 'max_elements' 1200
                IncludeOffscreen = [bool](Get-AppHarnessPayloadValue $payloadTable 'include_offscreen' $false)
            }
            return Get-AppHarnessSnapshot @arguments
        }
        'screenshot' {
            Import-AppHarnessScreenshot
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                Path = Get-AppHarnessPayloadValue $payloadTable 'path'
                Mode = Get-AppHarnessPayloadValue $payloadTable 'mode' 'window'
            }
            return Save-AppHarnessScreenshot @arguments
        }
        'invoke' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                RuntimeId = Get-AppHarnessPayloadValue $payloadTable 'runtime_id'
                AutomationId = Get-AppHarnessPayloadValue $payloadTable 'automation_id'
                Name = Get-AppHarnessPayloadValue $payloadTable 'name'
                ControlType = Get-AppHarnessPayloadValue $payloadTable 'control_type'
                Pattern = Get-AppHarnessPayloadValue $payloadTable 'pattern' 'Invoke'
            }
            return Invoke-AppHarnessElement @arguments
        }
        'set_value' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                RuntimeId = Get-AppHarnessPayloadValue $payloadTable 'runtime_id'
                AutomationId = Get-AppHarnessPayloadValue $payloadTable 'automation_id'
                Name = Get-AppHarnessPayloadValue $payloadTable 'name'
                ControlType = Get-AppHarnessPayloadValue $payloadTable 'control_type'
                Value = Get-AppHarnessPayloadValue $payloadTable 'value'
            }
            return Set-AppHarnessElementValue @arguments
        }
        'get_value' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                RuntimeId = Get-AppHarnessPayloadValue $payloadTable 'runtime_id'
                AutomationId = Get-AppHarnessPayloadValue $payloadTable 'automation_id'
                Name = Get-AppHarnessPayloadValue $payloadTable 'name'
                ControlType = Get-AppHarnessPayloadValue $payloadTable 'control_type'
            }
            return Get-AppHarnessElementValue @arguments
        }
        'click' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                X = Get-AppHarnessPayloadValue $payloadTable 'x'
                Y = Get-AppHarnessPayloadValue $payloadTable 'y'
                Button = Get-AppHarnessPayloadValue $payloadTable 'button' 'left'
                Absolute = [bool](Get-AppHarnessPayloadValue $payloadTable 'absolute' $false)
            }
            return Send-AppHarnessClick @arguments
        }
        'send_keys' {
            Import-AppHarnessUia
            $arguments = @{
                Handle = Get-AppHarnessPayloadValue $payloadTable 'handle'
                Title = Get-AppHarnessPayloadValue $payloadTable 'title'
                ProcessName = Get-AppHarnessPayloadValue $payloadTable 'process_name'
                Keys = Get-AppHarnessPayloadValue $payloadTable 'keys'
                Focus = [bool](Get-AppHarnessPayloadValue $payloadTable 'focus' $true)
            }
            return Send-AppHarnessKeys @arguments
        }
        'clipboard_set' {
            $value = Get-AppHarnessPayloadValue $payloadTable 'value'
            Set-Clipboard -Value ([string]$value)
            return @{ copied = $true; length = ([string]$value).Length }
        }
        'clipboard_get' {
            return @{ value = (Get-Clipboard -Raw) }
        }
        { $_ -like 'excel_*' } {
            Import-AppHarnessExcel
            return Invoke-AppHarnessExcel -Action $normalizedAction -Payload $payloadTable
        }
        default {
            throw "Unknown app-harness action: $Action"
        }
    }
}

Export-ModuleMember -Function Invoke-AppHarnessAction
