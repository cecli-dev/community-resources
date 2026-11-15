# UI Automation helpers for the app harness. Windows PowerShell 5.1 compatible.

Set-StrictMode -Version 2.0

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

if (-not ('AppHarness.NativeMethods' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Collections.Generic;

namespace AppHarness
{
    public static class NativeMethods
    {
        [StructLayout(LayoutKind.Sequential)]
        public struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")]
        public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

        [DllImport("user32.dll")]
        public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll")]
        public static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool IsWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool IsWindowEnabled(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool SetCursorPos(int X, int Y);

        [DllImport("user32.dll")]
        public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);

        public static RECT CreateRect()
        {
            return new RECT();
        }

        public static IntPtr[] GetTopLevelWindows()
        {
            List<IntPtr> handles = new List<IntPtr>();
            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
            {
                handles.Add(hWnd);
                return true;
            }, IntPtr.Zero);

            return handles.ToArray();
        }
    }
}
"@
}

$script:AppHarnessPatternDefinitions = @(
    @{ Name = 'Invoke'; Pattern = [System.Windows.Automation.InvokePattern]::Pattern }
    @{ Name = 'Toggle'; Pattern = [System.Windows.Automation.TogglePattern]::Pattern }
    @{ Name = 'SelectionItem'; Pattern = [System.Windows.Automation.SelectionItemPattern]::Pattern }
    @{ Name = 'ExpandCollapse'; Pattern = [System.Windows.Automation.ExpandCollapsePattern]::Pattern }
    @{ Name = 'Value'; Pattern = [System.Windows.Automation.ValuePattern]::Pattern }
    @{ Name = 'Text'; Pattern = [System.Windows.Automation.TextPattern]::Pattern }
    @{ Name = 'Scroll'; Pattern = [System.Windows.Automation.ScrollPattern]::Pattern }
    @{ Name = 'ScrollItem'; Pattern = [System.Windows.Automation.ScrollItemPattern]::Pattern }
    @{ Name = 'Selection'; Pattern = [System.Windows.Automation.SelectionPattern]::Pattern }
    @{ Name = 'Grid'; Pattern = [System.Windows.Automation.GridPattern]::Pattern }
    @{ Name = 'GridItem'; Pattern = [System.Windows.Automation.GridItemPattern]::Pattern }
    @{ Name = 'Table'; Pattern = [System.Windows.Automation.TablePattern]::Pattern }
    @{ Name = 'TableItem'; Pattern = [System.Windows.Automation.TableItemPattern]::Pattern }
    @{ Name = 'RangeValue'; Pattern = [System.Windows.Automation.RangeValuePattern]::Pattern }
    @{ Name = 'Window'; Pattern = [System.Windows.Automation.WindowPattern]::Pattern }
    @{ Name = 'Transform'; Pattern = [System.Windows.Automation.TransformPattern]::Pattern }
    @{ Name = 'Dock'; Pattern = [System.Windows.Automation.DockPattern]::Pattern }
    @{ Name = 'LegacyIAccessible'; Pattern = [System.Windows.Automation.AutomationPattern]::LookupById(10020) }
)

function Get-AppHarnessWindows {
    [CmdletBinding()]
    param()

    $windows = New-Object System.Collections.ArrayList
    $processNames = @{}
    $foregroundHandle = [AppHarness.NativeMethods]::GetForegroundWindow().ToInt64()

    foreach ($handle in [AppHarness.NativeMethods]::GetTopLevelWindows()) {
        if (-not [AppHarness.NativeMethods]::IsWindowVisible($handle)) {
            continue
        }

        $titleBuilder = New-Object System.Text.StringBuilder 1024
        [void][AppHarness.NativeMethods]::GetWindowText($handle, $titleBuilder, $titleBuilder.Capacity)
        if ([string]::IsNullOrWhiteSpace($titleBuilder.ToString())) {
            continue
        }

        $windowInfo = Get-AppHarnessWindowInfo -Handle $handle -ProcessCache $processNames -ForegroundHandle $foregroundHandle
        [void]$windows.Add($windowInfo)
    }

    return @($windows.ToArray())
}

