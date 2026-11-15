# Excel COM adapter for the App Harness bridge.
# Windows PowerShell 5.1 compatible. Source is ASCII-only.

function Invoke-AppHarnessExcel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Action,

        [Parameter(Mandatory = $true)]
        [hashtable]$Payload
    )

    if ([string]::IsNullOrWhiteSpace($Action)) {
        throw 'Action must not be empty.'
    }

    $action_name = $Action.Trim().ToLowerInvariant()

    try {
        switch ($action_name) {
            'excel_open' {
                return Invoke-AppHarnessExcelOpen -Payload $Payload
            }
            'excel_attach' {
                return Invoke-AppHarnessExcelAttach -Payload $Payload
            }
            'excel_info' {
                return Invoke-AppHarnessExcelInfo -Payload $Payload
            }
            'excel_read' {
                return Invoke-AppHarnessExcelRead -Payload $Payload
            }
            'excel_write' {
                return Invoke-AppHarnessExcelWrite -Payload $Payload
            }
            'excel_save' {
                return Invoke-AppHarnessExcelSave -Payload $Payload
            }
            'excel_close' {
                return Invoke-AppHarnessExcelClose -Payload $Payload
            }
            'excel_recalculate' {
                return Invoke-AppHarnessExcelRecalculate -Payload $Payload
            }
            default {
                throw "Unknown Excel action '$Action'."
            }
        }
    }
    catch {
        $message = Get-AppHarnessExceptionMessage -ErrorRecord $_
        throw ("{0} failed: {1}" -f $action_name, $message)
    }
}

function Invoke-AppHarnessExcelOpen {
    param([hashtable]$Payload)

    $path = [string](Get-AppHarnessPayloadValue -Payload $Payload -Name 'path')
    if ([string]::IsNullOrWhiteSpace($path)) {
        throw 'payload.path is required.'
    }

    $path = Resolve-AppHarnessExcelPath -Path $path
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Workbook not found: $path"
    }

    $read_only = ConvertTo-AppHarnessBool -Value (Get-AppHarnessPayloadValue -Payload $Payload -Name 'read_only') -Default $false
    $app = Get-AppHarnessExcelApp
    $app.Visible = $true
    $app.DisplayAlerts = $false
    $workbook = $app.Workbooks.Open($path, 0, $read_only)

    return Get-AppHarnessExcelWorkbookInfo -Workbook $workbook
}

function Invoke-AppHarnessExcelAttach {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $app.Visible = $true
    $app.DisplayAlerts = $false

    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference

    try {
        $workbook.Activate()
    }
    catch {
    }

    return Get-AppHarnessExcelWorkbookInfo -Workbook $workbook
}

function Invoke-AppHarnessExcelInfo {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference

    return Get-AppHarnessExcelWorkbookInfo -Workbook $workbook
}

function Invoke-AppHarnessExcelRead {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference
    $worksheet = Get-AppHarnessExcelWorksheet -Workbook $workbook -Sheet (Get-AppHarnessPayloadValue -Payload $Payload -Name 'sheet')

    $address = [string](Get-AppHarnessPayloadValue -Payload $Payload -Name 'range')
    if ([string]::IsNullOrWhiteSpace($address)) {
        throw 'payload.range is required.'
    }

    $range = $worksheet.Range($address)
    $values = ConvertFrom-AppHarnessRangeValues -Range $range
    $values = [object[]]$values
    for ($index = 0; $index -lt $values.Count; $index++) {
        $row_values = $values[$index]
        if (Test-AppHarnessArrayLike -Value $row_values) {
            $values[$index] = [object[]]$row_values
        }
    }

    $rows = $values.Count
    $columns = 0
    if ($rows -gt 0) {
        if ($values[0] -is [System.Array]) {
            $columns = $values[0].Count
        }
        else {
            $columns = 1
        }
    }

    $has_formula = $false
    try {
        $has_formula = [bool]$range.HasFormula
    }
    catch {
    }

    return @{
        values = $values
        rows = $rows
        columns = $columns
        sheet = [string]$worksheet.Name
        range = [string]$range.Address($false, $false)
        formula = $has_formula
    }
}

