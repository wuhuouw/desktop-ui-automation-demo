#Requires -Version 5.1

<#
Configurable desktop workflow for posting prepared comments to a target page.

The script uses existing, logged-in browser windows. It does not call the
target site's reply API and does not bypass the CAPTCHA: each CAPTCHA image
is copied to the configured recognizer window, the visible answer is read
through Windows UI Automation, and the answer is entered into the page using
keyboard/mouse input.

Suggested first run:
    pwsh -NoProfile -STA -File .\auto-reply.ps1 -DryRun
    pwsh -NoProfile -STA -File .\auto-reply.ps1

The target URL and recognizer window title are prompted for on first use.
Press Ctrl+C at any time.
#>

[CmdletBinding()]
param(
    [ValidateRange(1, 500)]
    [int]$StartNumber = 1,

    [ValidateRange(1, 500)]
    [int]$EndNumber = 50,

    [ValidateRange(20, 600)]
    [int]$IntervalSeconds = 60,

    [ValidateRange(1, 600)]
    [int]$FailedAttemptDelaySeconds = 60,

    [ValidateRange(1, 500)]
    [int]$MaxConsecutiveFailures = 50,

    [ValidateRange(5, 300)]
    [int]$RecognizerTimeoutSeconds = 120,

    [string]$TargetWindowTitleLike = '',
    [string]$RecognizerWindowTitleLike = '',
    [string]$RecognizerInputAutomationId = '',
    [string]$RecognizerSendAutomationId,
    [ValidateRange(0, 100)]
    [double]$RecognizerInputXPercent = 50,
    [ValidateRange(0, 100)]
    [double]$RecognizerInputYPercent = 88,
    [ValidateRange(200, 10000)]
    [int]$RecognizerSendDelayMilliseconds = 3000,
    [string]$TopicUrl,
    [string]$ConfigPath,
    [string]$CommentsPath,

    [string]$LogPath,
    [string]$ProgressPath,

    [switch]$NoArrangeWindows,
    [switch]$ResetProgress,
    [switch]$TestRecognizer,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:TargetWindowHandle = [IntPtr]::Zero

$programDirectory = Split-Path -Parent $PSCommandPath
if ((Split-Path -Leaf $programDirectory) -eq 'Program') {
    $baseDirectory = Split-Path -Parent $programDirectory
}
else {
    $baseDirectory = $programDirectory
}

if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $LogPath = Join-Path $baseDirectory 'Records\reply.log'
}
if ([string]::IsNullOrWhiteSpace($ProgressPath)) {
    $ProgressPath = Join-Path $baseDirectory 'Records\progress.json'
}

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $baseDirectory 'Config\config.json'
}
if (Test-Path -LiteralPath $ConfigPath) {
    $config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not $PSBoundParameters.ContainsKey('TopicUrl') -and
        $null -ne $config.PSObject.Properties['TopicUrl']) {
        $TopicUrl = [string]$config.TopicUrl
    }
    if (-not $PSBoundParameters.ContainsKey('StartNumber') -and
        $null -ne $config.PSObject.Properties['StartNumber']) {
        $StartNumber = [int]$config.StartNumber
    }
    if (-not $PSBoundParameters.ContainsKey('EndNumber') -and
        $null -ne $config.PSObject.Properties['EndNumber']) {
        $EndNumber = [int]$config.EndNumber
    }
    if (-not $PSBoundParameters.ContainsKey('IntervalSeconds') -and
        $null -ne $config.PSObject.Properties['IntervalSeconds']) {
        $IntervalSeconds = [int]$config.IntervalSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('FailedAttemptDelaySeconds') -and
        $null -ne $config.PSObject.Properties['FailedAttemptDelaySeconds']) {
        $FailedAttemptDelaySeconds = [int]$config.FailedAttemptDelaySeconds
    }
    if (-not $PSBoundParameters.ContainsKey('MaxConsecutiveFailures') -and
        $null -ne $config.PSObject.Properties['MaxConsecutiveFailures']) {
        $MaxConsecutiveFailures = [int]$config.MaxConsecutiveFailures
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerTimeoutSeconds') -and
        $null -ne $config.PSObject.Properties['RecognizerTimeoutSeconds']) {
        $RecognizerTimeoutSeconds = [int]$config.RecognizerTimeoutSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerWindowTitleLike') -and
        $null -ne $config.PSObject.Properties['RecognizerWindowTitleLike']) {
        $RecognizerWindowTitleLike = [string]$config.RecognizerWindowTitleLike
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerInputAutomationId') -and
        $null -ne $config.PSObject.Properties['RecognizerInputAutomationId']) {
        $RecognizerInputAutomationId = [string]$config.RecognizerInputAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerSendAutomationId') -and
        $null -ne $config.PSObject.Properties['RecognizerSendAutomationId']) {
        $RecognizerSendAutomationId = [string]$config.RecognizerSendAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerInputXPercent') -and
        $null -ne $config.PSObject.Properties['RecognizerInputXPercent']) {
        $RecognizerInputXPercent = [double]$config.RecognizerInputXPercent
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerInputYPercent') -and
        $null -ne $config.PSObject.Properties['RecognizerInputYPercent']) {
        $RecognizerInputYPercent = [double]$config.RecognizerInputYPercent
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerSendDelayMilliseconds') -and
        $null -ne $config.PSObject.Properties['RecognizerSendDelayMilliseconds']) {
        $RecognizerSendDelayMilliseconds = [int]$config.RecognizerSendDelayMilliseconds
    }
}