function Resolve-AppHarnessWindow {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName
    )

    if (-not [string]::IsNullOrWhiteSpace($Handle)) {
        $handleValue = [Int64]0
        if (-not [Int64]::TryParse($Handle.Trim(), [ref]$handleValue)) {
            throw "Invalid window handle '$Handle': expected a decimal window handle."
        }

        $handlePointer = [IntPtr]$handleValue
        if (-not [AppHarness.NativeMethods]::IsWindow($handlePointer)) {
            throw "No window exists for handle '$Handle'."
        }

        $element = Get-AppHarnessWindowElement -Handle $handlePointer
        return @{ handle = $handleValue.ToString(); element = $element }
    }

    if ([string]::IsNullOrWhiteSpace($Title) -and [string]::IsNullOrWhiteSpace($ProcessName)) {
        throw "A window handle, title, or process name is required to resolve a window."
    }

    $candidates = @(Get-AppHarnessWindows)
    if (-not [string]::IsNullOrWhiteSpace($Title)) {
        $candidates = @($candidates | Where-Object { $_.title.IndexOf($Title, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    }

    if (-not [string]::IsNullOrWhiteSpace($ProcessName)) {
        $normalizedProcessName = Get-AppHarnessNormalizedProcessName -ProcessName $ProcessName
        $candidates = @($candidates | Where-Object { (Get-AppHarnessNormalizedProcessName -ProcessName $_.process_name) -eq $normalizedProcessName })
    }

    if ($candidates.Count -eq 0) {
        $descriptionParts = @()
        if (-not [string]::IsNullOrWhiteSpace($Title)) { $descriptionParts += "title containing '$Title'" }
        if (-not [string]::IsNullOrWhiteSpace($ProcessName)) { $descriptionParts += "process '$ProcessName'" }
        $description = $descriptionParts -join ' and '
        throw "No window found matching $description."
    }

    $selected = $candidates | Where-Object { $_.foreground } | Select-Object -First 1
    if ($null -eq $selected -and -not [string]::IsNullOrWhiteSpace($Title)) {
        $selected = $candidates | Where-Object { $_.title -eq $Title } | Select-Object -First 1
    }

    if ($null -eq $selected) {
        $selected = $candidates[0]
    }

    $selectedHandle = [IntPtr]([Int64]::Parse($selected.handle))
    $element = Get-AppHarnessWindowElement -Handle $selectedHandle
    return @{ handle = [string]$selected.handle; element = $element }
}

function Get-AppHarnessSnapshot {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [int]$MaxDepth = 8,
        [int]$MaxElements = 1200,
        [switch]$IncludeOffscreen
    )

    if ($MaxDepth -lt 0) {
        throw "MaxDepth must be zero or greater."
    }

    if ($MaxElements -lt 1) {
        throw "MaxElements must be at least one."
    }

    $resolved = Resolve-AppHarnessWindow -Handle $Handle -Title $Title -ProcessName $ProcessName
    $handlePointer = [IntPtr]([Int64]::Parse($resolved.handle))
    $windowInfo = Get-AppHarnessWindowInfo -Handle $handlePointer -ProcessCache @{} -ForegroundHandle ([AppHarness.NativeMethods]::GetForegroundWindow().ToInt64())

    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $elements = New-Object System.Collections.ArrayList
    $queue = New-Object System.Collections.Queue
    $truncated = $false
    $idCounter = 1

    $rootRecord = New-AppHarnessElementRecord -Element $resolved.element -Id 'e1' -ParentId $null -Depth 0 -Index 0 -IncludeValue $true
    [void]$elements.Add($rootRecord)
    $queue.Enqueue([pscustomobject]@{ Element = $resolved.element; Id = 'e1'; Depth = 0 })

    while ($queue.Count -gt 0) {
        if ($elements.Count -ge $MaxElements) {
            $truncated = $true
            break
        }

        $current = $queue.Dequeue()
        if ($current.Depth -ge $MaxDepth) {
            continue
        }

        $child = $null
        try {
            $child = $walker.GetFirstChild($current.Element)
        } catch {
            $child = $null
        }

        $childIndex = 0
        while ($null -ne $child) {
            if ($elements.Count -ge $MaxElements) {
                $truncated = $true
                break
            }

            $record = New-AppHarnessElementRecord -Element $child -Id '' -ParentId $current.Id -Depth ($current.Depth + 1) -Index $childIndex -IncludeValue $true
            if ($IncludeOffscreen -or -not $record.offscreen) {
                $idCounter++
                $record.id = 'e' + $idCounter
                [void]$elements.Add($record)
                $queue.Enqueue([pscustomobject]@{ Element = $child; Id = $record.id; Depth = $record.depth })
            }

            $childIndex++
            try {
                $child = $walker.GetNextSibling($child)
            } catch {
                $child = $null
            }
        }

        if ($truncated) {
            break
        }
    }

    $elementArray = @($elements.ToArray())
    return @{
        window = $windowInfo
        elements = $elementArray
        truncated = $truncated
        element_count = $elementArray.Count
    }
}

function Resolve-AppHarnessElement {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [string]$RuntimeId,
        [string]$AutomationId,
        [string]$Name,
        [string]$ControlType
    )

    $window = Resolve-AppHarnessWindow -Handle $Handle -Title $Title -ProcessName $ProcessName
    $element = Find-AppHarnessElement -WindowElement $window.element -RuntimeId $RuntimeId -AutomationId $AutomationId -Name $Name -ControlType $ControlType
    return @{ handle = [string]$window.handle; window = $window.element; element = $element }
}

