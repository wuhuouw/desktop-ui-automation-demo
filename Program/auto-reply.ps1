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

    [int]$IntervalMinSeconds = 0,

    [int]$IntervalMaxSeconds = 0,

    [ValidateRange(1, 600)]
    [int]$FailedAttemptDelaySeconds = 60,

    [int]$FailedDelayMinSeconds = 0,

    [int]$FailedDelayMaxSeconds = 0,

    [ValidateRange(1, 500)]
    [int]$MaxConsecutiveFailures = 50,

    [int]$RandomSeed = -1,

    [ValidateRange(0, 100)]
    [int]$SimulatedClickMissPercent = 0,

    [bool]$EnableIdleMouseMove = $true,

    [int]$IdleMouseMoveMinSeconds = 2,

    [int]$IdleMouseMoveMaxSeconds = 8,

    [ValidateRange(0, 200)]
    [int]$IdleMouseMoveMarginPixels = 20,

    [bool]$EnableIdleScroll = $true,

    [int]$IdleScrollMinEvents = 1,

    [int]$IdleScrollMaxEvents = 5,

    [int]$IdleScrollMinNotches = 1,

    [int]$IdleScrollMaxNotches = 4,

    [int]$IdleScrollMaxDurationSeconds = 6,

    [int]$IdleScrollMinIntervalMilliseconds = 350,

    [int]$IdleScrollMaxIntervalMilliseconds = 1200,

    [ValidateRange(5, 300)]
    [int]$RecognizerTimeoutSeconds = 120,

    [string]$TargetWindowTitleLike = '',
    [string]$BrowserWindowClassName = 'Chrome_WidgetWin_1',
    [string]$AddressBarAutomationId = 'view_1021',
    [string]$CaptchaImageAutomationId = 'captcha_img_1',
    [string]$CaptchaInputAutomationId = 'code_1',
    [string]$SubmitButtonAutomationId = 'submit_1',
    [string]$FormErrorAutomationId = 'error_1',
    [string]$FormTitleText = '发布回复',
    [int]$FormEditorOffsetX = 500,
    [int]$FormEditorOffsetY = 260,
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
    [switch]$AssumeLastSubmissionSucceeded,
    [switch]$AssumeLastSubmissionFailed,
    [switch]$TestRecognizer,
    [switch]$TestFailureInjection,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:TargetWindowHandle = [IntPtr]::Zero
$script:RunId = Get-Date -Format 'yyyyMMdd-HHmmss'