if (-not $DryRun) {
    if ([string]::IsNullOrWhiteSpace($TopicUrl)) {
        do {
            $TopicUrl = (Read-Host '请输入目标话题网址').Trim()
        } while ($TopicUrl -notmatch '^https?://')
    }

    if ([string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike)) {
        do {
            $RecognizerWindowTitleLike = (Read-Host '请输入识图 AI 窗口标题中的关键词').Trim()
        } while ([string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike))
        if ($RecognizerWindowTitleLike -notmatch '[\*\?]') {
            $RecognizerWindowTitleLike = "*$RecognizerWindowTitleLike*"
        }
    }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA) {
    throw '请用 STA 模式运行，例如：pwsh -STA -File .\auto-reply.ps1'
}

$replies = @()

if ([string]::IsNullOrWhiteSpace($CommentsPath)) {
    $CommentsPath = Join-Path $baseDirectory 'Config\comments.txt'
}
if (Test-Path -LiteralPath $CommentsPath) {
    $fileReplies = @(
        Get-Content -LiteralPath $CommentsPath -Encoding UTF8 |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_.Length -gt 0 -and -not $_.StartsWith('#') }
    )
    if ($fileReplies.Count -gt 0) {
        $replies = $fileReplies
    }
}

if ($ResetProgress -and (Test-Path -LiteralPath $ProgressPath)) {
    [System.IO.File]::Delete($ProgressPath)
}

if ($replies.Count -gt 0) {
    $hashSource = $TopicUrl + "`n" + ($replies -join "`n")
    $hashBytes = [System.Text.Encoding]::UTF8.GetBytes($hashSource)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $taskHash = -join (
            $sha256.ComputeHash($hashBytes) |
                ForEach-Object { $_.ToString('x2') }
        )
    }
    finally {
        $sha256.Dispose()
    }

    if (Test-Path -LiteralPath $ProgressPath) {
        try {
            $progress = Get-Content -LiteralPath $ProgressPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($progress.TaskHash -eq $taskHash -and
                $null -ne $progress.NextNumber) {
                $resumeNumber = [int]$progress.NextNumber
                if ($resumeNumber -ge 1 -and $resumeNumber -gt $StartNumber) {
                    $StartNumber = $resumeNumber
                }
            }
        }
        catch {
            Write-Warning '进度文件无效，将从配置的起始条数重新开始。'
        }
    }

    if ($StartNumber -gt $EndNumber) {
        Write-Host '配置范围内的评论已经全部发送完成。' -ForegroundColor Green
        return
    }
}

if ($replies.Count -lt 1) {
    if (-not $DryRun -and -not $TestRecognizer) {
        throw '评论内容为空，请编辑 comments.txt。'
    }
}
elseif ($StartNumber -lt 1 -or
        $StartNumber -gt $replies.Count -or
        $EndNumber -lt $StartNumber -or
        $EndNumber -gt $replies.Count) {
    throw "起止条数无效：StartNumber=$StartNumber，EndNumber=$EndNumber，评论总数为 $($replies.Count)。"
}

$invalidReplies = for ($i = 0; $i -lt $replies.Count; $i++) {
    if ($replies[$i].Length -lt 15 -or $replies[$i].Length -gt 25) {
        [pscustomobject]@{
            Number = $i + 1
            Length = $replies[$i].Length
            Text   = $replies[$i]
        }
    }
}

if ($invalidReplies) {
    $invalidReplies | Format-Table -AutoSize | Out-String | Write-Error
    throw '存在长度不在 15-25 字范围内的回复。'
}

if ($DryRun) {
    if ($replies.Count -eq 0) {
        '评论文件为空。正式运行前请编辑 comments.txt。'
    }
    else {
        for ($i = $StartNumber; $i -le $EndNumber; $i++) {
            '{0:D2}. [{1,2}] {2}' -f $i, $replies[$i - 1].Length, $replies[$i - 1]
        }
    }
    return
}