function Invoke-AppHarnessElement {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [string]$RuntimeId,
        [string]$AutomationId,
        [string]$Name,
        [string]$ControlType,
        [string]$Pattern = 'Invoke'
    )

    $resolved = Resolve-AppHarnessElement -Handle $Handle -Title $Title -ProcessName $ProcessName -RuntimeId $RuntimeId -AutomationId $AutomationId -Name $Name -ControlType $ControlType
    $elementObject = New-AppHarnessElementRecord -Element $resolved.element -Id 'e1' -ParentId $null -Depth 0 -Index 0 -IncludeValue $false

    Invoke-AppHarnessPattern -Element $resolved.element -Pattern $Pattern | Out-Null
    return @{ invoked = $true; element = $elementObject }
}

function Set-AppHarnessElementValue {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [string]$RuntimeId,
        [string]$AutomationId,
        [string]$Name,
        [string]$ControlType,
        [AllowEmptyString()]
        [string]$Value = ''
    )

    if ($null -eq $Value) {
        $Value = ''
    }

    $resolved = Resolve-AppHarnessElement -Handle $Handle -Title $Title -ProcessName $ProcessName -RuntimeId $RuntimeId -AutomationId $AutomationId -Name $Name -ControlType $ControlType
    $elementObject = New-AppHarnessElementRecord -Element $resolved.element -Id 'e1' -ParentId $null -Depth 0 -Index 0 -IncludeValue $false

    $valuePatternObject = Get-AppHarnessPatternObject -Element $resolved.element -Pattern ([System.Windows.Automation.ValuePattern]::Pattern)
    if ($null -eq $valuePatternObject) {
        throw "Element does not support the Value pattern and cannot be set."
    }

    $isReadOnly = $false
    try {
        $isReadOnly = [bool]$valuePatternObject.Current.IsReadOnly
    } catch {
        $isReadOnly = $false
    }

    if ($isReadOnly) {
        throw "Element is read-only and cannot be set."
    }

    try {
        $valuePatternObject.SetValue($Value)
    } catch {
        throw "Failed to set element value: $($_.Exception.Message)"
    }

    return @{ set = $true; element = $elementObject }
}

function Get-AppHarnessElementValue {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [string]$RuntimeId,
        [string]$AutomationId,
        [string]$Name,
        [string]$ControlType
    )

    $resolved = Resolve-AppHarnessElement -Handle $Handle -Title $Title -ProcessName $ProcessName -RuntimeId $RuntimeId -AutomationId $AutomationId -Name $Name -ControlType $ControlType

    $value = $null
    $valuePatternObject = Get-AppHarnessPatternObject -Element $resolved.element -Pattern ([System.Windows.Automation.ValuePattern]::Pattern)
    if ($null -ne $valuePatternObject) {
        try {
            $value = [string]$valuePatternObject.Current.Value
        } catch {
            $value = $null
        }
    }

    if ($null -eq $value) {
        try {
            $value = [string]$resolved.element.Current.Name
        } catch {
            $value = ''
        }
    }

    if ($null -eq $value) {
        $value = ''
    }

    $elementObject = New-AppHarnessElementRecord -Element $resolved.element -Id 'e1' -ParentId $null -Depth 0 -Index 0 -IncludeValue $false
    return @{ value = $value; element = $elementObject }
}

