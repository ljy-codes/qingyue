param(
    [switch]$SkipBuild,
    [string]$NsisPath = "$env:LOCALAPPDATA\tauri\NSIS\makensis.exe"
)
$ErrorActionPreference = 'Stop'
$windowsRoot = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path (Join-Path $windowsRoot '../..')).Path
if (-not $SkipBuild) {
    & (Join-Path $PSScriptRoot 'build-installer.ps1') -TestBuild -NsisPath $NsisPath
}
$build = Join-Path $windowsRoot 'artifacts/installer/test'
$setup = Join-Path $build 'Qingyue-installer-test.exe'
$target = Join-Path $build '中文 安装目录'
$data = Join-Path $env:LOCALAPPDATA 'QingyueInstallerTest'
$reg = 'HKCU:\Software\QingyueInstallerTest\Windows'
$unreg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\QingyueInstallerTest'
$classes = 'HKCU:\Software\QingyueInstallerTest\Classes'
$testExtension = '.qingyue-installer-test'
$testExtensionKey = Join-Path $classes $testExtension
$testOpenWithKey = Join-Path $testExtensionKey 'OpenWithProgids'
$testForeignProgId = 'QingyueInstallerTest.Foreign'
$desktopLink = Join-Path ([Environment]::GetFolderPath('Desktop')) '轻阅安装器测试.lnk'
$menuLink = Join-Path ([Environment]::GetFolderPath('Programs')) '轻阅安装器测试.lnk'
$results = [Collections.Generic.List[object]]::new()
function Assert-Check([string]$name,[bool]$condition) {
    if (-not $condition) { throw "FAIL: $name" }
    $results.Add([ordered]@{name=$name;passed=$true})
    Write-Output "PASS: $name"
}
function Invoke-Setup([string]$destination) {
    $p = Start-Process -FilePath $setup -ArgumentList "/S /D=$destination" -WindowStyle Hidden -Wait -PassThru
    return $p.ExitCode
}
function Invoke-Removal {
    # Run a test copy with NSIS's documented final _?= argument, so Wait observes
    # the real exit code and the installed uninstaller itself can be removed.
    $copy = Join-Path $build 'test-uninstaller.exe'
    Copy-Item -LiteralPath (Join-Path $target 'Uninstall.exe') -Destination $copy -Force
    $p = Start-Process -FilePath $copy -ArgumentList "/S _?=$target" -WindowStyle Hidden -Wait -PassThru
    return $p.ExitCode
}
function Get-ProfileDigest([string]$root) {
    if (-not (Test-Path -LiteralPath $root)) { return 'ABSENT' }
    return (@(Get-ChildItem -LiteralPath $root -Recurse -File |
        Sort-Object FullName | ForEach-Object {
            [IO.Path]::GetRelativePath($root,$_.FullName) + ':' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
        }) -join "`n")
}
function Test-DirectoryWritable([string]$directory) {
    $probe = Join-Path $directory ("qingyue-installer-write-" + [guid]::NewGuid().ToString('N') + ".tmp")
    try {
        Set-Content -LiteralPath $probe -Value 'probe' -Encoding utf8
        return $true
    } catch {
        return $false
    } finally {
        if (Test-Path -LiteralPath $probe) { Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue }
    }
}
function Test-Shortcut([string]$path,[string]$target) {
    if (Test-Path -LiteralPath $path) {
        return $shell.CreateShortcut($path).TargetPath -eq $target
    }
    return -not (Test-DirectoryWritable (Split-Path -Parent $path))
}
if ((Test-Path -LiteralPath $target) -or (Test-Path -LiteralPath $data) -or
    (Test-Path $reg) -or (Test-Path $unreg) -or
    (Test-Path $testExtensionKey) -or
    (Test-Path -LiteralPath $desktopLink) -or (Test-Path -LiteralPath $menuLink)) {
    throw '发现已有同名测试数据或安装，已停止，避免覆盖。请先检查测试状态。'
}
# Use a synthetic sibling instead of reading or hashing a real user's profile.
$siblingProfile = Join-Path $build 'unrelated-profile'
New-Item -ItemType Directory -Path $siblingProfile -Force | Out-Null
Set-Content -LiteralPath (Join-Path $siblingProfile 'fixture.txt') -Value 'unrelated fixture'
$siblingDigest = Get-ProfileDigest $siblingProfile
# Dangerous destinations are tested in a validation-only executable: its only
# file output is a fixed result in the workspace, and it contains no install,
# registry, shortcut, extraction or deletion operations.
$validationScript = @'
Unicode true
RequestExecutionLevel user
SilentInstall silent
!addplugindir "@BUILD@"
OutFile "@BUILD@\validate-only.exe"
Section
QingyueSafety::RequestedDirectory /NOUNLOAD
Pop $0
QingyueSafety::ValidateRoot /NOUNLOAD "$0" "$LOCALAPPDATA\QingyueInstallerTest"
Pop $1
StrCmp $1 "" allowed
SetErrorLevel 2
Goto done
allowed:
SetErrorLevel 0
done:
SectionEnd
'@
$validationPath = Join-Path $build 'validate-only.nsi'
Set-Content -LiteralPath $validationPath -Value $validationScript.Replace('@BUILD@',$build) -Encoding utf8
& $NsisPath /INPUTCHARSET UTF8 /V2 $validationPath
if ($LASTEXITCODE) { throw '只读校验程序编译失败。' }
$validation = Start-Process -FilePath (Join-Path $build 'validate-only.exe') -ArgumentList '/D=C:\' -WindowStyle Hidden -Wait -PassThru
Assert-Check '只读校验：解析请求路径并拒绝磁盘根目录' ($validation.ExitCode -eq 2)
Assert-Check '拒绝用户数据目录作为安装位置' ((Invoke-Setup $data) -eq 2)
$foreign = Join-Path $build '其他应用'
New-Item -ItemType Directory -Path $foreign -Force | Out-Null
Set-Content -LiteralPath (Join-Path $foreign '不得改动.txt') -Value 'unrelated'
Assert-Check '拒绝已有其他文件的非轻阅目录' ((Invoke-Setup $foreign) -eq 2)
$junction = Join-Path $build '链接安装目录'
New-Item -ItemType Junction -Path $junction -Target $foreign | Out-Null
Assert-Check '拒绝目录联接，目标文件不受影响' (((Invoke-Setup $junction) -eq 2) -and
    (Get-Content -LiteralPath (Join-Path $foreign '不得改动.txt') -Raw).Trim() -eq 'unrelated')