if (-not ('DesktopNative' -as [type])) {
    Add-Type @'
using System;
using System.Runtime.InteropServices;

public static class DesktopNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hWnd, int x, int y, int width, int height, bool repaint);

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT rectangle);

    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int x, int y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extraInfo);

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte virtualKey, byte scanCode, uint flags, UIntPtr extraInfo);

    public const uint LeftDown = 0x0002;
    public const uint LeftUp = 0x0004;
    public const uint KeyUp = 0x0002;

    public static void Click(int x, int y)
    {
        SetCursorPos(x, y);
        mouse_event(LeftDown, 0, 0, 0, UIntPtr.Zero);
        mouse_event(LeftUp, 0, 0, 0, UIntPtr.Zero);
    }

    public static void CtrlV()
    {
        keybd_event(0x11, 0, 0, UIntPtr.Zero);
        keybd_event(0x56, 0, 0, UIntPtr.Zero);
        keybd_event(0x56, 0, KeyUp, UIntPtr.Zero);
        keybd_event(0x11, 0, KeyUp, UIntPtr.Zero);
    }

    public static void CtrlA()
    {
        keybd_event(0x11, 0, 0, UIntPtr.Zero);
        keybd_event(0x41, 0, 0, UIntPtr.Zero);
        keybd_event(0x41, 0, KeyUp, UIntPtr.Zero);
        keybd_event(0x11, 0, KeyUp, UIntPtr.Zero);
    }

    public static void Backspace()
    {
        keybd_event(0x08, 0, 0, UIntPtr.Zero);
        keybd_event(0x08, 0, KeyUp, UIntPtr.Zero);
    }

    public static void PressEnter()
    {
        keybd_event(0x0D, 0, 0, UIntPtr.Zero);
        keybd_event(0x0D, 0, KeyUp, UIntPtr.Zero);
    }

    public static void TypeAscii(string text)
    {
        foreach (char character in text)
        {
            if (character >= 'a' && character <= 'z')
            {
                byte key = (byte)(0x41 + character - 'a');
                keybd_event(key, 0, 0, UIntPtr.Zero);
                keybd_event(key, 0, KeyUp, UIntPtr.Zero);
            }
            else if (character >= 'A' && character <= 'Z')
            {
                byte key = (byte)(0x41 + character - 'A');
                keybd_event(key, 0, 0, UIntPtr.Zero);
                keybd_event(key, 0, KeyUp, UIntPtr.Zero);
            }
            else if (character >= '0' && character <= '9')
            {
                byte key = (byte)(0x30 + character - '0');
                keybd_event(key, 0, 0, UIntPtr.Zero);
                keybd_event(key, 0, KeyUp, UIntPtr.Zero);
            }
        }
    }
}
'@
}

function Write-Log {
    param([string]$Message)

    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    $line
    Add-Content -LiteralPath $LogPath -Value $line -Encoding utf8
}

function Save-Progress {
    param([Parameter(Mandatory)][int]$NextNumber)

    $state = [pscustomobject]@{
        TaskHash   = $taskHash
        NextNumber = $NextNumber
        UpdatedAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    }
    $temporaryPath = "$ProgressPath.tmp"
    $state |
        ConvertTo-Json |
        Set-Content -LiteralPath $temporaryPath -Encoding UTF8
    Move-Item -LiteralPath $temporaryPath -Destination $ProgressPath -Force
}

function Get-WindowElement {
    param([Parameter(Mandatory)][string]$TitleLike)

    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Window
    )
    $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
        [System.Windows.Automation.TreeScope]::Children,
        $condition
    )

    foreach ($window in $windows) {
        try {
            if ($window.Current.Name -like $TitleLike -and
                $window.Current.ClassName -eq 'Chrome_WidgetWin_1') {
                return $window
            }
        }
        catch {
            # A tab/window may disappear while it is being enumerated.
        }
    }

    throw ('未找到标题匹配“{0}”的 Edge 窗口。请先打开页面并取消最小化。' -f $TitleLike)
}

function Get-RecognizerWindowElement {
    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Window
    )
    $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
        [System.Windows.Automation.TreeScope]::Children,
        $condition
    )

    foreach ($window in $windows) {
        try {
            if ($window.Current.Name -like $RecognizerWindowTitleLike -and
                -not $window.Current.IsOffscreen) {
                return $window
            }
        }
        catch {
        }
    }

    throw ('未找到识图 AI 窗口，标题应匹配：{0}' -f $RecognizerWindowTitleLike)
}

function Get-WindowAddress {
    param([Parameter(Mandatory)]$Window)

    $addressBar = Find-ById -Root $Window -AutomationId 'view_1021'
    if (-not $addressBar) {
        return ''
    }

    $valuePattern = $null
    if ($addressBar.TryGetCurrentPattern(
        [System.Windows.Automation.ValuePattern]::Pattern,
        [ref]$valuePattern
    )) {
        return $valuePattern.Current.Value.Trim()
    }

    return ''
}