if ($AssumeLastSubmissionSucceeded -and $AssumeLastSubmissionFailed) {
    throw '不能同时指定 AssumeLastSubmissionSucceeded 和 AssumeLastSubmissionFailed。'
}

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
    if (-not $PSBoundParameters.ContainsKey('IntervalMinSeconds') -and
        $null -ne $config.PSObject.Properties['IntervalMinSeconds']) {
        $IntervalMinSeconds = [int]$config.IntervalMinSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('IntervalMaxSeconds') -and
        $null -ne $config.PSObject.Properties['IntervalMaxSeconds']) {
        $IntervalMaxSeconds = [int]$config.IntervalMaxSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('FailedAttemptDelaySeconds') -and
        $null -ne $config.PSObject.Properties['FailedAttemptDelaySeconds']) {
        $FailedAttemptDelaySeconds = [int]$config.FailedAttemptDelaySeconds
    }
    if (-not $PSBoundParameters.ContainsKey('FailedDelayMinSeconds') -and
        $null -ne $config.PSObject.Properties['FailedDelayMinSeconds']) {
        $FailedDelayMinSeconds = [int]$config.FailedDelayMinSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('FailedDelayMaxSeconds') -and
        $null -ne $config.PSObject.Properties['FailedDelayMaxSeconds']) {
        $FailedDelayMaxSeconds = [int]$config.FailedDelayMaxSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('MaxConsecutiveFailures') -and
        $null -ne $config.PSObject.Properties['MaxConsecutiveFailures']) {
        $MaxConsecutiveFailures = [int]$config.MaxConsecutiveFailures
    }
    if (-not $PSBoundParameters.ContainsKey('RandomSeed') -and
        $null -ne $config.PSObject.Properties['RandomSeed']) {
        $RandomSeed = [int]$config.RandomSeed
    }
    if (-not $PSBoundParameters.ContainsKey('SimulatedClickMissPercent') -and
        $null -ne $config.PSObject.Properties['SimulatedClickMissPercent']) {
        $SimulatedClickMissPercent = [int]$config.SimulatedClickMissPercent
    }
    if (-not $PSBoundParameters.ContainsKey('EnableIdleMouseMove') -and
        $null -ne $config.PSObject.Properties['EnableIdleMouseMove']) {
        $EnableIdleMouseMove = [bool]$config.EnableIdleMouseMove
    }
    if (-not $PSBoundParameters.ContainsKey('IdleMouseMoveMinSeconds') -and
        $null -ne $config.PSObject.Properties['IdleMouseMoveMinSeconds']) {
        $IdleMouseMoveMinSeconds = [int]$config.IdleMouseMoveMinSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('IdleMouseMoveMaxSeconds') -and
        $null -ne $config.PSObject.Properties['IdleMouseMoveMaxSeconds']) {
        $IdleMouseMoveMaxSeconds = [int]$config.IdleMouseMoveMaxSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('IdleMouseMoveMarginPixels') -and
        $null -ne $config.PSObject.Properties['IdleMouseMoveMarginPixels']) {
        $IdleMouseMoveMarginPixels = [int]$config.IdleMouseMoveMarginPixels
    }
    if (-not $PSBoundParameters.ContainsKey('EnableIdleScroll') -and
        $null -ne $config.PSObject.Properties['EnableIdleScroll']) {
        $EnableIdleScroll = [bool]$config.EnableIdleScroll
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMinEvents') -and
        $null -ne $config.PSObject.Properties['IdleScrollMinEvents']) {
        $IdleScrollMinEvents = [int]$config.IdleScrollMinEvents
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMaxEvents') -and
        $null -ne $config.PSObject.Properties['IdleScrollMaxEvents']) {
        $IdleScrollMaxEvents = [int]$config.IdleScrollMaxEvents
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMinNotches') -and
        $null -ne $config.PSObject.Properties['IdleScrollMinNotches']) {
        $IdleScrollMinNotches = [int]$config.IdleScrollMinNotches
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMaxNotches') -and
        $null -ne $config.PSObject.Properties['IdleScrollMaxNotches']) {
        $IdleScrollMaxNotches = [int]$config.IdleScrollMaxNotches
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMaxDurationSeconds') -and
        $null -ne $config.PSObject.Properties['IdleScrollMaxDurationSeconds']) {
        $IdleScrollMaxDurationSeconds = [int]$config.IdleScrollMaxDurationSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMinIntervalMilliseconds') -and
        $null -ne $config.PSObject.Properties['IdleScrollMinIntervalMilliseconds']) {
        $IdleScrollMinIntervalMilliseconds = [int]$config.IdleScrollMinIntervalMilliseconds
    }
    if (-not $PSBoundParameters.ContainsKey('IdleScrollMaxIntervalMilliseconds') -and
        $null -ne $config.PSObject.Properties['IdleScrollMaxIntervalMilliseconds']) {
        $IdleScrollMaxIntervalMilliseconds = [int]$config.IdleScrollMaxIntervalMilliseconds
    }
    if (-not $PSBoundParameters.ContainsKey('RecognizerTimeoutSeconds') -and
        $null -ne $config.PSObject.Properties['RecognizerTimeoutSeconds']) {
        $RecognizerTimeoutSeconds = [int]$config.RecognizerTimeoutSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('TargetWindowTitleLike') -and
        $null -ne $config.PSObject.Properties['TargetWindowTitleLike']) {
        $TargetWindowTitleLike = [string]$config.TargetWindowTitleLike
    }
    if (-not $PSBoundParameters.ContainsKey('BrowserWindowClassName') -and
        $null -ne $config.PSObject.Properties['BrowserWindowClassName']) {
        $BrowserWindowClassName = [string]$config.BrowserWindowClassName
    }
    if (-not $PSBoundParameters.ContainsKey('AddressBarAutomationId') -and
        $null -ne $config.PSObject.Properties['AddressBarAutomationId']) {
        $AddressBarAutomationId = [string]$config.AddressBarAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('CaptchaImageAutomationId') -and
        $null -ne $config.PSObject.Properties['CaptchaImageAutomationId']) {
        $CaptchaImageAutomationId = [string]$config.CaptchaImageAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('CaptchaInputAutomationId') -and
        $null -ne $config.PSObject.Properties['CaptchaInputAutomationId']) {
        $CaptchaInputAutomationId = [string]$config.CaptchaInputAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('SubmitButtonAutomationId') -and
        $null -ne $config.PSObject.Properties['SubmitButtonAutomationId']) {
        $SubmitButtonAutomationId = [string]$config.SubmitButtonAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('FormErrorAutomationId') -and
        $null -ne $config.PSObject.Properties['FormErrorAutomationId']) {
        $FormErrorAutomationId = [string]$config.FormErrorAutomationId
    }
    if (-not $PSBoundParameters.ContainsKey('FormTitleText') -and
        $null -ne $config.PSObject.Properties['FormTitleText']) {
        $FormTitleText = [string]$config.FormTitleText
    }
    if (-not $PSBoundParameters.ContainsKey('FormEditorOffsetX') -and
        $null -ne $config.PSObject.Properties['FormEditorOffsetX']) {
        $FormEditorOffsetX = [int]$config.FormEditorOffsetX
    }
    if (-not $PSBoundParameters.ContainsKey('FormEditorOffsetY') -and
        $null -ne $config.PSObject.Properties['FormEditorOffsetY']) {
        $FormEditorOffsetY = [int]$config.FormEditorOffsetY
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

if (($IntervalMinSeconds -eq 0) -ne ($IntervalMaxSeconds -eq 0)) {
    throw '成功间隔配置不完整：IntervalMinSeconds 和 IntervalMaxSeconds 必须同时配置。'
}
if (($FailedDelayMinSeconds -eq 0) -ne ($FailedDelayMaxSeconds -eq 0)) {
    throw '失败间隔配置不完整：FailedDelayMinSeconds 和 FailedDelayMaxSeconds 必须同时配置。'
}
if ($IntervalMinSeconds -eq 0 -and $IntervalMaxSeconds -eq 0) {
    $IntervalMinSeconds = $IntervalSeconds
    $IntervalMaxSeconds = $IntervalSeconds
}
if ($FailedDelayMinSeconds -eq 0 -and $FailedDelayMaxSeconds -eq 0) {
    $FailedDelayMinSeconds = $FailedAttemptDelaySeconds
    $FailedDelayMaxSeconds = $FailedAttemptDelaySeconds
}
if ($IntervalMinSeconds -lt 20 -or
    $IntervalMaxSeconds -gt 600 -or
    $IntervalMinSeconds -gt $IntervalMaxSeconds) {
    throw '成功随机间隔无效：应满足 20 <= 最小值 <= 最大值 <= 600。'
}
if ($FailedDelayMinSeconds -lt 1 -or
    $FailedDelayMaxSeconds -gt 600 -or
    $FailedDelayMinSeconds -gt $FailedDelayMaxSeconds) {
    throw '失败随机间隔无效：应满足 1 <= 最小值 <= 最大值 <= 600。'
}
if ($IdleMouseMoveMinSeconds -lt 1 -or
    $IdleMouseMoveMaxSeconds -gt 60 -or
    $IdleMouseMoveMinSeconds -gt $IdleMouseMoveMaxSeconds) {
    throw '光标移动时长无效：应满足 1 <= 最小值 <= 最大值 <= 60。'
}
if ($IdleMouseMoveMarginPixels -lt 0 -or $IdleMouseMoveMarginPixels -gt 200) {
    throw '光标移动边距无效：应满足 0 <= IdleMouseMoveMarginPixels <= 200。'
}
if ($IdleScrollMinEvents -lt 1 -or
    $IdleScrollMaxEvents -gt 20 -or
    $IdleScrollMinEvents -gt $IdleScrollMaxEvents) {
    throw '滚轮事件次数无效：应满足 1 <= 最小值 <= 最大值 <= 20。'
}
if ($IdleScrollMinNotches -lt 1 -or
    $IdleScrollMaxNotches -gt 10 -or
    $IdleScrollMinNotches -gt $IdleScrollMaxNotches) {
    throw '滚轮格数无效：应满足 1 <= 最小值 <= 最大值 <= 10。'
}
if ($IdleScrollMaxDurationSeconds -lt 1 -or $IdleScrollMaxDurationSeconds -gt 30) {
    throw '滚轮持续时长无效：应满足 1 <= IdleScrollMaxDurationSeconds <= 30。'
}
if ($IdleScrollMinIntervalMilliseconds -lt 100 -or
    $IdleScrollMaxIntervalMilliseconds -gt 5000 -or
    $IdleScrollMinIntervalMilliseconds -gt $IdleScrollMaxIntervalMilliseconds) {
    throw '滚轮间隔无效：应满足 100 <= 最小值 <= 最大值 <= 5000。'
}
if ($RandomSeed -ge 0) {
    $script:RandomGenerator = [System.Random]::new($RandomSeed)
}
else {
    $script:RandomGenerator = [System.Random]::new()
}

if (-not $DryRun -and -not $TestFailureInjection) {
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

if (-not [string]::IsNullOrWhiteSpace($TargetWindowTitleLike) -and
    $TargetWindowTitleLike -notmatch '[\*\?]') {
    $TargetWindowTitleLike = "*$TargetWindowTitleLike*"
}
if (-not [string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike) -and
    $RecognizerWindowTitleLike -notmatch '[\*\?]') {
    $RecognizerWindowTitleLike = "*$RecognizerWindowTitleLike*"
}
if ($SimulatedClickMissPercent -gt 0 -and -not $TestFailureInjection) {
    Write-Warning 'SimulatedClickMissPercent 仅用于“测试点击失败重试.cmd”，本次正式流程不会注入模拟点击失败。'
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
    $uncertainResolutionUsed = $false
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
        $progress = $null
        $progressReadError = $null
        try {
            $progress = Get-Content -LiteralPath $ProgressPath -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        catch {
            $progressReadError = $_.Exception.Message
        }

        if ($progressReadError) {
            Write-Warning '进度文件无效，将从配置的起始条数重新开始。'
        }
        elseif ($progress.TaskHash -eq $taskHash -and
            $null -ne $progress.NextNumber) {
            $resumeNumber = [int]$progress.NextNumber
            $resumeStatus = if ($null -ne $progress.PSObject.Properties['Status']) {
                [string]$progress.Status
            }
            else {
                ''
            }
            $currentNumber = if ($null -ne $progress.PSObject.Properties['CurrentNumber']) {
                [int]$progress.CurrentNumber
            }
            else {
                0
            }

            if ($resumeStatus -in @('Submitting', 'Uncertain')) {
                if ($AssumeLastSubmissionSucceeded -and $currentNumber -gt 0) {
                    $uncertainResolutionUsed = $true
                    $resumeNumber = $currentNumber + 1
                    Write-Host (
                        '已按人工确认结果处理：第 {0} 条视为发布成功。' -f
                        $currentNumber
                    ) -ForegroundColor Yellow
                }
                elseif ($AssumeLastSubmissionFailed -and $currentNumber -gt 0) {
                    $uncertainResolutionUsed = $true
                    $resumeNumber = $currentNumber
                    Write-Host (
                        '已按人工确认结果处理：第 {0} 条视为未发布，将重新发送。' -f
                        $currentNumber
                    ) -ForegroundColor Yellow
                }
                else {
                    $uncertainMessage = (
                        '上次在提交第 {0} 条后中断，发布结果不确定。请先检查页面，然后使用以下参数之一重新运行：' -f
                        $currentNumber
                    ) + "`n" +
                    '  -AssumeLastSubmissionSucceeded  确认已发布，从下一条继续' + "`n" +
                    '  -AssumeLastSubmissionFailed     确认未发布，重新发送上一条'
                    throw $uncertainMessage
                }
            }

            if ($resumeNumber -ge 1 -and $resumeNumber -gt $StartNumber) {
                $StartNumber = $resumeNumber
            }
        }
    }

    if (($AssumeLastSubmissionSucceeded -or $AssumeLastSubmissionFailed) -and
        -not $uncertainResolutionUsed) {
        throw '当前没有与配置任务匹配的待确认提交记录，未开始发送。'
    }

    if ($StartNumber -gt $EndNumber) {
        Write-Host '配置范围内的评论已经全部发送完成。' -ForegroundColor Green
        return
    }
}

if ($replies.Count -lt 1) {
    if (-not $DryRun -and -not $TestRecognizer -and -not $TestFailureInjection) {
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

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT
    {
        public int X;
        public int Y;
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
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int x, int y);

    [DllImport("user32.dll")]
    public static extern bool GetCursorPos(out POINT point);

    [DllImport("user32.dll")]
    public static extern short GetAsyncKeyState(int virtualKey);

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extraInfo);

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte virtualKey, byte scanCode, uint flags, UIntPtr extraInfo);

    public const uint LeftDown = 0x0002;
    public const uint LeftUp = 0x0004;
    public const uint Wheel = 0x0800;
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

    public static void MouseWheel(int delta)
    {
        mouse_event(Wheel, 0, 0, unchecked((uint)delta), UIntPtr.Zero);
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

    $line = '{0}  [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $script:RunId, $Message
    $line
    Add-Content -LiteralPath $LogPath -Value $line -Encoding utf8
}

function Save-Progress {
    param(
        [Parameter(Mandatory)][int]$NextNumber,
        [ValidateSet(
            'Processing',
            'Submitting',
            'RetryableFailure',
            'Success',
            'Uncertain'
        )]
        [string]$Status = 'Processing',
        [int]$CurrentNumber = 0,
        [int]$Attempt = 0
    )

    $state = [pscustomobject]@{
        TaskHash   = $taskHash
        NextNumber = $NextNumber
        Status     = $Status
        CurrentNumber = $CurrentNumber
        Attempt    = $Attempt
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
                $window.Current.ClassName -eq $BrowserWindowClassName) {
                return $window
            }
        }
        catch {
            # A tab/window may disappear while it is being enumerated.
        }
    }

    throw ('未找到标题匹配“{0}”的浏览器窗口。请先打开页面并取消最小化。' -f $TitleLike)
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

    $addressBar = Find-ById -Root $Window -AutomationId $AddressBarAutomationId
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
            if ($window.Current.ClassName -ne $BrowserWindowClassName) {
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

    throw '未找到可用的目标网页窗口。请先打开任意浏览器网页。'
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
    $addressBar = Wait-ById -Root $TargetWindow -AutomationId $AddressBarAutomationId
    Click-Element -Element $addressBar -Window $TargetWindow
    [DesktopNative]::CtrlA()
    Set-ClipboardText $Url
    [DesktopNative]::CtrlV()
    [DesktopNative]::PressEnter()
    Start-Sleep -Seconds 4
}

function Activate-Window {
    param([Parameter(Mandatory)]$Window)

    $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
    if ($hwnd -eq [IntPtr]::Zero -or -not [DesktopNative]::IsWindow($hwnd)) {
        throw '目标窗口已关闭或窗口句柄无效。'
    }

    [void][DesktopNative]::ShowWindow($hwnd, 9)
    [void][DesktopNative]::SetForegroundWindow($hwnd)

    for ($attempt = 1; $attempt -le 5; $attempt++) {
        Start-Sleep -Milliseconds 120
        if ([DesktopNative]::GetForegroundWindow() -eq $hwnd) {
            return
        }
        [void][DesktopNative]::SetForegroundWindow($hwnd)
    }

    throw '目标窗口未能切换到前台，已取消本次点击。'
}

function Assert-PointInsideWindow {
    param(
        [Parameter(Mandatory)]$Window,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y
    )

    $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
    if ($hwnd -eq [IntPtr]::Zero -or -not [DesktopNative]::IsWindow($hwnd)) {
        throw '目标窗口已关闭或窗口句柄无效。'
    }

    $rectangle = New-Object DesktopNative+RECT
    if (-not [DesktopNative]::GetWindowRect($hwnd, [ref]$rectangle)) {
        throw '无法读取目标窗口位置。'
    }

    if ($X -le $rectangle.Left -or
        $X -ge $rectangle.Right -or
        $Y -le $rectangle.Top -or
        $Y -ge $rectangle.Bottom) {
        throw "点击坐标 ($X, $Y) 超出目标窗口范围，已取消点击。"
    }
}

function Test-PointInsideWindowHandle {
    param(
        [Parameter(Mandatory)][IntPtr]$WindowHandle,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y
    )

    if (-not [DesktopNative]::IsWindow($WindowHandle)) {
        return $false
    }

    $rectangle = New-Object DesktopNative+RECT
    if (-not [DesktopNative]::GetWindowRect($WindowHandle, [ref]$rectangle)) {
        return $false
    }

    return (
        $X -gt $rectangle.Left -and
        $X -lt $rectangle.Right -and
        $Y -gt $rectangle.Top -and
        $Y -lt $rectangle.Bottom
    )
}

function Click-Safely {
    param(
        [Parameter(Mandatory)]$Window,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y,
        [string]$Operation = '页面控件'
    )

    Activate-Window -Window $Window
    Assert-PointInsideWindow -Window $Window -X $X -Y $Y
    [DesktopNative]::Click($X, $Y)
    Start-Sleep -Milliseconds 180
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
    param(
        [Parameter(Mandatory)]$Element,
        [Parameter(Mandatory)]$Window
    )

    $rectangle = $Element.Current.BoundingRectangle
    if ($rectangle.IsEmpty -or
        [double]::IsInfinity($rectangle.X) -or
        [double]::IsInfinity($rectangle.Y)) {
        throw ('元素“{0}”没有可点击区域。' -f $Element.Current.Name)
    }

    $x = [int]($rectangle.X + ($rectangle.Width / 2))
    $y = [int]($rectangle.Y + ($rectangle.Height / 2))
    Click-Safely `
        -Window $Window `
        -X $x `
        -Y $y `
        -Operation ('元素“{0}”' -f $Element.Current.Name)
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
            throw '目标窗口绘制失败。'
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
        Click-Element -Element $input -Window $RecognizerWindow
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
                $_.Current.AutomationId -ne $AddressBarAutomationId -and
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
        Click-Element -Element $input -Window $RecognizerWindow
        return
    }

    $x = [int]($windowRectangle.X + $windowRectangle.Width * ($RecognizerInputXPercent / 100))
    $y = [int]($windowRectangle.Y + $windowRectangle.Height * ($RecognizerInputYPercent / 100))
    Click-Safely `
        -Window $RecognizerWindow `
        -X $x `
        -Y $y `
        -Operation '识图输入框备用点击位置'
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

    $captcha = Wait-ById -Root $TargetWindow -AutomationId $CaptchaImageAutomationId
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
        Click-Element -Element $sendButton -Window $recognizer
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
            if ($element.Current.Name -eq $FormTitleText) {
                $formTitle = $element
            }
        }
        catch {
        }
    }

    if (-not $formTitle) {
        throw ('未找到“{0}”表单。' -f $FormTitleText)
    }

    $rectangle = $formTitle.Current.BoundingRectangle
    [pscustomobject]@{
        X = [int]($rectangle.X + $FormEditorOffsetX)
        Y = [int]($rectangle.Y + $FormEditorOffsetY)
    }
}