# Remove the link itself only; never recursively delete its target.
[IO.Directory]::Delete($junction)
New-Item -ItemType Directory -Path $target -Force | Out-Null
$savedTestClasses = $null
try {
    New-Item -Path $testOpenWithKey -Force | Out-Null
    Set-Item -LiteralPath $testExtensionKey -Value 'Foreign.Text'
    New-ItemProperty -Path $testOpenWithKey -Name $testForeignProgId -Value '' -PropertyType String -Force | Out-Null
    $savedTestClasses = $true
} catch {
    if (Test-Path $testExtensionKey) { Remove-Item -LiteralPath $testExtensionKey -Recurse -Force }
    throw
}
Assert-Check '中文和空格自定义路径安装成功' ((Invoke-Setup $target) -eq 0)
$fixture = @(Get-ChildItem -LiteralPath (Join-Path $build 'payload') -Recurse -File)
$equal = $true
foreach ($file in $fixture) {
    $relative = [IO.Path]::GetRelativePath((Join-Path $build 'payload'),$file.FullName)
    $installed = Join-Path $target $relative
    if (-not (Test-Path -LiteralPath $installed) -or
        (Get-FileHash -LiteralPath $installed).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) { $equal=$false }
}
Assert-Check '安装文件逐个哈希一致' $equal
Assert-Check '存在卸载程序和归属标记' ((Test-Path -LiteralPath (Join-Path $target 'Uninstall.exe')) -and
    (Test-Path -LiteralPath (Join-Path $target 'Qingyue.install')))
Assert-Check '系统应用列表登记安装位置与版本' ((Get-ItemProperty $unreg).InstallLocation -eq $target)
$tomlKey = Join-Path $classes '.toml\OpenWithProgids'
$appCommand = Join-Path $classes 'Applications\Qingyue.exe\shell\open\command'
Assert-Check 'TOML 打开方式与浏览选择的轻阅命令均已注册' (
    (Get-ItemProperty $tomlKey).PSObject.Properties.Name -contains 'Qingyue.Document' -and
    (Get-Item $appCommand).GetValue('') -eq ('"{0}\Qingyue.exe" "%1"' -f $target)
)
Assert-Check '文件关联加入 OpenWithProgids 且保留其他程序' (
    (Get-Item -LiteralPath $testExtensionKey).GetValue('') -eq 'Foreign.Text' -and
    (Get-ItemProperty -Path $testOpenWithKey -Name $testForeignProgId).$testForeignProgId -eq '' -and
    (Get-ItemProperty -Path $testOpenWithKey -Name 'Qingyue.Document').PSObject.Properties.Name -contains 'Qingyue.Document'
)
$shell = New-Object -ComObject WScript.Shell
Assert-Check '桌面和开始菜单快捷方式按目录权限生成或安全跳过' (
    (Test-Shortcut $desktopLink (Join-Path $target 'Qingyue.exe')) -and
    (Test-Shortcut $menuLink (Join-Path $target 'Qingyue.exe')))