function Get-TargetWindowElement {
    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Window
    )
    $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
        [System.Windows.Automation.TreeScope]::Children,
        $condition
    )

    if ($script:TargetWindowHandle -ne [IntPtr]::Zero) {
        foreach ($window in $windows) {
            try {
                if ([IntPtr]$window.Current.NativeWindowHandle -eq $script:TargetWindowHandle) {
                    return $window
                }
            }
            catch {
            }
        }
    }

    $fallback = $null
    foreach ($window in $windows) {
        try {
            if ($window.Current.ClassName -ne 'Chrome_WidgetWin_1') {
                continue
            }
            if ($window.Current.Name -like $RecognizerWindowTitleLike) {
                continue
            }

            if ($null -eq $fallback) {
                $fallback = $window
            }

            if ($window.Current.Name -like $TargetWindowTitleLike) {
                $fallback = $window
            }
        }
        catch {
            # Ignore windows that close while they are being checked.
        }
    }

    if ($fallback) {
        $script:TargetWindowHandle = [IntPtr]$fallback.Current.NativeWindowHandle
        return $fallback
    }

    throw '未找到可用的目标网页窗口。请先打开任意 Edge 网页。'
}

function Navigate-TargetTopic {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [string]$Url
    )

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return
    }

    $currentUrl = Get-WindowAddress -Window $TargetWindow
    if ($currentUrl -eq $Url) {
        return
    }

    Activate-Window -Window $TargetWindow
    $addressBar = Wait-ById -Root $TargetWindow -AutomationId 'view_1021'
    Click-Element -Element $addressBar
    [DesktopNative]::CtrlA()
    Set-ClipboardText $Url
    [DesktopNative]::CtrlV()
    [DesktopNative]::PressEnter()
    Start-Sleep -Seconds 4
}

function Activate-Window {
    param([Parameter(Mandatory)]$Window)

    $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
    [void][DesktopNative]::ShowWindow($hwnd, 9)
    [void][DesktopNative]::SetForegroundWindow($hwnd)
    Start-Sleep -Milliseconds 300
}

function Arrange-WorkflowWindows {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)]$RecognizerWindow
    )

    if ($NoArrangeWindows) {
        return
    }

    $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $leftWidth = [int]($area.Width / 2)
    $rightWidth = $area.Width - $leftWidth

    [void][DesktopNative]::ShowWindow(
        [IntPtr]$RecognizerWindow.Current.NativeWindowHandle,
        9
    )
    [void][DesktopNative]::ShowWindow(
        [IntPtr]$TargetWindow.Current.NativeWindowHandle,
        9
    )
    [void][DesktopNative]::MoveWindow(
        [IntPtr]$RecognizerWindow.Current.NativeWindowHandle,
        $area.Left,
        $area.Top,
        $leftWidth,
        $area.Height,
        $true
    )
    [void][DesktopNative]::MoveWindow(
        [IntPtr]$TargetWindow.Current.NativeWindowHandle,
        $area.Left + $leftWidth,
        $area.Top,
        $rightWidth,
        $area.Height,
        $true
    )
    Start-Sleep -Milliseconds 600
}

function Find-ById {
    param(
        [Parameter(Mandatory)]$Root,
        [Parameter(Mandatory)][string]$AutomationId
    )

    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::AutomationIdProperty,
        $AutomationId
    )
    $Root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
}

function Find-ByControlType {
    param(
        [Parameter(Mandatory)]$Root,
        [Parameter(Mandatory)]$ControlType
    )

    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        $ControlType
    )
    $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
}

function Wait-ById {
    param(
        [Parameter(Mandatory)]$Root,
        [Parameter(Mandatory)][string]$AutomationId,
        [int]$TimeoutSeconds = 8
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $element = Find-ById -Root $Root -AutomationId $AutomationId
        if ($element) {
            return $element
        }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)

    throw "等待页面元素 $AutomationId 超时。"
}

function Click-Element {
    param([Parameter(Mandatory)]$Element)

    $rectangle = $Element.Current.BoundingRectangle
    if ($rectangle.IsEmpty -or
        [double]::IsInfinity($rectangle.X) -or
        [double]::IsInfinity($rectangle.Y)) {
        throw ('元素“{0}”没有可点击区域。' -f $Element.Current.Name)
    }

    $x = [int]($rectangle.X + ($rectangle.Width / 2))
    $y = [int]($rectangle.Y + ($rectangle.Height / 2))
    [DesktopNative]::Click($x, $y)
    Start-Sleep -Milliseconds 180
}

function Set-ClipboardText {
    param([string]$Text)

    for ($retry = 1; $retry -le 5; $retry++) {
        try {
            [System.Windows.Forms.Clipboard]::SetText($Text)
            return
        }
        catch {
            if ($retry -eq 5) {
                throw
            }
            Start-Sleep -Milliseconds 300
        }
    }
}

function Set-ClipboardImage {
    param([Parameter(Mandatory)]$Image)

    for ($retry = 1; $retry -le 5; $retry++) {
        try {
            [System.Windows.Forms.Clipboard]::SetImage($Image)
            return
        }
        catch {
            if ($retry -eq 5) {
                throw
            }
            Start-Sleep -Milliseconds 300
        }
    }
}