function Set-FormContent {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text
    )

    $point = Get-FormEditorPoint -TargetWindow $TargetWindow
    Click-Safely `
        -Window $TargetWindow `
        -X $point.X `
        -Y $point.Y `
        -Operation '回复编辑区'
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

    $captchaInput = Wait-ById -Root $TargetWindow -AutomationId $CaptchaInputAutomationId
    $submitButton = Wait-ById -Root $TargetWindow -AutomationId $SubmitButtonAutomationId

    Click-Element -Element $captchaInput -Window $TargetWindow
    [DesktopNative]::CtrlA()
    [DesktopNative]::TypeAscii($Code)
    Start-Sleep -Milliseconds 150
    Click-Element -Element $submitButton -Window $TargetWindow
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

    $errorElement = Find-ById -Root $TargetWindow -AutomationId $FormErrorAutomationId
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

function Wait-ReplyOutcome {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text,
        [int]$TimeoutSeconds = 10
    )

    # Allow the page to finish its submit request before reading stale errors.
    Start-Sleep -Milliseconds 1500
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $lastError = ''

    do {
        $lastError = Get-FormError -TargetWindow $TargetWindow
        $visible = Test-ReplyVisible -TargetWindow $TargetWindow -Text $Text

        if ($visible -and -not $lastError) {
            return [pscustomobject]@{
                Status = 'Success'
                Error  = ''
            }
        }
        if ($lastError) {
            return [pscustomobject]@{
                Status = 'Failed'
                Error  = $lastError
            }
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)

    [pscustomobject]@{
        Status = 'Uncertain'
        Error  = '提交后未在限定时间内检测到评论，也未读取到错误提示'
    }
}