function Send-AppHarnessClick {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [Parameter(Mandatory = $true)]
        [int]$X,
        [Parameter(Mandatory = $true)]
        [int]$Y,
        [ValidateSet('left', 'right', 'middle')]
        [string]$Button = 'left',
        [switch]$Absolute
    )

    $screenX = $X
    $screenY = $Y

    if (-not $Absolute) {
        $resolved = Resolve-AppHarnessWindow -Handle $Handle -Title $Title -ProcessName $ProcessName
        $handlePointer = [IntPtr]([Int64]::Parse($resolved.handle))
        $rect = [AppHarness.NativeMethods]::CreateRect()
        if (-not [AppHarness.NativeMethods]::GetWindowRect($handlePointer, [ref]$rect)) {
            throw "Unable to read bounds for window handle '$($resolved.handle)'."
        }

        $screenX = $rect.Left + $X
        $screenY = $rect.Top + $Y
    }

    if (-not [AppHarness.NativeMethods]::SetCursorPos($screenX, $screenY)) {
        throw "Failed to move the cursor to ($screenX, $screenY)."
    }

    Start-Sleep -Milliseconds 30

    switch ($Button.ToLowerInvariant()) {
        'left' {
            [AppHarness.NativeMethods]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
            [AppHarness.NativeMethods]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
        }
        'right' {
            [AppHarness.NativeMethods]::mouse_event(0x0008, 0, 0, 0, [UIntPtr]::Zero)
            [AppHarness.NativeMethods]::mouse_event(0x0010, 0, 0, 0, [UIntPtr]::Zero)
        }
        'middle' {
            [AppHarness.NativeMethods]::mouse_event(0x0020, 0, 0, 0, [UIntPtr]::Zero)
            [AppHarness.NativeMethods]::mouse_event(0x0040, 0, 0, 0, [UIntPtr]::Zero)
        }
    }

    return @{ clicked = $true; screen = @{ x = $screenX; y = $screenY } }
}

function Send-AppHarnessKeys {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [Parameter(Mandatory = $true)]
        [string]$Keys,
        [bool]$Focus = $true
    )

    Add-Type -AssemblyName System.Windows.Forms

    if ($Focus) {
        $resolved = Resolve-AppHarnessWindow -Handle $Handle -Title $Title -ProcessName $ProcessName
        $handlePointer = [IntPtr]([Int64]::Parse($resolved.handle))
        [void][AppHarness.NativeMethods]::SetForegroundWindow($handlePointer)
        Start-Sleep -Milliseconds 150
    }

    [System.Windows.Forms.SendKeys]::SendWait($Keys)
    return @{ sent = $true }
}

function Get-AppHarnessWindowInfo {
    param(
        [IntPtr]$Handle,
        [hashtable]$ProcessCache,
        [Int64]$ForegroundHandle
    )

    $titleBuilder = New-Object System.Text.StringBuilder 1024
    [void][AppHarness.NativeMethods]::GetWindowText($Handle, $titleBuilder, $titleBuilder.Capacity)
    $title = $titleBuilder.ToString()

    $classBuilder = New-Object System.Text.StringBuilder 512
    [void][AppHarness.NativeMethods]::GetClassName($Handle, $classBuilder, $classBuilder.Capacity)
    $className = $classBuilder.ToString()

    $processIdValue = [uint32]0
    [void][AppHarness.NativeMethods]::GetWindowThreadProcessId($Handle, [ref]$processIdValue)

    $processKey = [string]$processIdValue
    $processName = ''
    if ($ProcessCache.ContainsKey($processKey)) {
        $processName = [string]$ProcessCache[$processKey]
    } else {
        try {
            $process = Get-Process -Id ([int]$processIdValue) -ErrorAction Stop
            $processName = $process.ProcessName.ToUpperInvariant() + '.EXE'
        } catch {
            $processName = ''
        }

        $ProcessCache[$processKey] = $processName
    }

    $rect = [AppHarness.NativeMethods]::CreateRect()
    $bounds = @{ left = 0; top = 0; width = 0; height = 0 }
    if ([AppHarness.NativeMethods]::GetWindowRect($Handle, [ref]$rect)) {
        $bounds = @{
            left = [int]$rect.Left
            top = [int]$rect.Top
            width = [int]($rect.Right - $rect.Left)
            height = [int]($rect.Bottom - $rect.Top)
        }
    }

    return @{
        handle = $Handle.ToInt64().ToString()
        process_id = [int]$processIdValue
        process_name = $processName
        title = $title
        class_name = $className
        bounds = $bounds
        foreground = ($Handle.ToInt64() -eq $ForegroundHandle)
        enabled = [bool][AppHarness.NativeMethods]::IsWindowEnabled($Handle)
    }
}