function Save-CaptchaImage {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)]$CaptchaElement,
        [Parameter(Mandatory)][string]$Path
    )

    $rectangle = $CaptchaElement.Current.BoundingRectangle
    if ($rectangle.IsEmpty -or $rectangle.Width -lt 40 -or $rectangle.Height -lt 20) {
        throw '验证码图片区域无效。'
    }

    $margin = 5
    $sourceX = [int]$rectangle.X - $margin
    $sourceY = [int]$rectangle.Y - $margin
    $sourceW = [int]($rectangle.Width + 2 * $margin)
    $sourceH = [int]($rectangle.Height + 2 * $margin)
    $scale = 4

    $windowRectangle = New-Object DesktopNative+RECT
    $windowHandle = [IntPtr]$TargetWindow.Current.NativeWindowHandle
    if (-not [DesktopNative]::GetWindowRect($windowHandle, [ref]$windowRectangle)) {
        throw '无法读取 target page 窗口位置。'
    }

    $windowWidth = $windowRectangle.Right - $windowRectangle.Left
    $windowHeight = $windowRectangle.Bottom - $windowRectangle.Top
    if ($windowWidth -lt 100 -or $windowHeight -lt 100) {
        throw 'target page 窗口尺寸无效，请先取消最小化。'
    }

    $windowBitmap = [System.Drawing.Bitmap]::new($windowWidth, $windowHeight)
    $windowGraphics = [System.Drawing.Graphics]::FromImage($windowBitmap)
    $windowDc = $windowGraphics.GetHdc()
    try {
        if (-not [DesktopNative]::PrintWindow($windowHandle, $windowDc, 2)) {
            throw 'Edge 窗口绘制失败。'
        }
    }
    finally {
        $windowGraphics.ReleaseHdc($windowDc)
        $windowGraphics.Dispose()
    }

    $captchaX = $sourceX - $windowRectangle.Left
    $captchaY = $sourceY - $windowRectangle.Top
    if ($captchaX -lt 0 -or
        $captchaY -lt 0 -or
        ($captchaX + $sourceW) -gt $windowWidth -or
        ($captchaY + $sourceH) -gt $windowHeight) {
        $windowBitmap.Dispose()
        throw '验证码位置超出 target page 窗口范围。'
    }

    $sourceBitmap = [System.Drawing.Bitmap]::new($sourceW, $sourceH)
    $sourceGraphics = [System.Drawing.Graphics]::FromImage($sourceBitmap)
    try {
        $sourceGraphics.DrawImage(
            $windowBitmap,
            [System.Drawing.Rectangle]::new(0, 0, $sourceW, $sourceH),
            [System.Drawing.Rectangle]::new($captchaX, $captchaY, $sourceW, $sourceH),
            [System.Drawing.GraphicsUnit]::Pixel
        )
    }
    finally {
        $sourceGraphics.Dispose()
        $windowBitmap.Dispose()
    }

    try {
        $gray = New-Object 'int[,]' $sourceW, $sourceH
        for ($y = 0; $y -lt $sourceH; $y++) {
            for ($x = 0; $x -lt $sourceW; $x++) {
                $pixel = $sourceBitmap.GetPixel($x, $y)
                $gray[$x, $y] = [int](0.299 * $pixel.R + 0.587 * $pixel.G + 0.114 * $pixel.B)
            }
        }

        $cleaned = [System.Drawing.Bitmap]::new($sourceW, $sourceH)
        try {
            for ($y = 0; $y -lt $sourceH; $y++) {
                for ($x = 0; $x -lt $sourceW; $x++) {
                    $neighbors = New-Object 'int[]' 9
                    $index = 0
                    for ($dy = -1; $dy -le 1; $dy++) {
                        for ($dx = -1; $dx -le 1; $dx++) {
                            $sampleX = [Math]::Max(0, [Math]::Min($sourceW - 1, $x + $dx))
                            $sampleY = [Math]::Max(0, [Math]::Min($sourceH - 1, $y + $dy))
                            $neighbors[$index] = $gray[$sampleX, $sampleY]
                            $index++
                        }
                    }
                    [Array]::Sort($neighbors)
                    $value = if ($neighbors[4] -lt 145) { 0 } else { 255 }
                    $cleaned.SetPixel(
                        $x,
                        $y,
                        [System.Drawing.Color]::FromArgb($value, $value, $value)
                    )
                }
            }

            $borderedW = $sourceW + 12
            $borderedH = $sourceH + 12
            $bordered = [System.Drawing.Bitmap]::new($borderedW, $borderedH)
            $borderGraphics = [System.Drawing.Graphics]::FromImage($bordered)
            try {
                $borderGraphics.Clear([System.Drawing.Color]::White)
                $borderGraphics.DrawImage($cleaned, 6, 6, $sourceW, $sourceH)
            }
            finally {
                $borderGraphics.Dispose()
            }

            try {
                $scaled = [System.Drawing.Bitmap]::new($borderedW * $scale, $borderedH * $scale)
                $scaledGraphics = [System.Drawing.Graphics]::FromImage($scaled)
                try {
                    $scaledGraphics.Clear([System.Drawing.Color]::White)
                    $scaledGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $scaledGraphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                    $scaledGraphics.DrawImage(
                        $bordered,
                        [System.Drawing.Rectangle]::new(0, 0, $scaled.Width, $scaled.Height)
                    )
                    $scaled.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
                }
                finally {
                    $scaledGraphics.Dispose()
                    $scaled.Dispose()
                }
            }
            finally {
                $bordered.Dispose()
            }
        }
        finally {
            $cleaned.Dispose()
        }
    }
    finally {
        $sourceBitmap.Dispose()
    }

    $Path
}