function Get-RandomDelaySeconds {
    param(
        [Parameter(Mandatory)][int]$Minimum,
        [Parameter(Mandatory)][int]$Maximum
    )

    if ($Minimum -gt $Maximum) {
        throw "随机间隔配置无效：$Minimum 大于 $Maximum。"
    }

    return $script:RandomGenerator.Next($Minimum, $Maximum + 1)
}

function Get-IdleMouseMoveBounds {
    param([Parameter(Mandatory)]$TargetWindow)

    $hwnd = [IntPtr]$TargetWindow.Current.NativeWindowHandle
    $windowRectangle = New-Object DesktopNative+RECT
    if ($hwnd -eq [IntPtr]::Zero -or
        -not [DesktopNative]::IsWindow($hwnd) -or
        -not [DesktopNative]::GetWindowRect($hwnd, [ref]$windowRectangle)) {
        throw '无法读取目标网页窗口范围，已取消光标移动。'
    }

    $left = $windowRectangle.Left
    $top = $windowRectangle.Top
    $right = $windowRectangle.Right
    $bottom = $windowRectangle.Bottom

    $documents = @(
        Find-ByControlType `
            -Root $TargetWindow `
            -ControlType ([System.Windows.Automation.ControlType]::Document)
    )
    $bestDocument = $null
    $bestArea = 0
    foreach ($document in $documents) {
        try {
            $rectangle = $document.Current.BoundingRectangle
            if ($rectangle.IsEmpty -or
                [double]::IsInfinity($rectangle.X) -or
                [double]::IsInfinity($rectangle.Y) -or
                $rectangle.Width -lt 80 -or
                $rectangle.Height -lt 80) {
                continue
            }

            $area = $rectangle.Width * $rectangle.Height
            if ($area -gt $bestArea) {
                $bestDocument = $rectangle
                $bestArea = $area
            }
        }
        catch {
        }
    }

    if ($null -ne $bestDocument) {
        $left = [Math]::Max($left, [int][Math]::Ceiling($bestDocument.Left))
        $top = [Math]::Max($top, [int][Math]::Ceiling($bestDocument.Top))
        $right = [Math]::Min($right, [int][Math]::Floor($bestDocument.Right))
        $bottom = [Math]::Min($bottom, [int][Math]::Floor($bestDocument.Bottom))
    }

    $left += $IdleMouseMoveMarginPixels
    $top += $IdleMouseMoveMarginPixels
    $right -= $IdleMouseMoveMarginPixels
    $bottom -= $IdleMouseMoveMarginPixels

    if (($right - $left) -lt 80 -or ($bottom - $top) -lt 80) {
        throw '目标网页可用区域过小，已取消光标移动。'
    }

    [pscustomobject]@{
        Left   = $left
        Top    = $top
        Right  = $right
        Bottom = $bottom
    }
}