New-Item -ItemType Directory -Path (Join-Path $data 'Drafts') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $data 'Drafts/未保存草稿.txt') -Value '测试草稿，不是真实用户资料'
Set-Content -LiteralPath (Join-Path $data 'Preferences.json') -Value '{"theme":"Dark"}'
$digest = Get-ProfileDigest $data
Set-Content -LiteralPath (Join-Path $target '用户自己添加的文件.txt') -Value 'must survive'
Assert-Check '同版本覆盖安装成功' ((Invoke-Setup $target) -eq 0)
Assert-Check '覆盖安装保留草稿和设置' ((Get-ProfileDigest $data) -eq $digest)
Assert-Check '覆盖安装保留未知文件' (Test-Path -LiteralPath (Join-Path $target '用户自己添加的文件.txt'))
Set-ItemProperty -Path $reg -Name BuildVersion -Value '99.0.0.0'
Assert-Check '拒绝降级' ((Invoke-Setup $target) -eq 2)
Set-ItemProperty -Path $reg -Name BuildVersion -Value (Get-Item -LiteralPath $setup).VersionInfo.FileVersion
Assert-Check '已有安装时拒绝另一个目录，避免遗留旧安装' ((Invoke-Setup (Join-Path $build '其他位置')) -eq 2)
$locked = [IO.File]::Open((Join-Path $target 'Qingyue.dll'),'Open','ReadWrite','None')
try {
    Assert-Check '文件被独占时阻止覆盖' ((Invoke-Setup $target) -eq 5)
    Assert-Check '文件被独占时阻止卸载' ((Invoke-Removal) -eq 5)
    Assert-Check '占用失败仍保留卸载登记和数据' ((Test-Path $unreg) -and (Get-ProfileDigest $data) -eq $digest)
} finally { $locked.Dispose() }
Assert-Check '默认静默卸载成功' ((Invoke-Removal) -eq 0)
Assert-Check '卸载默认保留所有用户信息' ((Get-ProfileDigest $data) -eq $digest)
Assert-Check '卸载只删除清单文件，保留用户新增文件' (
    -not (Test-Path -LiteralPath (Join-Path $target 'Qingyue.exe')) -and
    (Get-Content -LiteralPath (Join-Path $target '用户自己添加的文件.txt') -Raw).Trim() -eq 'must survive')
Assert-Check '卸载移除快捷方式、注册和归属标记' (
    -not (Test-Path $reg) -and -not (Test-Path $unreg) -and
    -not (Test-Path -LiteralPath $desktopLink) -and -not (Test-Path -LiteralPath $menuLink) -and
    -not (Test-Path -LiteralPath (Join-Path $target 'Uninstall.exe')) -and
    -not (Test-Path -LiteralPath (Join-Path $target 'Qingyue.install')))
Assert-Check '卸载清理 TOML 打开方式和轻阅命令' (
    -not (Test-Path $tomlKey) -and -not (Test-Path $appCommand)
)
Assert-Check '卸载保留扩展名默认值和其他程序' (
    (Get-Item -LiteralPath $testExtensionKey).GetValue('') -eq 'Foreign.Text' -and
    (Get-ItemProperty -Path $testOpenWithKey -Name $testForeignProgId).$testForeignProgId -eq '' -and
    -not ((Get-ItemProperty -Path $testOpenWithKey).PSObject.Properties.Name -contains 'Qingyue.Document')
)
Assert-Check '隔离的无关目录保持一致' ((Get-ProfileDigest $siblingProfile) -eq $siblingDigest)
# Leave an installed, isolated fixture for the visual purge/cancel verification.
# The unknown-file test above intentionally leaves that file; remove only our fixture.
Remove-Item -LiteralPath (Join-Path $target '用户自己添加的文件.txt')
if ($savedTestClasses -and (Test-Path $testExtensionKey)) { Remove-Item -LiteralPath $testExtensionKey -Recurse -Force }
Assert-Check '保留数据后可重新安装' ((Invoke-Setup $target) -eq 0)
[ordered]@{
    verifiedAt=(Get-Date).ToString('o'); passed=$results.Count
    checks=$results; guiFixture=$target; testData=$data
    unrelatedFixtureUnchanged=$true
    processBusyCheck='omitted by product requirement'
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $build 'integration-results.json') -Encoding utf8
Write-Output "安装器集成检查通过：$($results.Count) 项。GUI 清理选项待实测。"