function Get-AppHarnessWindowElement {
    param([IntPtr]$Handle)

    try {
        $element = [System.Windows.Automation.AutomationElement]::FromHandle($Handle)
    } catch {
        throw "Unable to access UI Automation for window handle '$($Handle.ToInt64())': $($_.Exception.Message)"
    }

    if ($null -eq $element) {
        throw "UI Automation returned no element for window handle '$($Handle.ToInt64())'."
    }

    return $element
}

function Get-AppHarnessNormalizedProcessName {
    param([string]$ProcessName)

    if ([string]::IsNullOrWhiteSpace($ProcessName)) {
        return ''
    }

    $value = $ProcessName.Trim()
    if ($value.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase)) {
        $value = $value.Substring(0, $value.Length - 4)
    }

    return $value.ToUpperInvariant()
}

function New-AppHarnessElementRecord {
    param(
        $Element,
        [string]$Id,
        $ParentId = $null,
        [int]$Depth = 0,
        [int]$Index = 0,
        [bool]$IncludeValue = $true
    )

    $name = ''
    $automationId = ''
    $className = ''
    $controlType = ''
    $enabled = $false
    $offscreen = $false
    $value = $null
    $bounds = @{ left = 0; top = 0; width = 0; height = 0 }

    try {
        $name = [string]$Element.Current.Name
    } catch {
        $name = ''
    }

    try {
        $automationId = [string]$Element.Current.AutomationId
    } catch {
        $automationId = ''
    }

    try {
        $className = [string]$Element.Current.ClassName
    } catch {
        $className = ''
    }

    try {
        $controlTypeObject = $Element.Current.ControlType
        if ($null -ne $controlTypeObject) {
            $controlType = [string]$controlTypeObject.ProgrammaticName
            if ($controlType.StartsWith('ControlType.')) {
                $controlType = $controlType.Substring(12)
            }
        }
    } catch {
        $controlType = ''
    }

    try {
        $enabled = [bool]$Element.Current.IsEnabled
    } catch {
        $enabled = $false
    }

    try {
        $offscreen = [bool]$Element.Current.IsOffscreen
    } catch {
        $offscreen = $false
    }

    try {
        $rect = $Element.Current.BoundingRectangle
        if (-not $rect.IsEmpty) {
            $bounds = @{
                left = [int][Math]::Round($rect.Left)
                top = [int][Math]::Round($rect.Top)
                width = [int][Math]::Round($rect.Width)
                height = [int][Math]::Round($rect.Height)
            }
        }
    } catch {
        $bounds = @{ left = 0; top = 0; width = 0; height = 0 }
    }

    $patterns = @(Get-AppHarnessPatternNames -Element $Element)

    if ($IncludeValue -and ($patterns -contains 'Value')) {
        $valuePatternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.ValuePattern]::Pattern)
        if ($null -ne $valuePatternObject) {
            try {
                $value = [string]$valuePatternObject.Current.Value
            } catch {
                $value = $null
            }
        }
    }

    $runtimeId = ''
    try {
        $runtimeIds = $Element.GetRuntimeId()
        if ($null -ne $runtimeIds) {
            $runtimeId = (($runtimeIds | ForEach-Object { [string]$_ }) -join '.')
        }
    } catch {
        $runtimeId = ''
    }

    return @{
        id = $Id
        runtime_id = $runtimeId
        parent_id = $ParentId
        depth = $Depth
        index = $Index
        control_type = $controlType
        name = $name
        automation_id = $automationId
        class_name = $className
        value = $value
        enabled = $enabled
        offscreen = $offscreen
        bounds = $bounds
        patterns = $patterns
    }
}