function Test-IdleMouseMoveInterrupted {
    foreach ($virtualKey in @(1, 2, 4, 27)) {
        if (([int][DesktopNative]::GetAsyncKeyState($virtualKey) -band 0x8000) -ne 0) {
            return $true
        }
    }
    return $false
}

function Invoke-IdleMouseMove {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][int]$DurationSeconds
    )

    $bounds = Get-IdleMouseMoveBounds -TargetWindow $TargetWindow
    $originalPoint = New-Object DesktopNative+POINT
    if (-not [DesktopNative]::GetCursorPos([ref]$originalPoint)) {
        throw '无法读取当前光标位置，已取消光标移动。'
    }

    $startedAt = [System.Diagnostics.Stopwatch]::StartNew()
    $currentX = $originalPoint.X
    $currentY = $originalPoint.Y
    $interrupted = $false
    $targetWindowHandle = [IntPtr]$TargetWindow.Current.NativeWindowHandle

    try {
        $waypointCount = $script:RandomGenerator.Next(4, 9)
        for ($waypointIndex = 1; $waypointIndex -le $waypointCount; $waypointIndex++) {
            $targetX = $script:RandomGenerator.Next($bounds.Left, $bounds.Right + 1)
            $targetY = $script:RandomGenerator.Next($bounds.Top, $bounds.Bottom + 1)
            $segmentMilliseconds = [Math]::Max(
                120,
                [int](($DurationSeconds * 1000) / $waypointCount)
            )
            $steps = [Math]::Max(8, [int]($segmentMilliseconds / 30))

            for ($step = 1; $step -le $steps; $step++) {
                if (Test-IdleMouseMoveInterrupted) {
                    $interrupted = $true
                    break
                }

                $progress = $step / $steps
                $eased = (1 - [Math]::Cos([Math]::PI * $progress)) / 2
                $x = [int]($currentX + ($targetX - $currentX) * $eased)
                $y = [int]($currentY + ($targetY - $currentY) * $eased)
                if ([DesktopNative]::GetForegroundWindow() -ne $targetWindowHandle -or
                    -not (Test-PointInsideWindowHandle `
                        -WindowHandle $targetWindowHandle `
                        -X $x `
                        -Y $y)) {
                    $interrupted = $true
                    break
                }
                if (-not [DesktopNative]::SetCursorPos($x, $y)) {
                    throw '光标位置更新失败，已停止光标移动。'
                }
                Start-Sleep -Milliseconds 30
            }

            $currentX = $targetX
            $currentY = $targetY
            if ($interrupted) {
                break
            }
        }
    }
    finally {
        [void][DesktopNative]::SetCursorPos($originalPoint.X, $originalPoint.Y)
        $startedAt.Stop()
    }

    [pscustomobject]@{
        ElapsedSeconds = [Math]::Max(0, [int][Math]::Ceiling($startedAt.Elapsed.TotalSeconds))
        Interrupted    = $interrupted
    }
}

function Invoke-IdleMouseScroll {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][int]$MaximumDurationSeconds
    )

    $originalPoint = New-Object DesktopNative+POINT
    if (-not [DesktopNative]::GetCursorPos([ref]$originalPoint)) {
        throw '无法读取当前光标位置，已取消滚轮操作。'
    }

    $targetWindowHandle = [IntPtr]$TargetWindow.Current.NativeWindowHandle
    $eventsToSend = $script:RandomGenerator.Next(
        $IdleScrollMinEvents,
        $IdleScrollMaxEvents + 1
    )
    $startedAt = [System.Diagnostics.Stopwatch]::StartNew()
    $sentEvents = 0
    $upEvents = 0
    $downEvents = 0
    $interrupted = $false

    try {
        for ($eventIndex = 1; $eventIndex -le $eventsToSend; $eventIndex++) {
            if ($startedAt.Elapsed.TotalSeconds -ge $MaximumDurationSeconds -or
                (Test-IdleMouseMoveInterrupted) -or
                [DesktopNative]::GetForegroundWindow() -ne $targetWindowHandle) {
                $interrupted = $true
                break
            }

            $bounds = Get-IdleMouseMoveBounds -TargetWindow $TargetWindow
            $x = $script:RandomGenerator.Next($bounds.Left, $bounds.Right + 1)
            $y = $script:RandomGenerator.Next($bounds.Top, $bounds.Bottom + 1)
            if (-not (Test-PointInsideWindowHandle `
                -WindowHandle $targetWindowHandle `
                -X $x `
                -Y $y)) {
                $interrupted = $true
                break
            }

            [void][DesktopNative]::SetCursorPos($x, $y)
            Start-Sleep -Milliseconds 80
            if ((Test-IdleMouseMoveInterrupted) -or
                [DesktopNative]::GetForegroundWindow() -ne $targetWindowHandle) {
                $interrupted = $true
                break
            }

            $notches = $script:RandomGenerator.Next(
                $IdleScrollMinNotches,
                $IdleScrollMaxNotches + 1
            )
            $direction = if ($script:RandomGenerator.Next(0, 2) -eq 0) { 1 } else { -1 }
            [DesktopNative]::MouseWheel($direction * $notches * 120)
            $sentEvents++
            if ($direction -gt 0) {
                $upEvents++
            }
            else {
                $downEvents++
            }

            if ($eventIndex -lt $eventsToSend) {
                $interval = $script:RandomGenerator.Next(
                    $IdleScrollMinIntervalMilliseconds,
                    $IdleScrollMaxIntervalMilliseconds + 1
                )
                $remainingMilliseconds = [int](
                    ($MaximumDurationSeconds * 1000) - $startedAt.Elapsed.TotalMilliseconds
                )
                if ($remainingMilliseconds -le 50) {
                    break
                }
                Start-Sleep -Milliseconds ([Math]::Min($interval, $remainingMilliseconds))
            }
        }
    }
    finally {
        [void][DesktopNative]::SetCursorPos($originalPoint.X, $originalPoint.Y)
        $startedAt.Stop()
    }

    [pscustomobject]@{
        ElapsedSeconds = [Math]::Max(0, [int][Math]::Ceiling($startedAt.Elapsed.TotalSeconds))
        Events         = $sentEvents
        UpEvents       = $upEvents
        DownEvents     = $downEvents
        Interrupted    = $interrupted
    }
}