function Invoke-AppHarnessExcelWrite {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference
    $worksheet = Get-AppHarnessExcelWorksheet -Workbook $workbook -Sheet (Get-AppHarnessPayloadValue -Payload $Payload -Name 'sheet')

    $address = [string](Get-AppHarnessPayloadValue -Payload $Payload -Name 'range')
    if ([string]::IsNullOrWhiteSpace($address)) {
        throw 'payload.range is required.'
    }

    $values = Get-AppHarnessPayloadValue -Payload $Payload -Name 'values'
    if ($null -eq $values) {
        throw 'payload.values is required.'
    }

    $matrix = ConvertTo-AppHarness2DArray -Values $values
    $rows = $matrix.GetLength(0)
    $columns = $matrix.GetLength(1)

    $range = $worksheet.Range($address)
    if ($range.Cells.Count -ne ($rows * $columns)) {
        throw "values shape ${rows}x${columns} does not match range '$($range.Address($false, $false))' ($($range.Cells.Count) cells)."
    }
    if ($rows -eq 1 -and $columns -eq 1 -and $range.Cells.Count -eq 1) {
        $range.Value2 = $matrix[0, 0]
    }
    else {
        $range.Value2 = $matrix
    }

    return @{
        written = $true
        rows = $rows
        columns = $columns
        sheet = [string]$worksheet.Name
        range = [string]$range.Address($false, $false)
    }
}

function Invoke-AppHarnessExcelSave {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference

    $target = [string](Get-AppHarnessPayloadValue -Payload $Payload -Name 'path')
    if (-not [string]::IsNullOrWhiteSpace($target)) {
        $target = Resolve-AppHarnessExcelPath -Path $target
        $directory = Split-Path -Parent $target
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
            throw "Save directory does not exist: $directory"
        }

        $workbook.SaveAs($target, 51)
    }
    else {
        if ([string]::IsNullOrWhiteSpace([string]$workbook.Path)) {
            throw "Workbook '$($workbook.Name)' has not been saved yet; provide payload.path."
        }

        $workbook.Save()
    }

    return @{
        saved = $true
        workbook = [string]$workbook.Name
        path = [string]$workbook.FullName
    }
}

function Invoke-AppHarnessExcelClose {
    param([hashtable]$Payload)

    $app = $null
    try {
        $app = Get-AppHarnessExcelApp -NoCreate
    }
    catch {
        return @{ closed = $false; quit = $false }
    }

    $save = ConvertTo-AppHarnessBool -Value (Get-AppHarnessPayloadValue -Payload $Payload -Name 'save') -Default $false
    $quit = ConvertTo-AppHarnessBool -Value (Get-AppHarnessPayloadValue -Payload $Payload -Name 'quit') -Default $false
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = $null
    $closed = $false

    try {
        if ($null -ne $reference -and -not [string]::IsNullOrWhiteSpace([string]$reference)) {
            $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference
        }
        elseif ($app.Workbooks.Count -gt 0) {
            $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $null
        }

        if ($null -ne $workbook) {
            if ($save) {
                $workbook.Save()
            }

            $workbook.Close($save)
            $closed = $true
        }

        if ($quit) {
            if ($save) {
                foreach ($open_workbook in @($app.Workbooks)) {
                    try {
                        $open_workbook.Save()
                    }
                    catch {
                    }
                }
            }

            $app.DisplayAlerts = $false
            $app.Quit()
        }

        return @{ closed = $closed; quit = $quit }
    }
    finally {
        Release-AppHarnessComObject -Object $workbook
        Release-AppHarnessComObject -Object $app
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }
}

function Invoke-AppHarnessExcelRecalculate {
    param([hashtable]$Payload)

    $app = Get-AppHarnessExcelApp -NoCreate
    $reference = Get-AppHarnessPayloadValue -Payload $Payload -Name 'workbook'
    $workbook = $null
    if ($null -ne $reference -and -not [string]::IsNullOrWhiteSpace([string]$reference)) {
        $workbook = Get-AppHarnessExcelWorkbook -App $app -Workbook $reference
    }

    $app.CalculateFullRebuild()

    $result = @{ calculated = $true }
    if ($null -ne $workbook) {
        $result['workbook'] = [string]$workbook.Name
    }

    return $result
}