function Scroll-ToForm {
    param([Parameter(Mandatory)]$TargetWindow)

    Activate-Window -Window $TargetWindow
    $document = Find-ByControlType -Root $TargetWindow -ControlType ([System.Windows.Automation.ControlType]::Document) |
        Select-Object -First 1
    if (-not $document) {
        throw '未找到 target page 页面文档。'
    }

    $scrollPattern = $null
    if ($document.TryGetCurrentPattern(
        [System.Windows.Automation.ScrollPattern]::Pattern,
        [ref]$scrollPattern
    )) {
        $scrollPattern.SetScrollPercent(-1, 100)
        Start-Sleep -Milliseconds 700
    }
}

function Focus-RecognizerInput {
    param([Parameter(Mandatory)]$RecognizerWindow)

    if (-not [string]::IsNullOrWhiteSpace($RecognizerInputAutomationId)) {
        $input = Wait-ById `
            -Root $RecognizerWindow `
            -AutomationId $RecognizerInputAutomationId
        Click-Element -Element $input
        return
    }

    $windowRectangle = $RecognizerWindow.Current.BoundingRectangle
    if ($windowRectangle.Width -lt 200 -or $windowRectangle.Height -lt 200) {
        throw '识图 AI 窗口尺寸无效，请先取消最小化。'
    }

    $editors = Find-ByControlType `
        -Root $RecognizerWindow `
        -ControlType ([System.Windows.Automation.ControlType]::Edit)
    $input = $editors |
        Where-Object {
            try {
                $rectangle = $_.Current.BoundingRectangle
                $_.Current.AutomationId -ne 'view_1021' -and
                -not $_.Current.IsOffscreen -and
                $_.Current.IsEnabled -and
                $_.Current.IsKeyboardFocusable -and
                $rectangle.Width -gt 180 -and
                $rectangle.Height -gt 15 -and
                $rectangle.Y -gt ($windowRectangle.Y + $windowRectangle.Height * 0.25)
            }
            catch {
                $false
            }
        } |
        Sort-Object {
            try {
                $rectangle = $_.Current.BoundingRectangle
                $rectangle.Width * $rectangle.Height
            }
            catch {
                0
            }
        } |
        Select-Object -Last 1

    if ($input) {
        Click-Element -Element $input
        return
    }

    $x = [int]($windowRectangle.X + $windowRectangle.Width * ($RecognizerInputXPercent / 100))
    $y = [int]($windowRectangle.Y + $windowRectangle.Height * ($RecognizerInputYPercent / 100))
    [DesktopNative]::Click($x, $y)
    Start-Sleep -Milliseconds 250
}

function Get-RecognizerCodeSnapshot {
    param([Parameter(Mandatory)]$RecognizerWindow)

    $root = Get-RecognizerWindowElement
    $textElements = Find-ByControlType -Root $root -ControlType ([System.Windows.Automation.ControlType]::Text)
    $ignoredTokens = @('CODE', 'THIS', 'THAT', 'WITH', 'FROM', 'IMAGE', 'TEXT')
    $rows = @(
        foreach ($element in $textElements) {
            try {
                $name = $element.Current.Name.Trim().ToUpperInvariant()
                if (-not $name) {
                    continue
                }
                $rectangle = $element.Current.BoundingRectangle
                $matches = [regex]::Matches(
                    $name,
                    '(?<![A-Z0-9])[A-Z0-9]{4}(?![A-Z0-9])'
                )
                foreach ($match in $matches) {
                    if ($ignoredTokens -contains $match.Value) {
                        continue
                    }
                    [pscustomobject]@{
                        Text = $match.Value
                        Y    = $rectangle.Y
                    }
                }
            }
            catch {
                # Ignore elements that disappear while recognizer is rendering.
            }
        }
    )

    $counts = @{}
    foreach ($row in $rows) {
        if ($counts.ContainsKey($row.Text)) {
            $counts[$row.Text]++
        }
        else {
            $counts[$row.Text] = 1
        }
    }

    [pscustomobject]@{
        Rows   = $rows
        Counts = $counts
    }
}