function Get-AppHarnessPatternNames {
    param($Element)

    $names = New-Object System.Collections.ArrayList
    foreach ($definition in $script:AppHarnessPatternDefinitions) {
        $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern $definition.Pattern
        if ($null -ne $patternObject) {
            [void]$names.Add($definition.Name)
        }
    }

    return @($names.ToArray())
}

function Get-AppHarnessPatternObject {
    param($Element, $Pattern)

    $patternObject = $null
    try {
        if ($Element.TryGetCurrentPattern($Pattern, [ref]$patternObject)) {
            return $patternObject
        }
    } catch {
        return $null
    }

    return $null
}

function Invoke-AppHarnessPattern {
    param($Element, [string]$Pattern)

    $requested = ''
    if (-not [string]::IsNullOrWhiteSpace($Pattern)) {
        $requested = $Pattern.Trim().ToLowerInvariant()
    }

    if ($requested -eq 'auto' -or $requested -eq 'default' -or $requested -eq 'any') {
        $requested = ''
    }

    if ($requested -ne '') {
        if (Invoke-AppHarnessSpecificPattern -Element $Element -Pattern $requested) {
            return $true
        }
    }

    foreach ($candidate in @('invoke', 'toggle', 'selectionitem', 'expandcollapse', 'legacyiaccessible')) {
        if ($candidate -eq $requested) {
            continue
        }

        if (Invoke-AppHarnessSpecificPattern -Element $Element -Pattern $candidate) {
            return $true
        }
    }

    throw "Element does not support an invoke-compatible pattern (tried Invoke, Toggle, SelectionItem, ExpandCollapse, LegacyIAccessible)."
}

function Invoke-AppHarnessSpecificPattern {
    param($Element, [string]$Pattern)

    switch ($Pattern.ToLowerInvariant()) {
        'invoke' {
            $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.InvokePattern]::Pattern)
            if ($null -eq $patternObject) {
                return $false
            }

            $patternObject.Invoke()
            return $true
        }
        'toggle' {
            $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.TogglePattern]::Pattern)
            if ($null -eq $patternObject) {
                return $false
            }

            $patternObject.Toggle()
            return $true
        }
        'selectionitem' {
            $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.SelectionItemPattern]::Pattern)
            if ($null -eq $patternObject) {
                return $false
            }

            $patternObject.Select()
            return $true
        }
        'expandcollapse' {
            $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
            if ($null -eq $patternObject) {
                return $false
            }

            if ($patternObject.Current.ExpandCollapseState -eq [System.Windows.Automation.ExpandCollapseState]::Expanded) {
                $patternObject.Collapse()
            } else {
                $patternObject.Expand()
            }

            return $true
        }
        'legacyiaccessible' {
            $patternObject = Get-AppHarnessPatternObject -Element $Element -Pattern ([System.Windows.Automation.AutomationPattern]::LookupById(10020))
            if ($null -eq $patternObject) {
                return $false
            }

            $patternObject.DoDefaultAction()
            return $true
        }
        default {
            return $false
        }
    }
}