function Get-AppHarnessExcelApp {
    param([switch]$NoCreate)

    $app = $null
    try {
        $app = [System.Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application')
    }
    catch {
        $app = $null
    }

    if ($null -eq $app) {
        if ($NoCreate) {
            throw 'Excel is not running.'
        }

        $app = New-Object -ComObject Excel.Application
    }

    try {
        $app.DisplayAlerts = $false
    }
    catch {
    }

    return $app
}

function Get-AppHarnessExcelWorkbook {
    param($App, $Workbook)

    $target = ''
    if ($null -ne $Workbook) {
        $target = ([string]$Workbook).Trim()
    }

    if ([string]::IsNullOrEmpty($target)) {
        $active = $null
        try {
            $active = $App.ActiveWorkbook
        }
        catch {
        }

        if ($null -ne $active) {
            return $active
        }

        if ($App.Workbooks.Count -lt 1) {
            throw 'No workbook is open in Excel.'
        }

        return $App.Workbooks.Item(1)
    }

    $resolved = Resolve-AppHarnessExcelPath -Path $target
    $normalized = Normalize-AppHarnessExcelPath -Path $resolved

    foreach ($candidate in $App.Workbooks) {
        $full_name = Normalize-AppHarnessExcelPath -Path ([string]$candidate.FullName)
        if ([string]::Equals($full_name, $normalized, [StringComparison]::OrdinalIgnoreCase)) {
            return $candidate
        }
    }

    foreach ($candidate in $App.Workbooks) {
        if ([string]::Equals([string]$candidate.Name, $target, [StringComparison]::OrdinalIgnoreCase)) {
            return $candidate
        }
    }

    throw "Workbook '$target' is not open in Excel."
}

function Get-AppHarnessExcelWorksheet {
    param($Workbook, $Sheet)

    $target = ''
    if ($null -ne $Sheet) {
        $target = ([string]$Sheet).Trim()
    }

    if ([string]::IsNullOrEmpty($target)) {
        $active = $null
        try {
            $active = $Workbook.ActiveSheet
        }
        catch {
        }

        if ($null -ne $active) {
            return $active
        }

        if ($Workbook.Worksheets.Count -lt 1) {
            throw 'Workbook has no worksheets.'
        }

        return $Workbook.Worksheets.Item(1)
    }

    foreach ($worksheet in $Workbook.Worksheets) {
        if ([string]::Equals([string]$worksheet.Name, $target, [StringComparison]::OrdinalIgnoreCase)) {
            return $worksheet
        }
    }

    if ($target -match '^\d+$') {
        $index = [int]$target
        if ($index -ge 1 -and $index -le $Workbook.Worksheets.Count) {
            return $Workbook.Worksheets.Item($index)
        }
    }

    throw "Worksheet '$target' was not found in workbook '$($Workbook.Name)'."
}

function Get-AppHarnessExcelWorkbookInfo {
    param($Workbook)

    $sheets = @()
    $charts = 0
    foreach ($worksheet in $Workbook.Worksheets) {
        $sheets += [string]$worksheet.Name
        try {
            $charts += [int]$worksheet.ChartObjects().Count
        }
        catch {
        }
    }

    try {
        $charts += [int]$Workbook.Charts.Count
    }
    catch {
    }

    $active_sheet = $null
    try {
        $active_sheet = [string]$Workbook.ActiveSheet.Name
    }
    catch {
    }

    if ([string]::IsNullOrEmpty($active_sheet) -and $sheets.Count -gt 0) {
        $active_sheet = $sheets[0]
    }

    return @{
        workbook = [string]$Workbook.Name
        path = [string]$Workbook.FullName
        sheets = $sheets
        active_sheet = $active_sheet
        charts = $charts
    }
}

function ConvertTo-AppHarness2DArray {
    param($Values)

    if ($null -eq $Values) {
        throw 'values must not be null.'
    }

    if (-not ($Values -is [System.Array]) -and $Values -is [System.Collections.IList] -and -not ($Values -is [string])) {
        $Values = @($Values)
    }

    if ($Values -is [System.Array] -and $Values.Rank -eq 2) {
        $rows = $Values.GetLength(0)
        $columns = $Values.GetLength(1)
        $row_lower = $Values.GetLowerBound(0)
        $column_lower = $Values.GetLowerBound(1)
        $matrix = New-Object 'object[,]' $rows, $columns
        for ($row = 0; $row -lt $rows; $row++) {
            for ($column = 0; $column -lt $columns; $column++) {
                $matrix[$row, $column] = $Values.GetValue($row + $row_lower, $column + $column_lower)
            }
        }

        return ,$matrix
    }

    if ($Values -is [System.Array] -and $Values.Rank -eq 1) {
        $length = $Values.Length
        if ($length -eq 0) {
            throw 'values must not be empty.'
        }

        $lower = $Values.GetLowerBound(0)
        $has_rows = $false
        for ($index = 0; $index -lt $length; $index++) {
            if (Test-AppHarnessArrayLike -Value $Values.GetValue($index + $lower)) {
                $has_rows = $true
                break
            }
        }

        if ($has_rows) {
            $rows = $length
            $columns = 0
            for ($row = 0; $row -lt $rows; $row++) {
                $count = Get-AppHarnessArrayLength -Value $Values.GetValue($row + $lower)
                if ($count -gt $columns) {
                    $columns = $count
                }
            }

            if ($columns -eq 0) {
                throw 'values must contain at least one column.'
            }

            $matrix = New-Object 'object[,]' $rows, $columns
            for ($row = 0; $row -lt $rows; $row++) {
                $row_values = $Values.GetValue($row + $lower)
                $count = Get-AppHarnessArrayLength -Value $row_values
                for ($column = 0; $column -lt $columns; $column++) {
                    if ($column -lt $count) {
                        $matrix[$row, $column] = Get-AppHarnessArrayItem -Value $row_values -Index $column
                    }
                    else {
                        $matrix[$row, $column] = $null
                    }
                }
            }

            return ,$matrix
        }

        $matrix = New-Object 'object[,]' 1, $length
        for ($column = 0; $column -lt $length; $column++) {
            $matrix[0, $column] = $Values.GetValue($column + $lower)
        }

        return ,$matrix
    }

    $matrix = New-Object 'object[,]' 1, 1
    $matrix[0, 0] = $Values
    return ,$matrix
}

function ConvertFrom-AppHarnessComArray {
    param($InputObject)

    if ($null -eq $InputObject) {
        return ,@($null)
    }

    if ($InputObject -is [System.Array]) {
        if ($InputObject.Rank -eq 2) {
            $rows = $InputObject.GetLength(0)
            $columns = $InputObject.GetLength(1)
            $row_lower = $InputObject.GetLowerBound(0)
            $column_lower = $InputObject.GetLowerBound(1)
            $result = New-Object 'object[]' $rows
            for ($row = 0; $row -lt $rows; $row++) {
                $line = New-Object 'object[]' $columns
                for ($column = 0; $column -lt $columns; $column++) {
                    $line[$column] = $InputObject.GetValue($row + $row_lower, $column + $column_lower)
                }

                $result[$row] = $line
            }

            return ,$result
        }

        $length = $InputObject.Length
        $lower = $InputObject.GetLowerBound(0)
        $flat = New-Object 'object[]' $length
        for ($index = 0; $index -lt $length; $index++) {
            $flat[$index] = $InputObject.GetValue($index + $lower)
        }

        return ,$flat
    }

    return ,@($InputObject)
}

function ConvertFrom-AppHarnessRangeValues {
    param($Range)

    $raw = $Range.Value2
    if ($Range.Cells.Count -eq 1) {
        $values = @(,@($raw))
    }
    else {
        $converted = ConvertFrom-AppHarnessComArray -InputObject $raw
        if ($converted -is [System.Array] -and $converted.Count -gt 0 -and $converted[0] -is [System.Array]) {
            $values = $converted
        }
        elseif ($converted -is [System.Array]) {
            $values = @(,$converted)
        }
        else {
            $values = @(,@($converted))
        }
    }

    return ,$values
}

function Test-AppHarnessArrayLike {
    param($Value)

    if ($Value -is [string]) {
        return $false
    }

    if ($Value -is [System.Array]) {
        return $true
    }

    return ($Value -is [System.Collections.IList])
}

function Get-AppHarnessArrayLength {
    param($Value)

    if ($null -eq $Value) {
        return 0
    }

    if ($Value -is [System.Array]) {
        return $Value.Length
    }

    if ($Value -is [System.Collections.IList]) {
        return $Value.Count
    }

    return 1
}

function Get-AppHarnessArrayItem {
    param($Value, [int]$Index)

    if ($Value -is [System.Array]) {
        return $Value.GetValue($Index + $Value.GetLowerBound(0))
    }

    if ($Value -is [System.Collections.IList]) {
        return $Value[$Index]
    }

    return $Value
}

function Get-AppHarnessPayloadValue {
    param($Payload, [string]$Name)

    if ($null -eq $Payload) {
        return $null
    }

    foreach ($key in @($Payload.Keys)) {
        if ([string]::Equals([string]$key, $Name, [StringComparison]::OrdinalIgnoreCase)) {
            return $Payload[$key]
        }
    }

    return $null
}

function ConvertTo-AppHarnessBool {
    param($Value, [bool]$Default = $false)

    if ($null -eq $Value) {
        return $Default
    }

    if ($Value -is [bool]) {
        return $Value
    }

    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) {
        return ([double]$Value -ne 0)
    }

    $text = ([string]$Value).Trim()
    if ($text.Length -eq 0) {
        return $Default
    }

    if ([string]::Equals($text, 'true', [StringComparison]::OrdinalIgnoreCase) -or
        [string]::Equals($text, 'yes', [StringComparison]::OrdinalIgnoreCase) -or
        $text -eq '1') {
        return $true
    }

    if ([string]::Equals($text, 'false', [StringComparison]::OrdinalIgnoreCase) -or
        [string]::Equals($text, 'no', [StringComparison]::OrdinalIgnoreCase) -or
        $text -eq '0') {
        return $false
    }

    return $Default
}