function Get-RecognizerCode {
    param(
        [Parameter(Mandatory)]$RecognizerWindow,
        [Parameter(Mandatory)]$BeforeCounts,
        [int]$TimeoutSeconds = 30
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 500
        $snapshot = Get-RecognizerCodeSnapshot -RecognizerWindow $RecognizerWindow
        $newResponses = @(
            $snapshot.Rows |
                Group-Object Text |
                ForEach-Object {
                    $oldCount = 0
                    if ($BeforeCounts.ContainsKey($_.Name)) {
                        $oldCount = [int]$BeforeCounts[$_.Name]
                    }
                    if ($_.Count -gt $oldCount) {
                        $_.Group | Sort-Object Y | Select-Object -Last 1
                    }
                }
        )

        $response = $newResponses | Sort-Object Y | Select-Object -Last 1
        if ($response) {
            return $response.Text
        }
    } while ((Get-Date) -lt $deadline)

    throw "等待识图 AI 返回四位验证码超时（$TimeoutSeconds 秒）。"
}

function Send-CaptchaToRecognizer {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)]$RecognizerWindow,
        [Parameter(Mandatory)][string]$ImagePath
    )

    $captcha = Wait-ById -Root $TargetWindow -AutomationId 'captcha_img_1'
    Save-CaptchaImage `
        -TargetWindow $TargetWindow `
        -CaptchaElement $captcha `
        -Path $ImagePath | Out-Null

    $beforeCodes = Get-RecognizerCodeSnapshot -RecognizerWindow $RecognizerWindow
    $image = [System.Drawing.Image]::FromFile($ImagePath)
    try {
        Set-ClipboardImage -Image $image
    }
    finally {
        $image.Dispose()
    }

    $recognizer = Get-RecognizerWindowElement
    Activate-Window -Window $recognizer
    Focus-RecognizerInput -RecognizerWindow $recognizer
    [DesktopNative]::CtrlV()
    Start-Sleep -Milliseconds $RecognizerSendDelayMilliseconds

    if (-not [string]::IsNullOrWhiteSpace($RecognizerSendAutomationId)) {
        $sendButton = Wait-ById `
            -Root $recognizer `
            -AutomationId $RecognizerSendAutomationId
        Click-Element -Element $sendButton
    }
    else {
        [DesktopNative]::PressEnter()
    }
    Get-RecognizerCode `
        -RecognizerWindow $recognizer `
        -BeforeCounts $beforeCodes.Counts `
        -TimeoutSeconds $RecognizerTimeoutSeconds
}

function Get-FormEditorPoint {
    param([Parameter(Mandatory)]$TargetWindow)

    $texts = Find-ByControlType -Root $TargetWindow -ControlType ([System.Windows.Automation.ControlType]::Text)
    $formTitle = $null
    foreach ($element in $texts) {
        try {
            if ($element.Current.Name -eq '发布回复') {
                $formTitle = $element
            }
        }
        catch {
        }
    }

    if (-not $formTitle) {
        throw '未找到“发布回复”表单。'
    }

    $rectangle = $formTitle.Current.BoundingRectangle
    [pscustomobject]@{
        X = [int]($rectangle.X + 500)
        Y = [int]($rectangle.Y + 260)
    }
}

function Set-FormContent {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text
    )

    $point = Get-FormEditorPoint -TargetWindow $TargetWindow
    [DesktopNative]::Click($point.X, $point.Y)
    [DesktopNative]::CtrlA()
    [DesktopNative]::Backspace()
    Set-ClipboardText $Text
    [DesktopNative]::CtrlV()
    Start-Sleep -Milliseconds 300
}

function Enter-CaptchaAndSubmit {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Code
    )

    $captchaInput = Wait-ById -Root $TargetWindow -AutomationId 'code_1'
    $submitButton = Wait-ById -Root $TargetWindow -AutomationId 'submit_1'

    Click-Element -Element $captchaInput
    [DesktopNative]::CtrlA()
    [DesktopNative]::TypeAscii($Code)
    Start-Sleep -Milliseconds 150
    Click-Element -Element $submitButton
}

function Test-ReplyVisible {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text
    )

    $texts = Find-ByControlType -Root $TargetWindow -ControlType ([System.Windows.Automation.ControlType]::Text)
    foreach ($element in $texts) {
        try {
            if ($element.Current.Name -eq $Text) {
                return $true
            }
        }
        catch {
        }
    }
    return $false
}

function Get-FormError {
    param([Parameter(Mandatory)]$TargetWindow)

    $errorElement = Find-ById -Root $TargetWindow -AutomationId 'error_1'
    if (-not $errorElement) {
        return ''
    }

    try {
        return $errorElement.Current.Name.Trim()
    }
    catch {
        return ''
    }
}

function Wait-NextMinute {
    param([Parameter(Mandatory)][datetime]$IterationStart)

    $nextAt = $IterationStart.AddSeconds($IntervalSeconds)
    $remaining = ($nextAt - (Get-Date)).TotalMilliseconds
    if ($remaining -gt 0) {
        Start-Sleep -Milliseconds ([int]$remaining)
    }
}

