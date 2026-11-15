# Screenshot helpers for the app harness. Windows PowerShell 5.1 compatible.

Set-StrictMode -Version 2.0

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ('AppHarness.ScreenshotNative' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Text;
using System.Runtime.InteropServices;

namespace AppHarness
{
    public static class ScreenshotNative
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

        [DllImport("user32.dll")]
        public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll")]
        public static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool IsWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll")]
        public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);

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

function Save-AppHarnessScreenshot {
    [CmdletBinding()]
    param(
        [string]$Handle,
        [string]$Title,
        [string]$ProcessName,
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [ValidateSet('window', 'screen')]
        [string]$Mode = 'window'
    )

    $fullPath = Get-AppHarnessScreenshotFullPath -Path $Path
    $directory = [System.IO.Path]::GetDirectoryName($fullPath)
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not [System.IO.Directory]::Exists($directory)) {
        [void][System.IO.Directory]::CreateDirectory($directory)
    }

    $bitmap = $null
    $graphics = $null
    $hdc = [IntPtr]::Zero

    try {
        if ($Mode -eq 'screen') {
            $screenBounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
            $bitmap = New-Object System.Drawing.Bitmap $screenBounds.Width, $screenBounds.Height
            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
            $graphics.CopyFromScreen($screenBounds.Left, $screenBounds.Top, 0, 0, $bitmap.Size)
        } else {
            $resolved = Resolve-AppHarnessScreenshotWindow -Handle $Handle -Title $Title -ProcessName $ProcessName
            $handlePointer = [IntPtr]([Int64]::Parse($resolved.handle))
            $rect = [AppHarness.ScreenshotNative]::CreateRect()
            if (-not [AppHarness.ScreenshotNative]::GetWindowRect($handlePointer, [ref]$rect)) {
                throw "Unable to read bounds for window handle '$($resolved.handle)'."
            }

            $width = [int]($rect.Right - $rect.Left)
            $height = [int]($rect.Bottom - $rect.Top)
            if ($width -le 0 -or $height -le 0) {
                throw "Window handle '$($resolved.handle)' has no capturable area ($width x $height)."
            }

            $bitmap = New-Object System.Drawing.Bitmap $width, $height
            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)

            $captured = $false
            try {
                $hdc = $graphics.GetHdc()
                $captured = [AppHarness.ScreenshotNative]::PrintWindow($handlePointer, $hdc, 2)
            } catch {
                $captured = $false
            } finally {
                if ($hdc -ne [IntPtr]::Zero) {
                    $graphics.ReleaseHdc($hdc)
                    $hdc = [IntPtr]::Zero
                }
            }

            if (-not $captured) {
                $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bitmap.Size)
            }
        }

        $bitmap.Save($fullPath, [System.Drawing.Imaging.ImageFormat]::Png)
        return @{ path = $fullPath; width = [int]$bitmap.Width; height = [int]$bitmap.Height }
    } finally {
        if ($null -ne $graphics) {
            $graphics.Dispose()
        }

        if ($null -ne $bitmap) {
            $bitmap.Dispose()
        }
    }
}

function Resolve-AppHarnessScreenshotWindow {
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
        if (-not [AppHarness.ScreenshotNative]::IsWindow($handlePointer)) {
            throw "No window exists for handle '$Handle'."
        }

        return @{ handle = $handleValue.ToString(); title = ''; process_name = '' }
    }

    if ([string]::IsNullOrWhiteSpace($Title) -and [string]::IsNullOrWhiteSpace($ProcessName)) {
        throw "A window handle, title, or process name is required to resolve a window."
    }

    $normalizedProcessName = Get-AppHarnessScreenshotProcessName -ProcessName $ProcessName
    $candidates = @(Get-AppHarnessScreenshotWindows)

    if (-not [string]::IsNullOrWhiteSpace($Title)) {
        $candidates = @($candidates | Where-Object { $_.title.IndexOf($Title, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    }

    if (-not [string]::IsNullOrWhiteSpace($ProcessName)) {
        $candidates = @($candidates | Where-Object { (Get-AppHarnessScreenshotProcessName -ProcessName $_.process_name) -eq $normalizedProcessName })
    }

    if ($candidates.Count -eq 0) {
        $descriptionParts = @()
        if (-not [string]::IsNullOrWhiteSpace($Title)) { $descriptionParts += "title containing '$Title'" }
        if (-not [string]::IsNullOrWhiteSpace($ProcessName)) { $descriptionParts += "process '$ProcessName'" }
        $description = $descriptionParts -join ' and '
        throw "No window found matching $description."
    }

    $selected = $candidates | Where-Object { $_.foreground } | Select-Object -First 1
    if ($null -eq $selected) {
        $selected = $candidates[0]
    }

    return @{ handle = [string]$selected.handle; title = $selected.title; process_name = $selected.process_name }
}

function Get-AppHarnessScreenshotWindows {
    $windows = New-Object System.Collections.ArrayList
    $processCache = @{}
    $foregroundHandle = [AppHarness.ScreenshotNative]::GetForegroundWindow().ToInt64()

    foreach ($handle in [AppHarness.ScreenshotNative]::GetTopLevelWindows()) {
        if (-not [AppHarness.ScreenshotNative]::IsWindowVisible($handle)) {
            continue
        }

        $title = Get-AppHarnessScreenshotWindowTitle -Handle $handle
        if ([string]::IsNullOrWhiteSpace($title)) {
            continue
        }

        $processIdValue = [uint32]0
        [void][AppHarness.ScreenshotNative]::GetWindowThreadProcessId($handle, [ref]$processIdValue)

        $processKey = [string]$processIdValue
        $processName = ''
        if ($processCache.ContainsKey($processKey)) {
            $processName = [string]$processCache[$processKey]
        } else {
            try {
                $process = Get-Process -Id ([int]$processIdValue) -ErrorAction Stop
                $processName = $process.ProcessName.ToUpperInvariant() + '.EXE'
            } catch {
                $processName = ''
            }

            $processCache[$processKey] = $processName
        }

        [void]$windows.Add(@{
            handle = $handle
            title = $title
            process_name = $processName
            foreground = ($handle.ToInt64() -eq $foregroundHandle)
        })
    }

    return @($windows.ToArray())
}

function Get-AppHarnessScreenshotWindowTitle {
    param([IntPtr]$Handle)

    $titleBuilder = New-Object System.Text.StringBuilder 1024
    [void][AppHarness.ScreenshotNative]::GetWindowText($Handle, $titleBuilder, $titleBuilder.Capacity)
    return $titleBuilder.ToString()
}

function Get-AppHarnessScreenshotProcessName {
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

function Get-AppHarnessScreenshotFullPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "A screenshot path is required."
    }

    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }

    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Path))
}

Export-ModuleMember -Function @(
    'Save-AppHarnessScreenshot'
)