function Find-AppHarnessElement {
    param(
        $WindowElement,
        [string]$RuntimeId,
        [string]$AutomationId,
        [string]$Name,
        [string]$ControlType
    )

    $hasRuntimeId = -not [string]::IsNullOrWhiteSpace($RuntimeId)
    $hasAutomationId = -not [string]::IsNullOrWhiteSpace($AutomationId)
    $hasName = -not [string]::IsNullOrWhiteSpace($Name)
    $hasControlType = -not [string]::IsNullOrWhiteSpace($ControlType)

    if (-not $hasRuntimeId -and -not $hasAutomationId -and -not $hasName -and -not $hasControlType) {
        throw "An element selector (runtime id, automation id, name, or control type) is required."
    }

    if ($hasRuntimeId) {
        $runtimeIds = @()
        foreach ($part in $RuntimeId.Split('.')) {
            $runtimeValue = 0
            if (-not [int]::TryParse($part.Trim(), [ref]$runtimeValue)) {
                throw "Invalid runtime id '$RuntimeId': expected integers separated by dots."
            }

            $runtimeIds += $runtimeValue
        }

        $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::RuntimeIdProperty, [int[]]$runtimeIds)
        $found = Find-AppHarnessFirst -WindowElement $WindowElement -Condition $condition
        if ($null -ne $found) {
            return $found
        }
    }

    if ($hasAutomationId) {
        $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $AutomationId)
        if ($hasControlType) {
            $found = Find-AppHarnessByCondition -WindowElement $WindowElement -Condition $condition -ControlType $ControlType
        } else {
            $found = Find-AppHarnessFirst -WindowElement $WindowElement -Condition $condition
        }

        if ($null -ne $found) {
            return $found
        }
    }

    if ($hasName) {
        $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty, $Name)
        if ($hasControlType) {
            $found = Find-AppHarnessByCondition -WindowElement $WindowElement -Condition $condition -ControlType $ControlType
        } else {
            $found = Find-AppHarnessFirst -WindowElement $WindowElement -Condition $condition
        }

        if ($null -ne $found) {
            return $found
        }
    } elseif ($hasControlType) {
        $found = Find-AppHarnessByCondition -WindowElement $WindowElement -Condition ([System.Windows.Automation.Condition]::TrueCondition) -ControlType $ControlType
        if ($null -ne $found) {
            return $found
        }
    }

    $selectorParts = @()
    if ($hasRuntimeId) { $selectorParts += "runtime id '$RuntimeId'" }
    if ($hasAutomationId) { $selectorParts += "automation id '$AutomationId'" }
    if ($hasName) { $selectorParts += "name '$Name'" }
    if ($hasControlType) { $selectorParts += "control type '$ControlType'" }
    $selector = $selectorParts -join ', '

    throw "No element found matching $selector."
}

function Find-AppHarnessFirst {
    param($WindowElement, $Condition)

    try {
        $found = $WindowElement.FindFirst([System.Windows.Automation.TreeScope]::Subtree, $Condition)
    } catch {
        throw "UI Automation search failed: $($_.Exception.Message)"
    }

    return $found
}

function Find-AppHarnessByCondition {
    param($WindowElement, $Condition, [string]$ControlType)

    try {
        $matches = $WindowElement.FindAll([System.Windows.Automation.TreeScope]::Subtree, $Condition)
    } catch {
        throw "UI Automation search failed: $($_.Exception.Message)"
    }

    $visited = 0
    foreach ($candidate in $matches) {
        if (Test-AppHarnessElementControlType -Element $candidate -ControlType $ControlType) {
            return $candidate
        }

        $visited++
        if ($visited -ge 5000) {
            break
        }
    }

    return $null
}

function Test-AppHarnessElementControlType {
    param($Element, [string]$ControlType)

    if ([string]::IsNullOrWhiteSpace($ControlType)) {
        return $true
    }

    $expected = Get-AppHarnessControlTypeValue -ControlType $ControlType
    if ($null -eq $expected) {
        return $false
    }

    try {
        $actual = $Element.Current.ControlType
    } catch {
        return $false
    }

    return ($null -ne $actual -and $actual.Id -eq $expected.Id)
}

function Get-AppHarnessControlTypeValue {
    param([string]$ControlType)

    $normalized = $ControlType.Trim()
    if ($normalized.StartsWith('ControlType.')) {
        $normalized = $normalized.Substring(12)
    }

    $flags = [System.Reflection.BindingFlags]'Public,Static,IgnoreCase'
    $property = [System.Windows.Automation.ControlType].GetProperty($normalized, $flags)
    if ($null -eq $property) {
        throw "Unknown UI Automation control type '$ControlType'."
    }

    return $property.GetValue($null)
}

Export-ModuleMember -Function @(
    'Get-AppHarnessWindows',
    'Resolve-AppHarnessWindow',
    'Resolve-AppHarnessElement',
    'Get-AppHarnessSnapshot',
    'Invoke-AppHarnessElement',
    'Set-AppHarnessElementValue',
    'Get-AppHarnessElementValue',
    'Send-AppHarnessClick',
    'Send-AppHarnessKeys'
)