function Wait-RandomDelay {
    param(
        [Parameter(Mandatory)][int]$Minimum,
        [Parameter(Mandatory)][int]$Maximum,
        [Parameter(Mandatory)][string]$Reason,
        [Parameter(Mandatory)]$TargetWindow
    )

    $seconds = Get-RandomDelaySeconds -Minimum $Minimum -Maximum $Maximum
    $resumeAt = (Get-Date).AddSeconds($seconds)
    Write-Log (
        '{0}，随机等待 {1} 秒（允许范围 {2}-{3} 秒），预计 {4} 继续。' -f
        $Reason,
        $seconds,
        $Minimum,
        $Maximum,
        $resumeAt.ToString('HH:mm:ss')
    )
    $waitStartedAt = [System.Diagnostics.Stopwatch]::StartNew()

    $movementSeconds = 0
    if ($EnableIdleMouseMove -and $seconds -gt 1) {
        $maximumMovement = [Math]::Min($IdleMouseMoveMaxSeconds, $seconds - 1)
        $minimumMovement = [Math]::Min($IdleMouseMoveMinSeconds, $maximumMovement)
        if ($maximumMovement -ge 1) {
            $plannedMovement = Get-RandomDelaySeconds `
                -Minimum $minimumMovement `
                -Maximum $maximumMovement
            try {
                $movement = Invoke-IdleMouseMove `
                    -TargetWindow $TargetWindow `
                    -DurationSeconds $plannedMovement
                $movementSeconds = [int]$movement.ElapsedSeconds
                $interruptedText = if ($movement.Interrupted) {
                    '检测到鼠标按键或 Esc，提前结束'
                }
                else {
                    '正常结束并恢复原位置'
                }
                Write-Log (
                    '光标在目标网页区域内随机移动 {0} 秒（计划 {1} 秒），{2}。' -f
                    $movementSeconds,
                    $plannedMovement,
                    $interruptedText
                )
            }
            catch {
                Write-Warning "光标移动已跳过：$($_.Exception.Message)"
            }
        }
    }

    $scrollSeconds = 0
    $remainingBeforeScroll = [Math]::Max(0, $seconds - $movementSeconds)
    if ($EnableIdleScroll -and $remainingBeforeScroll -gt 1) {
        $maximumScrollDuration = [Math]::Min(
            $IdleScrollMaxDurationSeconds,
            $remainingBeforeScroll - 1
        )
        if ($maximumScrollDuration -ge 1) {
            try {
                $scroll = Invoke-IdleMouseScroll `
                    -TargetWindow $TargetWindow `
                    -MaximumDurationSeconds $maximumScrollDuration
                $scrollSeconds = [int]$scroll.ElapsedSeconds
                $scrollEndText = if ($scroll.Interrupted) {
                    '因窗口失焦、坐标越界或检测到用户输入而提前结束'
                }
                else {
                    '正常结束'
                }
                Write-Log (
                    '目标网页等待期间随机滚动滚轮 {0} 次（上滑 {1} 次、下滑 {2} 次，约 {3} 秒），{4}。' -f
                    $scroll.Events,
                    $scroll.UpEvents,
                    $scroll.DownEvents,
                    $scrollSeconds,
                    $scrollEndText
                )
            }
            catch {
                Write-Warning "滚轮操作已跳过：$($_.Exception.Message)"
            }
        }
    }

    $remainingMilliseconds = [int][Math]::Ceiling(
        ($seconds * 1000) - $waitStartedAt.Elapsed.TotalMilliseconds
    )
    if ($remainingMilliseconds -gt 0) {
        Start-Sleep -Milliseconds $remainingMilliseconds
    }
    $waitStartedAt.Stop()
}