function Resolve-AppHarnessExcelPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $Path
    }

    $trimmed = $Path.Trim()
    if ($trimmed -match '^/mnt/([a-zA-Z])/(.*)$') {
        $drive = $matches[1].ToUpperInvariant()
        $rest = $matches[2].Replace('/', '\')
        return "${drive}:\$rest"
    }

    if ($trimmed.StartsWith('/')) {
        $distro = $env:WSL_DISTRO_NAME
        if ([string]::IsNullOrWhiteSpace($distro)) {
            $current = $null
            try {
                $current = (Get-Location).Path
            }
            catch {
            }

            if ($current -match '^\\wsl(?:\.localhost|\$)\([^\\]+)') {
                $distro = $matches[1]
            }
        }

        if ([string]::IsNullOrWhiteSpace($distro)) {
            throw "Cannot translate Unix path '$trimmed' to a Windows path. Pass a Windows path such as a \\wsl.localhost share path."
        }

        $relative = $trimmed.TrimStart('/').Replace('/', '\')
        return "\\wsl.localhost\$distro\$relative"
    }

    return $trimmed
}

function Normalize-AppHarnessExcelPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ''
    }

    $normalized = $Path.Trim().Replace('/', '\')
    while ($normalized.Length -gt 3 -and $normalized.EndsWith('\')) {
        $normalized = $normalized.Substring(0, $normalized.Length - 1)
    }

    return $normalized
}

function Get-AppHarnessExceptionMessage {
    param($ErrorRecord)

    $exception = $ErrorRecord.Exception
    $message = ''
    while ($null -ne $exception) {
        if (-not [string]::IsNullOrWhiteSpace($exception.Message)) {
            $message = $exception.Message
        }

        $exception = $exception.InnerException
    }

    if ([string]::IsNullOrWhiteSpace($message)) {
        $message = [string]$ErrorRecord
    }

    return $message
}

function Release-AppHarnessComObject {
    param($Object)

    if ($null -eq $Object) {
        return
    }

    try {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($Object)
    }
    catch {
    }
}

Export-ModuleMember -Function Invoke-AppHarnessExcel
