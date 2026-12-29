#requires -Version 7.0
<#
.SYNOPSIS
Exercise the actual published Qingyue.exe through UI Automation, normal closes,
real process restarts and its existing-file second-instance handoff.
All documents and metadata belong to a fresh isolated fixture profile.
No clipboard, user profile, file association changes or forced process exits.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][Alias('AppPath')][string]$ExePath,
    [Alias('EvidenceDirectory')][string]$OutputDirectory,
    [switch]$CaptureScreenshots
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'This test requires an interactive Windows desktop and PowerShell 7.' }
$ExePath = [IO.Path]::GetFullPath($ExePath)
if ([IO.Path]::GetFileName($ExePath) -ne 'Qingyue.exe' -or -not [IO.File]::Exists($ExePath)) {
    throw 'Pass the actual published Qingyue.exe, not a test host or DLL.'
}
$windowsRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $windowsRoot 'artifacts/resume-lifecycle' }
$runRoot = Join-Path ([IO.Path]::GetFullPath($OutputDirectory)) ('run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
$fixtureProfile = Join-Path $runRoot 'profile'
$fixtureRoot = Join-Path $runRoot 'documents'
[void][IO.Directory]::CreateDirectory($fixtureProfile)
[void][IO.Directory]::CreateDirectory($fixtureRoot)
$utf8 = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, WindowsBase
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class QingyueLifecycleNative {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
}
'@
$oldDpi = [QingyueLifecycleNative]::SetThreadDpiAwarenessContext([IntPtr](-4))
$script:processes = [Collections.Generic.List[Diagnostics.Process]]::new()
$script:primary = $null
$script:mainHandle = [IntPtr]::Zero
$script:checks = [Collections.Generic.List[object]]::new()
$script:stage = 'initialize'
$script:failure = $null
$script:cleanupFailures = [Collections.Generic.List[string]]::new()

function Read-Json([string]$Path) {
    $parameters = @{ InputObject=[IO.File]::ReadAllText($Path) }
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $parameters.DateKind = 'String' }
    return ConvertFrom-Json @parameters
}
function Save-Json([string]$Path, $Value) {
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 15), $utf8)
}
function Assert-Check([bool]$Condition, [string]$Name, $Details = $null) {
    $record = [ordered]@{ name=$Name; passed=$Condition; at=[DateTimeOffset]::UtcNow.ToString('o'); details=$Details }
    $script:checks.Add($record)
    Save-Json (Join-Path $runRoot 'checks.json') @($script:checks.ToArray())
    if (-not $Condition) { throw "FAIL: $Name -- $($Details | ConvertTo-Json -Compress -Depth 5)" }
    Write-Output "PASS $Name"
}
function Wait-Until([scriptblock]$Test, [string]$Message, [int]$Milliseconds = 15000) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $last = $null
    do {
        try { $value = & $Test; if ($value) { return $value } }
        catch { $last = $_.Exception.Message }
        Start-Sleep -Milliseconds 80
    } while ($watch.ElapsedMilliseconds -lt $Milliseconds)
    throw "Timeout: $Message. Last UI error: $last"
}
function Main-Root {
    if (-not $script:primary -or $script:primary.HasExited) { throw 'The fixture main process has exited.' }
    return [Windows.Automation.AutomationElement]::FromHandle($script:mainHandle)
}
function Descendants($Root) {
    return @($Root.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition))
}
function Visible($Element) {
    if (-not $Element) { return $false }
    return -not $Element.Current.IsOffscreen -and $Element.Current.BoundingRectangle.Width -gt 0 -and $Element.Current.BoundingRectangle.Height -gt 0
}
function Find-Visible($Root, [string]$Id = '', [string]$Name = '', [string]$Type = '') {
    return @(Descendants $Root | Where-Object {
        (Visible $_) -and (-not $Id -or $_.Current.AutomationId -eq $Id) -and
        (-not $Name -or $_.Current.Name -eq $Name) -and
        (-not $Type -or $_.Current.ControlType.ProgrammaticName -eq ('ControlType.' + $Type))
    } | Select-Object -First 1)[0]
}
function Owned-Windows([Diagnostics.Process]$Process) {
    # WPF owned dialogs can be exposed below their owner instead of as desktop children.
    $processCondition = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty, $Process.Id)
    $windowCondition = [Windows.Automation.AndCondition]::new([Windows.Automation.Condition[]]@($processCondition,
        [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::Window)))
    $roots = [Collections.Generic.List[Windows.Automation.AutomationElement]]::new()
    foreach ($root in @([Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $processCondition))) { $roots.Add($root) }
    foreach ($handle in @($Process.MainWindowHandle, $(if ($script:primary -and $Process.Id -eq $script:primary.Id) { $script:mainHandle } else { [IntPtr]::Zero }))) {
        if ($handle -eq [IntPtr]::Zero) { continue }
        try {
            $root = [Windows.Automation.AutomationElement]::FromHandle($handle)
            if ($root.Current.ProcessId -eq $Process.Id) { $roots.Add($root) }
        } catch { }
    }
    $windows = [Collections.Generic.List[Windows.Automation.AutomationElement]]::new()
    $seen = [Collections.Generic.HashSet[int]]::new()
    foreach ($root in $roots) {
        try {
            $candidates = @($root) + @($root.FindAll([Windows.Automation.TreeScope]::Descendants, $windowCondition))
            foreach ($candidate in $candidates) {
                $current = $candidate.Current
                if ($current.ProcessId -ne $Process.Id -or $current.ControlType -ne [Windows.Automation.ControlType]::Window) { continue }
                if ($seen.Add($current.NativeWindowHandle)) { $windows.Add($candidate) }
            }
        } catch { }
    }
    return @($windows.ToArray())
}
function Find-ListItem($Root, [string]$Name) {
    $item = Find-Visible $Root -Name $Name -Type 'ListItem'
    if ($item) { return $item }
    # DisplayMemberPath can put the filename on a child Text peer while the item
    # peer's name uses the bound object's ToString(). Select the observed owner.
    $text = Find-Visible $Root -Name $Name -Type 'Text'
    $walker = [Windows.Automation.TreeWalker]::ControlViewWalker
    $item = $text
    while ($item -and $item.Current.ControlType -ne [Windows.Automation.ControlType]::ListItem) { $item = $walker.GetParent($item) }
    if ($item -and (Visible $item)) { return $item }
    return $null
}
function Snapshot([string]$Label) {
    $root = Main-Root
    $nodes = @(Descendants $root | Select-Object -First 650 | ForEach-Object {
        $item = $_.Current
        [ordered]@{ id=$item.AutomationId; name=$item.Name; type=$item.ControlType.ProgrammaticName;
            class=$item.ClassName; offscreen=$item.IsOffscreen; enabled=$item.IsEnabled;
            bounds=@($item.BoundingRectangle.X,$item.BoundingRectangle.Y,$item.BoundingRectangle.Width,$item.BoundingRectangle.Height) }
    })
    Save-Json (Join-Path $runRoot ($Label + '-uia.json')) ([ordered]@{
        observedAt=[DateTimeOffset]::UtcNow.ToString('o'); pid=$script:primary.Id;
        hwnd=$script:mainHandle.ToInt64(); title=$root.Current.Name; nodes=$nodes;
        windows=@(Owned-Windows $script:primary | ForEach-Object { [ordered]@{name=$_.Current.Name;hwnd=$_.Current.NativeWindowHandle;enabled=$_.Current.IsEnabled;offscreen=$_.Current.IsOffscreen} })
    })
    if ($CaptureScreenshots) {
        Add-Type -AssemblyName System.Drawing
        [void][QingyueLifecycleNative]::SetForegroundWindow($script:mainHandle)
        Start-Sleep -Milliseconds 150
        $bounds = $root.Current.BoundingRectangle
        $bitmap = [Drawing.Bitmap]::new([int][Math]::Ceiling($bounds.Width),[int][Math]::Ceiling($bounds.Height))
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try {
            # Capture only the fixture window, even if another app has focus.
            $dc = $graphics.GetHdc()
            try {
                if (-not [QingyueLifecycleNative]::PrintWindow($script:mainHandle,$dc,2)) { throw "Fixture capture failed" }
            } finally { $graphics.ReleaseHdc($dc) }
            $bitmap.Save((Join-Path $runRoot ($Label + '.png')), [Drawing.Imaging.ImageFormat]::Png)
        } finally { $graphics.Dispose(); $bitmap.Dispose() }
    }
}
function Invoke-Observed($Element, [string]$Description) {
    if (-not (Visible $Element)) { throw "Observed control is not visible: $Description" }
    $pattern = $null
    if (-not $Element.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
        throw "Observed control has no InvokePattern: $Description"
    }
    ([Windows.Automation.InvokePattern]$pattern).Invoke()
}
function Start-Actual([string[]]$Paths = @(), [switch]$Secondary) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $ExePath
    $info.UseShellExecute = $false
    $info.WorkingDirectory = Split-Path -Parent $ExePath
    $info.Environment['QINGYUE_SUPPORT_DIRECTORY'] = $fixtureProfile
    foreach ($path in $Paths) { $info.ArgumentList.Add($path) }
    $process = [Diagnostics.Process]::Start($info)
    $script:processes.Add($process)
    if ($Secondary) { return $process }
    $script:primary = $process
    $script:mainHandle = Wait-Until {
        $process.Refresh()
        if ($process.HasExited) { throw "Actual executable exited early: $($process.ExitCode)" }
        if ($process.MainWindowHandle -ne [IntPtr]::Zero) { $process.MainWindowHandle }
    } 'actual executable main window' 20000
}
function Close-Actual([string]$Label) {
    Snapshot ($Label + '-before-close')
    $root = Main-Root
    $pattern = $null
    if ($root.TryGetCurrentPattern([Windows.Automation.WindowPattern]::Pattern, [ref]$pattern)) {
        ([Windows.Automation.WindowPattern]$pattern).Close()
    } else { [void]$script:primary.CloseMainWindow() }
    [void](Wait-Until { $script:primary.Refresh(); $script:primary.HasExited } 'normal fixture application close' 20000)
    Assert-Check ($script:primary.ExitCode -eq 0) ($Label + ': actual app exits normally') $script:primary.ExitCode
    foreach ($name in @('Session.json','ReadingList.json','Settings.json')) {
        $path = Join-Path $fixtureProfile $name
        if ([IO.File]::Exists($path)) { Copy-Item -LiteralPath $path -Destination (Join-Path $runRoot ($Label + '-' + $name)) }
    }
    $script:primary = $null
    $script:mainHandle = [IntPtr]::Zero
}
function Reading-Items {
    return @(Read-Json (Join-Path $fixtureProfile 'ReadingList.json'))
}
function Assert-Latest([string]$Expected, [string]$Label) {
    $items = Reading-Items
    $ranked = @($items | Sort-Object { [DateTimeOffset]::Parse($_.LastOpenedAt) } -Descending)
    Assert-Check ($ranked.Count -gt 0 -and $ranked[0].Path -eq $Expected) ($Label + ': persisted latest explicit choice') @($ranked | Select-Object Path,LastOpenedAt,SourceAnchor)
}
function Assert-Home([string]$Expected, [string]$Label) {
    $stem = [IO.Path]::GetFileNameWithoutExtension($Expected)
    [void](Wait-Until {
        $hero = Find-Visible (Main-Root) -Id 'HomeContinueTitle'
        $hero -and $hero.Current.Name -eq $stem
    } "startup home hero must be $stem" 20000)
    Snapshot $Label
    $hero = Find-Visible (Main-Root) -Id 'HomeContinueTitle'
    Assert-Check ($hero.Current.Name -eq $stem) ($Label + ': observed startup hero') $hero.Current.Name
}
function Assert-Document([string]$Expected, [string]$Label) {
    $name = [IO.Path]::GetFileName($Expected)
    [void](Wait-Until {
        $root = Main-Root
        $title = $root.Current.Name
        $homeHero = Find-Visible $root -Id 'HomeContinueTitle'
        $document = Find-Visible $root -Name '只读阅读视图'
        $editor = Find-Visible $root -Name '文档编辑器'
        $title.Contains($name) -and -not $homeHero -and ($document -or $editor)
    } "visible document $name and hidden home" 20000)
    Snapshot $Label
    Assert-Check $true ($Label + ': actual document is visible and homepage hidden') (Main-Root).Current.Name
}
function Forward-Existing([string]$Path, [string]$Label) {
    Snapshot ($Label + '-before-open')
    $process = Start-Actual -Paths @($Path) -Secondary
    [void](Wait-Until { $process.Refresh(); $process.HasExited } 'second-instance file handoff' 15000)
    Assert-Check ($process.ExitCode -eq 0) ($Label + ': actual second-instance handoff succeeds') $process.ExitCode
    Assert-Document $Path $Label
}
function Open-FromLibrary([string]$Path, [string]$Label) {
    Snapshot ($Label + '-before-library')
    $button = Find-Visible (Main-Root) -Id 'ShellFilesButton' -Type 'Button'
    if (-not $button) { $button = Find-Visible (Main-Root) -Name '阅读清单' -Type 'Button' }
    Invoke-Observed $button 'observed files/library navigation button'
    $list = Wait-Until {
        $candidate = Find-Visible (Main-Root) -Id 'LibraryFilesList' -Type 'List'
        if (-not $candidate) { $candidate = Find-Visible (Main-Root) -Id 'ReadingList' -Type 'List' }
        $candidate
    } 'visible files/library list'
    Snapshot ($Label + '-library')
    $fileName = [IO.Path]::GetFileName($Path)
    $text = Find-Visible $list -Name $fileName -Type 'Text'
    if (-not $text) { throw "Reading-list fixture title not observed: $fileName" }
    $walker = [Windows.Automation.TreeWalker]::ControlViewWalker
    $item = $text
    while ($item -and $item.Current.ControlType -ne [Windows.Automation.ControlType]::ListItem) { $item = $walker.GetParent($item) }
    if (-not $item) { throw "No observed list item owns $fileName" }
    $selection = $null
    if (-not $item.TryGetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern, [ref]$selection)) { throw 'Reading item has no SelectionItemPattern.' }
    ([Windows.Automation.SelectionItemPattern]$selection).Select()
    Invoke-Observed (Find-Visible $item -Name ("打开 " + $fileName) -Type 'Button') 'selected library file open button'
    Assert-Document $Path $Label
}
function Open-FromQuick([string]$Path, [string]$Label) {
    Snapshot ($Label + '-before-quick')
    Invoke-Observed (Find-Visible (Main-Root) -Id 'ShellQuickButton' -Type 'Button') 'quick-open navigation'
    $dialog = Wait-Until {
        @(Owned-Windows $script:primary | Where-Object { (Visible $_) -and $_.Current.Name -eq '快速打开' } | Select-Object -First 1)[0]
    } 'actual quick-open dialog'
    $nodes = @(Descendants $dialog)
    Save-Json (Join-Path $runRoot ($Label + '-quick-observed.json')) @($nodes | ForEach-Object { [ordered]@{name=$_.Current.Name;id=$_.Current.AutomationId;type=$_.Current.ControlType.ProgrammaticName} })
    $query = Find-Visible $dialog -Type 'Edit'
    $value = $null
    if (-not $query -or -not $query.TryGetCurrentPattern([Windows.Automation.ValuePattern]::Pattern,[ref]$value)) { throw 'Observed quick-open query lacks ValuePattern.' }
    ([Windows.Automation.ValuePattern]$value).SetValue([IO.Path]::GetFileName($Path))
    $item = Wait-Until { Find-ListItem $dialog ([IO.Path]::GetFileName($Path)) } 'filtered fixture quick-open item'
    $selection = $null
    if (-not $item.TryGetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern,[ref]$selection)) { throw 'Observed quick-open item has no SelectionItemPattern.' }
    ([Windows.Automation.SelectionItemPattern]$selection).Select()
    Invoke-Observed (Find-Visible $dialog -Name '打开所选' -Type 'Button') 'quick-open selection button'
    Assert-Document $Path $Label
}
function Restart-Home([string]$Expected, [string]$Label) {
    Start-Actual
    Assert-Home $Expected $Label
}