function Test-InjectedClickMiss {
    param([Parameter(Mandatory)][string]$Stage)

    if ($SimulatedClickMissPercent -le 0) {
        return
    }

    $roll = $script:RandomGenerator.Next(1, 101)
    if ($roll -le $SimulatedClickMissPercent) {
        throw "模拟点击落空（$Stage，概率 $SimulatedClickMissPercent%，未移动鼠标）。"
    }
}

if ($TestFailureInjection) {
    Write-Host '开始点击失败注入测试：不会操作浏览器，也不会移动鼠标。' -ForegroundColor Cyan
    $success = $false
    for ($attempt = 1; $attempt -le 20; $attempt++) {
        try {
            Test-InjectedClickMiss -Stage "第 $attempt 次模拟点击"
            Write-Host "第 $attempt 次模拟点击成功，失败重试流程已恢复正常。" -ForegroundColor Green
            $success = $true
            break
        }
        catch {
            Write-Host "第 $attempt 次：$($_.Exception.Message) 准备重试。" -ForegroundColor Yellow
            Start-Sleep -Milliseconds 100
        }
    }

    if (-not $success) {
        throw '连续 20 次模拟点击均未恢复，请检查随机参数。'
    }

    $successSamples = @(
        for ($sample = 1; $sample -le 5; $sample++) {
            Get-RandomDelaySeconds -Minimum $IntervalMinSeconds -Maximum $IntervalMaxSeconds
        }
    )
    $failureSamples = @(
        for ($sample = 1; $sample -le 5; $sample++) {
            Get-RandomDelaySeconds -Minimum $FailedDelayMinSeconds -Maximum $FailedDelayMaxSeconds
        }
    )
    Write-Host ('成功间隔示例：{0}' -f ($successSamples -join '、'))
    Write-Host ('失败间隔示例：{0}' -f ($failureSamples -join '、'))
    return
}