if ($TestRecognizer) {
    $targetWindow = Get-TargetWindowElement
    Navigate-TargetTopic -TargetWindow $targetWindow -Url $TopicUrl
    $recognizerWindow = Get-RecognizerWindowElement
    Arrange-WorkflowWindows `
        -TargetWindow $targetWindow `
        -RecognizerWindow $recognizerWindow
    Scroll-ToForm -TargetWindow $targetWindow

    $testImagePath = Join-Path $env:TEMP 'captcha-recognition-test.png'
    try {
        $code = Send-CaptchaToRecognizer `
            -TargetWindow $targetWindow `
            -RecognizerWindow $recognizerWindow `
            -ImagePath $testImagePath
        Write-Log "识图测试成功，返回结果：$code"
        Write-Host "识图测试成功，返回结果：$code" -ForegroundColor Green
    }
    finally {
        Remove-Item -LiteralPath $testImagePath -Force -ErrorAction SilentlyContinue
    }
    return
}

$currentClipboardText = $null
try {
    if ([System.Windows.Forms.Clipboard]::ContainsText()) {
        $currentClipboardText = [System.Windows.Forms.Clipboard]::GetText()
    }
}
catch {
    # Clipboard may temporarily be locked by another application.
}

Write-Log "开始执行：第 $StartNumber 条至第 $EndNumber 条，间隔 $IntervalSeconds 秒。"
Write-Log '请保持 target page 与识图 AI 窗口已登录并取消最小化。'

try {
    $targetWindow = Get-TargetWindowElement
    Navigate-TargetTopic -TargetWindow $targetWindow -Url $TopicUrl

    Arrange-WorkflowWindows `
        -TargetWindow (Get-TargetWindowElement) `
        -RecognizerWindow (Get-RecognizerWindowElement)

    $consecutiveFailures = 0

    for ($number = $StartNumber; $number -le $EndNumber; $number++) {
        $iterationStart = Get-Date
        $text = $replies[$number - 1]
        $success = $false
        $attempt = 0

        Write-Log ("第 {0:D2} 条开始：{1}" -f $number, $text)

        while (-not $success) {
            $attempt++
            $imagePath = Join-Path $env:TEMP ("captcha-{0:D2}-{1}.png" -f $number, $attempt)
            $failureMessage = $null
            try {
                $targetWindow = Get-TargetWindowElement
                $recognizerWindow = Get-RecognizerWindowElement
                Scroll-ToForm -TargetWindow $targetWindow
                Set-FormContent -TargetWindow $targetWindow -Text $text

                $code = Send-CaptchaToRecognizer `
                    -TargetWindow $targetWindow `
                    -RecognizerWindow $recognizerWindow `
                    -ImagePath $imagePath

                if ($code -notmatch '^[A-Z0-9]{4}$') {
                    throw "识图 AI 返回的验证码格式无效：$code"
                }

                Write-Log "第 $number 条第 $attempt 次：识图 AI 返回 $code，提交中。"
                Activate-Window -Window $targetWindow
                Enter-CaptchaAndSubmit -TargetWindow $targetWindow -Code $code
                Start-Sleep -Seconds 3

                $targetWindow = Get-TargetWindowElement
                $pageError = Get-FormError -TargetWindow $targetWindow
                $visible = Test-ReplyVisible -TargetWindow $targetWindow -Text $text

                if ($visible -and -not $pageError) {
                    $success = $true
                    $consecutiveFailures = 0
                    Write-Log "第 $number 条发布成功。"
                    Save-Progress -NextNumber ($number + 1)
                    break
                }

                $failureMessage = if ($pageError) {
                    $pageError
                }
                else {
                    '未检测到成功标记'
                }
            }
            catch {
                $failureMessage = $_.Exception.Message
            }
            finally {
                Remove-Item -LiteralPath $imagePath -Force -ErrorAction SilentlyContinue
            }

            if (-not $success) {
                $consecutiveFailures++
                Write-Log (
                    "第 {0} 条第 {1} 次失败（连续失败 {2} 次）：{3}" -f
                    $number,
                    $attempt,
                    $consecutiveFailures,
                    $failureMessage
                )

                if ($consecutiveFailures -ge $MaxConsecutiveFailures) {
                    throw "连续失败 $consecutiveFailures 次，已停止。请检查页面、识图 AI 登录状态或网络。"
                }

                Write-Log "发送失败，等待 $FailedAttemptDelaySeconds 秒后重试。"
                Start-Sleep -Seconds $FailedAttemptDelaySeconds
            }
        }

        if ($number -lt $EndNumber) {
            Wait-NextMinute -IterationStart (Get-Date)
        }
    }

    Write-Log "全部完成：已处理到第 $EndNumber 条。"
}
finally {
    if ($null -ne $currentClipboardText) {
        try {
            [System.Windows.Forms.Clipboard]::SetText($currentClipboardText)
        }
        catch {
        }
    }
}