try {
    $paths = [ordered]@{
        A = Join-Path $fixtureRoot 'A-章节.md'
        B = Join-Path $fixtureRoot 'B-文本.txt'
        C = Join-Path $fixtureRoot 'C-配置.json'
        CF = Join-Path $fixtureRoot 'cf.md'
    }
    $longMarkdown = '# A · 章节验收' + "`n`n" + ((1..120 | ForEach-Object { "## 第 $_ 章`n`n这是合成的阅读正文 $_，用于进度和重启验收。`n`n" }) -join '')
    [IO.File]::WriteAllText($paths.A, $longMarkdown, $utf8)
    [IO.File]::WriteAllText($paths.B, ((1..100 | ForEach-Object { "文本验收第 $_ 行，保留原文。" }) -join "`n"), $utf8)
    [IO.File]::WriteAllText($paths.C, '{"title":"C 配置验收","offline":true,"count":12}', $utf8)
    [IO.File]::WriteAllText($paths.CF, "# CF · 合成基线`n`n这不是用户的 cf.md，只用于检验续读排序。`n", $utf8)
    $initialHashes = @{}
    foreach ($path in $paths.Values) { $initialHashes[$path] = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
    Save-Json (Join-Path $fixtureProfile 'Settings.json') ([ordered]@{RestoreSession=$true;RecoveryEnabled=$true;Dark=$true;Theme='classic';LastUpdateCheckUtc=[DateTimeOffset]::UtcNow.ToString('o')})
    Save-Json (Join-Path $runRoot 'inputs.json') ([ordered]@{app=$ExePath;version=(Get-Item -LiteralPath $ExePath).VersionInfo.FileVersion;sha256=(Get-FileHash -LiteralPath $ExePath -Algorithm SHA256).Hash;profile=$fixtureProfile;documents=$initialHashes})

    $script:stage = 'seed-real-session'
    Start-Actual -Paths @($paths.A,$paths.B,$paths.C,$paths.CF)
    Assert-Document $paths.CF 'seed-cf'
    Close-Actual 'seed'
    $session = Read-Json (Join-Path $fixtureProfile 'Session.json')
    Assert-Check (@($session.Entries).Count -eq 4) 'real app saved four clean fixture tabs' @($session.Entries | Select-Object Path,Id)
    $cfOnly = @(Reading-Items | Where-Object Path -eq $paths.CF)
    Assert-Check ($cfOnly.Count -eq 1) 'fixture baseline has exactly one cf reading record'
    Save-Json (Join-Path $fixtureProfile 'ReadingList.json') $cfOnly

    $script:stage = 'legacy-partial-list-existing-file'
    Restart-Home $paths.CF 'legacy-only-cf-home'
    Forward-Existing $paths.A 'legacy-existing-A'
    Close-Actual 'after-A'
    Assert-Latest $paths.A 'after-A'
    Restart-Home $paths.A 'restart-A'

    $script:stage = 'library-route'
    Open-FromLibrary $paths.CF 'library-cf'
    Close-Actual 'after-library-cf'
    Assert-Latest $paths.CF 'after-library-cf'
    Restart-Home $paths.CF 'restart-library-cf'

    $script:stage = 'quick-open-restored-missing-record'
    Open-FromQuick $paths.B 'quick-B'
    Close-Actual 'after-quick-B'
    Assert-Latest $paths.B 'after-quick-B'
    Restart-Home $paths.B 'restart-quick-B'

    $script:stage = 'second-instance-restored-C'
    Forward-Existing $paths.C 'forward-C'
    Close-Actual 'after-forward-C'
    Assert-Latest $paths.C 'after-forward-C'
    Restart-Home $paths.C 'restart-C'

    $script:stage = 'explicit-tab-choice-and-reading'
    Snapshot 'before-tab-choice'
    Invoke-Observed (Find-Visible (Main-Root) -Id 'ShellDocumentButton' -Type 'Button') 'return to document'
    $strip = Wait-Until { Find-Visible (Main-Root) -Id 'TabStrip' } 'document tabs'
    $firstTab = Find-Visible $strip -Type 'TabItem'
    $firstTab.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Assert-Document $paths.A 'selected-tab-A'
    $preview = Find-Visible (Main-Root) -Name '只读阅读视图'
    if (-not $preview) {
        Invoke-Observed (Find-Visible (Main-Root) -Id 'ReadingButton' -Type 'Button') 'return to reading'
        $preview = Wait-Until { Find-Visible (Main-Root) -Name '只读阅读视图' } 'actual readonly A reading view'
    }
    $scrollProvider = $null
    if ($preview.TryGetCurrentPattern([Windows.Automation.ScrollPattern]::Pattern, [ref]$scrollProvider)) {
        $scrollProvider = [Windows.Automation.ScrollPattern]$scrollProvider
        [void](Wait-Until { $scrollProvider.Current.VerticallyScrollable } 'fixture reading view is scrollable')
        $scrollProvider.SetScrollPercent([Windows.Automation.ScrollPattern]::NoScroll, 80)
        [void](Wait-Until { $scrollProvider.Current.VerticalScrollPercent -gt 50 } 'actual reading viewport moved')
    } else {
        $bar = Wait-Until { Find-Visible $preview -Type 'ScrollBar' } 'reading view scrollbar'
        $range = $bar.GetCurrentPattern([Windows.Automation.RangeValuePattern]::Pattern)
        $range.SetValue($range.Current.Maximum * .8)
    }
    [void](Wait-Until {
        $status = Find-Visible (Main-Root) -Id 'ReadingStatus'
        $status -and $status.Current.Name -match '进度 (?:[1-9][0-9]?|100)%'
    } 'observed nonzero reading progress before normal close')
    Close-Actual 'after-read-A'
    Assert-Latest $paths.A 'after-read-A'
    $chosen = @(Reading-Items | Where-Object Path -eq $paths.A)[0]
    Assert-Check ($chosen.SourceAnchor -gt 0) 'normal close persists observed reading position' $chosen.SourceAnchor
    $chosenAt = [DateTimeOffset]::Parse($chosen.LastOpenedAt)
    for ($restart=1; $restart -le 3; $restart++) {
        $script:stage = 'stable-restart-' + $restart
        Restart-Home $paths.A ('stable-home-' + $restart)
        Close-Actual ('stable-close-' + $restart)
        Assert-Latest $paths.A ('stable-restart-' + $restart)
        $restored = @(Reading-Items | Where-Object Path -eq $paths.A)[0]
        Assert-Check ([DateTimeOffset]::Parse($restored.LastOpenedAt) -eq $chosenAt) ('automatic restart ' + $restart + ' preserves explicit-choice timestamp') $restored.LastOpenedAt
    }
    foreach ($path in $paths.Values) {
        Assert-Check ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $initialHashes[$path]) ('original fixture bytes unchanged: ' + [IO.Path]::GetFileName($path))
    }
} catch {
    $script:failure = $_.Exception.ToString()
    try { if ($script:primary -and -not $script:primary.HasExited) { Snapshot ('failure-' + $script:stage) } } catch { }
    Write-Output "FAIL stage=$($script:stage): $($script:failure)"
} finally {
    # Close only this script's own process windows, normally. Never kill a reader.
    foreach ($process in @($script:processes.ToArray() | Select-Object -Unique)) {
        try {
            $process.Refresh()
            if ($process.HasExited) { continue }
            # Close owned dialogs before their main owner. Re-read after each pass,
            # since closing one dialog can expose another owner or finish the app.
            $closed = $false
            for ($attempt=0; $attempt -lt 3 -and -not $closed; $attempt++) {
                $ownedWindows = @(Owned-Windows $process)
                $mainValue = if ($script:primary -and $process.Id -eq $script:primary.Id) { $script:mainHandle.ToInt64() } else { $process.MainWindowHandle.ToInt64() }
                foreach ($window in @($ownedWindows | Sort-Object { [long]$_.Current.NativeWindowHandle -eq $mainValue })) {
                    try {
                        $windowPattern = $null
                        if ($window.TryGetCurrentPattern([Windows.Automation.WindowPattern]::Pattern,[ref]$windowPattern)) { ([Windows.Automation.WindowPattern]$windowPattern).Close() }
                        Start-Sleep -Milliseconds 100
                    } catch { }
                }
                $closed = $process.WaitForExit(3000)
            }
            if (-not $closed) { $script:cleanupFailures.Add("Fixture PID $($process.Id) did not close normally; it was left running.") }
        } catch { $script:cleanupFailures.Add($_.Exception.Message) }
    }
    [void][QingyueLifecycleNative]::SetThreadDpiAwarenessContext($oldDpi)
    $passed = -not $script:failure -and $script:cleanupFailures.Count -eq 0
    $result = [ordered]@{
        completedAt=[DateTimeOffset]::UtcNow.ToString('o');passed=$passed;stage=$script:stage;
        app=$ExePath;profile=$fixtureProfile;evidence=$runRoot;checks=$script:checks.Count;
        failure=$script:failure;cleanupFailures=@($script:cleanupFailures.ToArray());
        scope='Actual published executable; synthetic documents and isolated profile; UIA observed controls, normal closes/restarts, second-instance open; no clipboard or user data. Explorer association itself is not changed or exercised.'
    }
    Save-Json (Join-Path $runRoot 'results.json') $result
    Save-Json (Join-Path $OutputDirectory 'results.json') $result
    Write-Output "Evidence: $runRoot"
}
if (-not $passed) { throw "Actual-executable lifecycle regression failed; see $runRoot/results.json" }