$instanceHashBytes = [System.Text.Encoding]::UTF8.GetBytes($baseDirectory.ToLowerInvariant())
$instanceHasher = [System.Security.Cryptography.SHA256]::Create()
try {
    $instanceHash = -join (
        $instanceHasher.ComputeHash($instanceHashBytes) |
            ForEach-Object { $_.ToString('x2') }
    )
}
finally {
    $instanceHasher.Dispose()
}
$instanceMutexName = 'Local\AutoReplyTool-' + $instanceHash.Substring(0, 16)
$instanceMutex = [System.Threading.Mutex]::new($false, $instanceMutexName)
if (-not $instanceMutex.WaitOne(0)) {
    $instanceMutex.Dispose()
    throw '自动回复工具已经在运行，请先关闭另一个实例。'
}

try {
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

Write-Log (
    '开始执行：第 {0} 条至第 {1} 条；成功间隔 {2}-{3} 秒，失败间隔 {4}-{5} 秒。' -f
    $StartNumber,
    $EndNumber,
    $IntervalMinSeconds,
    $IntervalMaxSeconds,
    $FailedDelayMinSeconds,
    $FailedDelayMaxSeconds
)
Write-Log '请保持 target page 与识图 AI 窗口已登录并取消最小化。'

try {
    $targetWindow = Get-TargetWindowElement
    Navigate-TargetTopic -TargetWindow $targetWindow -Url $TopicUrl

    Arrange-WorkflowWindows `
        -TargetWindow (Get-TargetWindowElement) `
        -RecognizerWindow (Get-RecognizerWindowElement)

    $consecutiveFailures = 0

    for ($number = $StartNumber; $number -le $EndNumber; $number++) {
        $text = $replies[$number - 1]
        $success = $false
        $attempt = 0

        Write-Log ("第 {0:D2} 条开始：{1}" -f $number, $text)

        while (-not $success) {
            $attempt++
            $imagePath = Join-Path $env:TEMP ("captcha-{0:D2}-{1}.png" -f $number, $attempt)
            $failureMessage = $null
            try {
                Save-Progress `
                    -NextNumber $number `
                    -Status 'Processing' `
                    -CurrentNumber $number `
                    -Attempt $attempt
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
                Save-Progress `
                    -NextNumber $number `
                    -Status 'Submitting' `
                    -CurrentNumber $number `
                    -Attempt $attempt
                Enter-CaptchaAndSubmit -TargetWindow $targetWindow -Code $code

                $targetWindow = Get-TargetWindowElement
                $outcome = Wait-ReplyOutcome `
                    -TargetWindow $targetWindow `
                    -Text $text `
                    -TimeoutSeconds 10

                if ($outcome.Status -eq 'Success') {
                    $success = $true
                    $consecutiveFailures = 0
                    Write-Log "第 $number 条发布成功。"
                    Save-Progress `
                        -NextNumber ($number + 1) `
                        -Status 'Success' `
                        -CurrentNumber $number `
                        -Attempt $attempt
                    break
                }

                if ($outcome.Status -eq 'Uncertain') {
                    Save-Progress `
                        -NextNumber $number `
                        -Status 'Uncertain' `
                        -CurrentNumber $number `
                        -Attempt $attempt
                    $uncertainException = [System.Exception]::new(
                        "第 $number 条提交结果不确定：$($outcome.Error)。请检查页面后按提示确认。"
                    )
                    $uncertainException.Data['StopWorkflow'] = $true
                    throw $uncertainException
                }

                $failureMessage = $outcome.Error
                Save-Progress `
                    -NextNumber $number `
                    -Status 'RetryableFailure' `
                    -CurrentNumber $number `
                    -Attempt $attempt
            }
            catch {
                if ($_.Exception.Data['StopWorkflow'] -eq $true) {
                    throw
                }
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

                Wait-RandomDelay `
                    -Minimum $FailedDelayMinSeconds `
                    -Maximum $FailedDelayMaxSeconds `
                    -Reason "第 $number 条发送失败" `
                    -TargetWindow $targetWindow
            }
        }

        if ($number -lt $EndNumber) {
            Wait-RandomDelay `
                -Minimum $IntervalMinSeconds `
                -Maximum $IntervalMaxSeconds `
                -Reason "第 $number 条发布成功" `
                -TargetWindow $targetWindow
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
}
finally {
    if ($null -ne $instanceMutex) {
        try {
            $instanceMutex.ReleaseMutex()
        }
        finally {
            $instanceMutex.Dispose()
        }
    }
}
