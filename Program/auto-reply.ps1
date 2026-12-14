#Requires -Version 5.1

<#
Configurable desktop workflow for posting prepared comments to a target page.

The script uses existing, logged-in browser windows. It does not call the
target site's reply API and does not bypass the CAPTCHA: each CAPTCHA image
is copied to the configured recognizer window, the visible answer is read
through UI Automation, and the answer is entered into the page using
keyboard/mouse input.

The target URL and recognizer window title are prompted for on first use.
Press Esc or Ctrl+C to terminate the workflow.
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

    [int]$IdleActivityRoundMin = 2,

    [int]$IdleActivityRoundMax = 4,

    [int]$IdleActivityPauseMinMilliseconds = 3000,

    [int]$IdleActivityPauseMaxMilliseconds = 8000,

    [ValidateRange(5, 300)]
    [int]$RecognizerTimeoutSeconds = 120,

    [string]$TargetWindowTitleLike = '',
    [string]$BrowserWindowClassName = '*WidgetWin_1',
    [string]$AddressBarAutomationId = 'view_1021',
    [string]$CaptchaImageAutomationId = 'captcha_img_1',
    [string]$CaptchaInputAutomationId = 'code_1',
    [string]$SubmitButtonAutomationId = 'submit_1',
    [string]$FormErrorAutomationId = 'error_1',
    [string]$FormErrorTextRegex = '验证码错误|验证码不正确|验证码已失效|请输入验证码|提交失败|发布失败|内容不能为空',
    [ValidateRange(5, 120)]
    [int]$ReplyOutcomeTimeoutSeconds = 30,

    [int]$StartupSelfCheckAttempts = 12,

    [int]$StartupSelfCheckRetrySeconds = 5,

    [string]$FormTitleText = '发布回复',
    [int]$FormEditorOffsetX = 500,
    [int]$FormEditorOffsetY = 260,
    [double]$ConsoleOverlayWidthPercent = 90,

    [int]$ConsoleOverlayHeightPixels = 300,

    [int]$ConsoleOverlayTopPixels = 16,

    [int]$ConsoleOverlayOpacityPercent = 92,
    [string]$RecognizerWindowTitleLike = '',
    [string]$RecognizerInputAutomationId = '',
    [string]$RecognizerSendAutomationId,
    [ValidateRange(0, 100)]
    [double]$RecognizerInputXPercent = 50,
    [ValidateRange(0, 100)]
    [double]$RecognizerInputYPercent = 88,
    [ValidateRange(200, 10000)]
    [int]$RecognizerSendDelayMilliseconds = 3000,
    [bool]$RefreshCaptchaOnFailure = $true,
    [string]$TopicUrl,
    [string[]]$TopicUrls,
    [int]$TopicUrlCount = 0,
    [int]$CommentsPerTopic = 0,
    [string]$ConfigPath,
    [string]$CommentsPath,
    [string]$TopicHistoryPath,

    [string]$LogPath,
    [string]$ProgressPath,

    [switch]$NoArrangeWindows,
    [switch]$ResetProgress,
    [switch]$TestRecognizer,
    [switch]$TestFailureInjection,
    [switch]$SelfCheckOnly,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:TargetWindowHandle = [IntPtr]::Zero
$script:RunId = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:StatusTopicNumber = 0
$script:StatusTopicCount = 1

function Set-WorkflowStatus {
    param(
        [AllowNull()][Nullable[int]]$CurrentNumber,
        [Parameter(Mandatory)][string]$Status
    )

    $progressText = if ($null -ne $CurrentNumber) {
        "第 $CurrentNumber / $EndNumber 条"
    }
    else {
        "共 $EndNumber 条"
    }
    $topicText = if ($script:StatusTopicCount -gt 1 -and
        $script:StatusTopicNumber -ge 1) {
        "话题 $($script:StatusTopicNumber)/$($script:StatusTopicCount) | "
    }
    else {
        ''
    }

    try {
        [Console]::Title = "自动回复 | $topicText$progressText | $Status"
    }
    catch {
    }
}

function Read-TextWithEscape {
    param([Parameter(Mandatory)][string]$Prompt)

    if ([Console]::IsInputRedirected) {
        return (Read-Host $Prompt).Trim()
    }

    Write-Host "${Prompt}: " -NoNewline
    $builder = [System.Text.StringBuilder]::new()
    while ($true) {
        if (-not [Console]::KeyAvailable) {
            Start-Sleep -Milliseconds 50
            continue
        }

        $key = [Console]::ReadKey($true)
        if ($key.Key -eq [ConsoleKey]::Escape -or
            ($key.Key -eq [ConsoleKey]::C -and
                ($key.Modifiers -band [ConsoleModifiers]::Control))) {
            Write-Host ''
            $stopException = [System.Exception]::new('用户按下 Esc，程序已结束。')
            $stopException.Data['StopWorkflow'] = $true
            throw $stopException
        }
        if ($key.Key -eq [ConsoleKey]::Enter) {
            Write-Host ''
            return $builder.ToString().Trim()
        }
        if ($key.Key -eq [ConsoleKey]::Backspace) {
            if ($builder.Length -gt 0) {
                [void]$builder.Remove($builder.Length - 1, 1)
                Write-Host "`b `b" -NoNewline
            }
            continue
        }
        if (-not [char]::IsControl($key.KeyChar)) {
            [void]$builder.Append($key.KeyChar)
            Write-Host $key.KeyChar -NoNewline
        }
    }
}

function Open-ConfigurationSettings {
    $settingsScript = Join-Path $programDirectory 'configure.ps1'
    if (-not (Test-Path -LiteralPath $settingsScript)) {
        throw "配置设置脚本不存在：$settingsScript"
    }

    & $settingsScript `
        -ConfigPath $ConfigPath `
        -CommentsPath $CommentsPath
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
if ([string]::IsNullOrWhiteSpace($TopicHistoryPath)) {
    $TopicHistoryPath = Join-Path $baseDirectory 'Config\recent-topics.json'
}

function Read-TopicHistory {
    if (-not (Test-Path -LiteralPath $TopicHistoryPath)) {
        return $null
    }

    try {
        $history = Get-Content -LiteralPath $TopicHistoryPath -Raw -Encoding UTF8 |
            ConvertFrom-Json
        $urls = @(
            $history.TopicUrls |
                ForEach-Object { ([string]$_).Trim() } |
                Where-Object { $_ -match '^https?://' }
        )
        if ($urls.Count -eq 0) {
            return $null
        }

        $savedAt = if ($null -ne $history.PSObject.Properties['SavedAt']) {
            [string]$history.SavedAt
        }
        else {
            '时间未知'
        }
        return [pscustomobject]@{
            SavedAt                   = $savedAt
            TopicUrls                 = $urls
            RecognizerWindowTitleLike = if (
                $null -ne $history.PSObject.Properties['RecognizerWindowTitleLike']
            ) {
                [string]$history.RecognizerWindowTitleLike
            }
            else {
                ''
            }
        }
    }
    catch {
        Write-Warning "网址历史文件无效，将重新询问网址：$($_.Exception.Message)"
        return $null
    }
}

function Save-TopicHistory {
    param(
        [Parameter(Mandatory)][string[]]$Urls,
        [string]$RecognizerWindowTitleLike = ''
    )

    $state = [pscustomobject]@{
        SavedAt                   = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        TopicUrls                 = @($Urls)
        RecognizerWindowTitleLike = $RecognizerWindowTitleLike
    }
    $temporaryPath = "$TopicHistoryPath.tmp"
    [System.IO.File]::WriteAllText(
        $temporaryPath,
        ($state | ConvertTo-Json -Depth 4),
        [System.Text.UTF8Encoding]::new($false)
    )
    Move-Item -LiteralPath $temporaryPath -Destination $TopicHistoryPath -Force
}

function Read-ProgressDisplaySummary {
    if (-not (Test-Path -LiteralPath $ProgressPath)) {
        return $null
    }

    try {
        $state = Get-Content -LiteralPath $ProgressPath -Raw -Encoding UTF8 |
            ConvertFrom-Json
        $nextNumber = if ($null -ne $state.PSObject.Properties['NextNumber']) {
            [int]$state.NextNumber
        }
        else {
            $StartNumber
        }
        $currentNumber = if ($null -ne $state.PSObject.Properties['CurrentNumber']) {
            [int]$state.CurrentNumber
        }
        else {
            [Math]::Max(0, $nextNumber - 1)
        }
        $status = if ($null -ne $state.PSObject.Properties['Status']) {
            [string]$state.Status
        }
        else {
            '未知'
        }
        $topicIndex = if ($null -ne $state.PSObject.Properties['TopicIndex']) {
            [int]$state.TopicIndex
        }
        else {
            -1
        }
        $topicCount = if ($null -ne $state.PSObject.Properties['TopicCount']) {
            [int]$state.TopicCount
        }
        else {
            0
        }
        $updatedAt = if ($null -ne $state.PSObject.Properties['UpdatedAt']) {
            [string]$state.UpdatedAt
        }
        else {
            '未知'
        }
        $lastCompleted = if ($status -eq 'Success') {
            $currentNumber
        }
        else {
            [Math]::Max(0, $currentNumber - 1)
        }

        return [pscustomobject]@{
            NextNumber     = $nextNumber
            LastCompleted  = $lastCompleted
            Status         = $status
            TopicNumber    = $topicIndex + 1
            TopicCount     = $topicCount
            UpdatedAt      = $updatedAt
            IsComplete     = $nextNumber -gt $EndNumber
        }
    }
    catch {
        return $null
    }
}

if (Test-Path -LiteralPath $ConfigPath) {
    $config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not $PSBoundParameters.ContainsKey('TopicUrl') -and
        $null -ne $config.PSObject.Properties['TopicUrl']) {
        $TopicUrl = [string]$config.TopicUrl
    }
    if (-not $PSBoundParameters.ContainsKey('TopicUrlCount') -and
        $null -ne $config.PSObject.Properties['TopicUrlCount']) {
        $TopicUrlCount = [int]$config.TopicUrlCount
    }
    if (-not $PSBoundParameters.ContainsKey('CommentsPerTopic') -and
        $null -ne $config.PSObject.Properties['CommentsPerTopic']) {
        $CommentsPerTopic = [int]$config.CommentsPerTopic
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
    if (-not $PSBoundParameters.ContainsKey('IdleActivityRoundMin') -and
        $null -ne $config.PSObject.Properties['IdleActivityRoundMin']) {
        $IdleActivityRoundMin = [int]$config.IdleActivityRoundMin
    }
    if (-not $PSBoundParameters.ContainsKey('IdleActivityRoundMax') -and
        $null -ne $config.PSObject.Properties['IdleActivityRoundMax']) {
        $IdleActivityRoundMax = [int]$config.IdleActivityRoundMax
    }
    if (-not $PSBoundParameters.ContainsKey('IdleActivityPauseMinMilliseconds') -and
        $null -ne $config.PSObject.Properties['IdleActivityPauseMinMilliseconds']) {
        $IdleActivityPauseMinMilliseconds = [int]$config.IdleActivityPauseMinMilliseconds
    }
    if (-not $PSBoundParameters.ContainsKey('IdleActivityPauseMaxMilliseconds') -and
        $null -ne $config.PSObject.Properties['IdleActivityPauseMaxMilliseconds']) {
        $IdleActivityPauseMaxMilliseconds = [int]$config.IdleActivityPauseMaxMilliseconds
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
    if (-not $PSBoundParameters.ContainsKey('FormErrorTextRegex') -and
        $null -ne $config.PSObject.Properties['FormErrorTextRegex']) {
        $FormErrorTextRegex = [string]$config.FormErrorTextRegex
    }
    if (-not $PSBoundParameters.ContainsKey('ReplyOutcomeTimeoutSeconds') -and
        $null -ne $config.PSObject.Properties['ReplyOutcomeTimeoutSeconds']) {
        $ReplyOutcomeTimeoutSeconds = [int]$config.ReplyOutcomeTimeoutSeconds
    }
    if (-not $PSBoundParameters.ContainsKey('StartupSelfCheckAttempts') -and
        $null -ne $config.PSObject.Properties['StartupSelfCheckAttempts']) {
        $StartupSelfCheckAttempts = [int]$config.StartupSelfCheckAttempts
    }
    if (-not $PSBoundParameters.ContainsKey('StartupSelfCheckRetrySeconds') -and
        $null -ne $config.PSObject.Properties['StartupSelfCheckRetrySeconds']) {
        $StartupSelfCheckRetrySeconds = [int]$config.StartupSelfCheckRetrySeconds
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
    if (-not $PSBoundParameters.ContainsKey('ConsoleOverlayWidthPercent') -and
        $null -ne $config.PSObject.Properties['ConsoleOverlayWidthPercent']) {
        $ConsoleOverlayWidthPercent = [double]$config.ConsoleOverlayWidthPercent
    }
    if (-not $PSBoundParameters.ContainsKey('ConsoleOverlayHeightPixels') -and
        $null -ne $config.PSObject.Properties['ConsoleOverlayHeightPixels']) {
        $ConsoleOverlayHeightPixels = [int]$config.ConsoleOverlayHeightPixels
    }
    if (-not $PSBoundParameters.ContainsKey('ConsoleOverlayTopPixels') -and
        $null -ne $config.PSObject.Properties['ConsoleOverlayTopPixels']) {
        $ConsoleOverlayTopPixels = [int]$config.ConsoleOverlayTopPixels
    }
    if (-not $PSBoundParameters.ContainsKey('ConsoleOverlayOpacityPercent') -and
        $null -ne $config.PSObject.Properties['ConsoleOverlayOpacityPercent']) {
        $ConsoleOverlayOpacityPercent = [int]$config.ConsoleOverlayOpacityPercent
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
    if (-not $PSBoundParameters.ContainsKey('RefreshCaptchaOnFailure') -and
        $null -ne $config.PSObject.Properties['RefreshCaptchaOnFailure']) {
        $RefreshCaptchaOnFailure = [bool]$config.RefreshCaptchaOnFailure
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
if ($IdleActivityRoundMin -lt 1 -or
    $IdleActivityRoundMax -gt 10 -or
    $IdleActivityRoundMin -gt $IdleActivityRoundMax) {
    throw '空闲活动组数无效：应满足 1 <= 最小值 <= 最大值 <= 10。'
}
if ($IdleActivityPauseMinMilliseconds -lt 100 -or
    $IdleActivityPauseMaxMilliseconds -gt 10000 -or
    $IdleActivityPauseMinMilliseconds -gt $IdleActivityPauseMaxMilliseconds) {
    throw '空闲活动组间隔无效：应满足 100 <= 最小值 <= 最大值 <= 10000。'
}
if ($ReplyOutcomeTimeoutSeconds -lt 5 -or $ReplyOutcomeTimeoutSeconds -gt 120) {
    throw '结果确认时间无效：应满足 5 <= ReplyOutcomeTimeoutSeconds <= 120。'
}
if ($StartupSelfCheckAttempts -lt 1 -or $StartupSelfCheckAttempts -gt 100) {
    throw '启动自检次数无效：应满足 1 <= StartupSelfCheckAttempts <= 100。'
}
if ($StartupSelfCheckRetrySeconds -lt 1 -or $StartupSelfCheckRetrySeconds -gt 60) {
    throw '启动自检重试间隔无效：应满足 1 <= StartupSelfCheckRetrySeconds <= 60。'
}
if ($TopicUrlCount -lt 0 -or $TopicUrlCount -gt 100) {
    throw '准备输入的网址数量无效：应满足 0 <= TopicUrlCount <= 100。'
}
if ($CommentsPerTopic -lt 0 -or $CommentsPerTopic -gt 500) {
    throw '每个话题连续评论数量无效：应满足 0 <= CommentsPerTopic <= 500。'
}
if ($ConsoleOverlayWidthPercent -lt 30 -or $ConsoleOverlayWidthPercent -gt 100) {
    throw 'CMD 覆盖层宽度无效：应满足 30 <= ConsoleOverlayWidthPercent <= 100。'
}
if ($ConsoleOverlayHeightPixels -lt 100 -or $ConsoleOverlayHeightPixels -gt 600) {
    throw 'CMD 覆盖层高度无效：应满足 100 <= ConsoleOverlayHeightPixels <= 600。'
}
if ($ConsoleOverlayTopPixels -lt 0 -or $ConsoleOverlayTopPixels -gt 500) {
    throw 'CMD 覆盖层顶部位置无效：应满足 0 <= ConsoleOverlayTopPixels <= 500。'
}
if ($ConsoleOverlayOpacityPercent -lt 40 -or $ConsoleOverlayOpacityPercent -gt 100) {
    throw 'CMD 覆盖层透明度无效：应满足 40 <= ConsoleOverlayOpacityPercent <= 100。'
}
try {
    [void][regex]::new($FormErrorTextRegex)
}
catch {
    throw "FormErrorTextRegex 不是有效的正则表达式：$($_.Exception.Message)"
}
if ($RandomSeed -ge 0) {
    $script:RandomGenerator = [System.Random]::new($RandomSeed)
}
else {
    $script:RandomGenerator = [System.Random]::new()
}

$saveHistory = $false
$skipProgressPrompt = $false
if (-not $DryRun -and -not $TestFailureInjection) {
    $topicUrlList = @()
    $diagnosticMode = $TestRecognizer -or $SelfCheckOnly
    if (-not $diagnosticMode) {
        Write-Host '提示：在启动选择或网址输入界面输入 C 可打开配置设置。' -ForegroundColor Yellow
    }
    $requestedTopicCount = if ($diagnosticMode) {
        1
    }
    elseif ($TopicUrlCount -gt 0) {
        $TopicUrlCount
    }
    else {
        1
    }

    if (-not $diagnosticMode) {
        $progressDisplay = Read-ProgressDisplaySummary
        Write-Host ''
        Write-Host '================ 上次发送进度 =================' -ForegroundColor Cyan
        if ($null -eq $progressDisplay) {
            Write-Host '未找到本地发送进度记录。'
        }
        else {
            $statusText = switch ($progressDisplay.Status) {
                'Success' { '成功' }
                'Processing' { '处理中' }
                'Submitting' { '提交中' }
                'RetryableFailure' { '等待重试' }
                'Uncertain' { '结果不确定' }
                default { $progressDisplay.Status }
            }
            Write-Host ("上次成功评论   : 第 {0} 条" -f
                $progressDisplay.LastCompleted)
            Write-Host ("系统下一条     : 第 {0} 条" -f
                $progressDisplay.NextNumber)
            Write-Host ("进度状态       : {0}" -f $statusText)
            if ($progressDisplay.TopicCount -gt 0 -and
                $progressDisplay.TopicNumber -gt 0) {
                Write-Host ("记录话题位置   : 第 {0} / {1} 个网址" -f
                    $progressDisplay.TopicNumber,
                    $progressDisplay.TopicCount)
            }
            Write-Host ("进度更新时间   : {0}" -f $progressDisplay.UpdatedAt)
            if ($progressDisplay.IsComplete) {
                Write-Host '完成情况       : 当前配置范围内已全部完成' -ForegroundColor Green
            }
            else {
                Write-Host (
                    '剩余评论数量   : {0} 条' -f
                    [Math]::Max(0, $EndNumber - $progressDisplay.NextNumber + 1)
                )
            }
        }
        Write-Host '================================================' -ForegroundColor Cyan
    }

    if ($null -ne $TopicUrls) {
        foreach ($url in $TopicUrls) {
            if (-not [string]::IsNullOrWhiteSpace($url)) {
                $topicUrlList += $url.Trim()
            }
        }
    }
    if ($topicUrlList.Count -eq 0 -and
        -not [string]::IsNullOrWhiteSpace($TopicUrl) -and
        ($PSBoundParameters.ContainsKey('TopicUrl') -or $TopicUrlCount -le 0)) {
        $topicUrlList = @($TopicUrl.Trim())
    }

    if ($topicUrlList.Count -eq 0 -and -not $diagnosticMode) {
        $history = Read-TopicHistory
        if ($null -ne $history) {
            if ($history.TopicUrls.Count -eq $requestedTopicCount) {
                Write-Host ''
                Write-Host (
                    '检测到上次输入的 {0} 个网址（保存时间：{1}）：' -f
                    $history.TopicUrls.Count,
                    $history.SavedAt
                ) -ForegroundColor Cyan
                for ($historyIndex = 0;
                    $historyIndex -lt $history.TopicUrls.Count;
                    $historyIndex++) {
                    Write-Host (
                        '  {0}. {1}' -f
                        ($historyIndex + 1),
                        $history.TopicUrls[$historyIndex]
                    )
                }
                $savedKeywordText = if (
                    [string]::IsNullOrWhiteSpace(
                        $history.RecognizerWindowTitleLike
                    )
                ) {
                    '未保存'
                }
                else {
                    $history.RecognizerWindowTitleLike
                }
                Write-Host ("  识图窗口关键词：{0}" -f $savedKeywordText)

                Write-Host ''
                Write-Host '请选择启动方式：' -ForegroundColor Cyan
                Write-Host '[1] 一键使用上次配置并直接开始'
                Write-Host '[2] 使用上次网址，但重新确认发送进度'
                Write-Host '[3] 重新配置网址和识图关键词'
                Write-Host '[4] 打开配置设置'
                Write-Host '[0] 取消'
                while ($true) {
                    $historyChoice = (
                        Read-TextWithEscape '请输入选项编号'
                    ).Trim()
                    if ($historyChoice -eq '1') {
                        $topicUrlList = @($history.TopicUrls)
                        $skipProgressPrompt = $true
                        if (-not [string]::IsNullOrWhiteSpace(
                            $history.RecognizerWindowTitleLike
                        )) {
                            $RecognizerWindowTitleLike =
                                $history.RecognizerWindowTitleLike
                        }
                        else {
                            $saveHistory = $true
                            Write-Warning '上次未保存识图关键词，本次需要补充一次。'
                        }
                        break
                    }
                    if ($historyChoice -eq '2') {
                        $topicUrlList = @($history.TopicUrls)
                        if (-not [string]::IsNullOrWhiteSpace(
                            $history.RecognizerWindowTitleLike
                        )) {
                            $RecognizerWindowTitleLike =
                                $history.RecognizerWindowTitleLike
                        }
                        break
                    }
                    if ($historyChoice -eq '3') {
                        $saveHistory = $true
                        break
                    }
                    if ($historyChoice -eq '4') {
                        Open-ConfigurationSettings
                        Write-Host '配置设置已关闭，请重新启动自动回复以应用新配置。' -ForegroundColor Green
                        return
                    }
                    if ($historyChoice -match '^(c|C)$') {
                        Open-ConfigurationSettings
                        Write-Host '配置设置已关闭，请重新启动自动回复以应用新配置。' -ForegroundColor Green
                        return
                    }
                    if ($historyChoice -eq '0') {
                        throw '用户取消了本次启动。'
                    }
                    Write-Warning '请输入 1、2、3、4、C 或 0。'
                }
            }
            else {
                Write-Warning (
                    '上次保存了 {0} 个网址，但当前配置要求输入 {1} 个，将重新输入。' -f
                    $history.TopicUrls.Count,
                    $requestedTopicCount
                )
                $saveHistory = $true
            }
        }
        else {
            $saveHistory = $true
        }
    }

    if ($topicUrlList.Count -eq 0) {
        if (-not $diagnosticMode) {
            $saveHistory = $true
        }
        Write-Host (
            '请依次输入 {0} 个目标话题网址。' -f
            $requestedTopicCount
        ) -ForegroundColor Cyan
        Write-Host '每行一个网址，重复或无效网址会被忽略。'
        Write-Host '如需修改配置，请输入 C 并回车。' -ForegroundColor Yellow
        while ($topicUrlList.Count -lt $requestedTopicCount) {
            $urlInput = (
                Read-TextWithEscape (
                    '目标话题网址 {0}/{1}' -f
                    ($topicUrlList.Count + 1),
                    $requestedTopicCount
                )
            ).Trim()
            if ($urlInput -match '^(c|C)$') {
                Open-ConfigurationSettings
                Write-Host '配置设置已关闭，请重新启动自动回复以应用新配置。' -ForegroundColor Green
                return
            }
            if ([string]::IsNullOrWhiteSpace($urlInput)) {
                Write-Warning '网址不能为空。'
                continue
            }
            foreach ($candidate in @($urlInput -split '[;；]')) {
                $candidate = $candidate.Trim()
                if ($candidate -notmatch '^https?://') {
                    Write-Warning "网址格式无效，已忽略：$candidate"
                    continue
                }
                if ($topicUrlList -notcontains $candidate) {
                    $topicUrlList += $candidate
                    if ($topicUrlList.Count -ge $requestedTopicCount) {
                        break
                    }
                }
            }
        }
    }

    $validatedUrls = @()
    foreach ($url in $topicUrlList) {
        $url = $url.Trim()
        if ($url -match '^https?://' -and $validatedUrls -notcontains $url) {
            $validatedUrls += $url
        }
    }
    if ($validatedUrls.Count -eq 0) {
        throw '未输入有效的目标话题网址。'
    }
    $TopicUrls = @($validatedUrls)
    $TopicUrl = $TopicUrls[0]

    if (-not $TestRecognizer -and
        -not $SelfCheckOnly -and
        $CommentsPerTopic -le 0) {
        while ($true) {
            $batchInput = Read-TextWithEscape '每个话题连续发送的评论数量'
            $parsedBatch = 0
            if ([int]::TryParse($batchInput, [ref]$parsedBatch) -and
                $parsedBatch -ge 1 -and
                $parsedBatch -le 500) {
                break
            }
            Write-Warning '请输入 1-500 之间的整数。'
        }
        $CommentsPerTopic = $parsedBatch
    }

    if ([string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike)) {
        do {
            $RecognizerWindowTitleLike = Read-TextWithEscape '请输入识图 AI 窗口标题中的关键词'
        } while ([string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike))
        if ($RecognizerWindowTitleLike -notmatch '[\*\?]') {
            $RecognizerWindowTitleLike = "*$RecognizerWindowTitleLike*"
        }
    }
}

if ($null -eq $TopicUrls) {
    $TopicUrls = @()
}
else {
    $TopicUrls = @($TopicUrls)
}
if ($TopicUrls.Count -eq 0 -and
    -not [string]::IsNullOrWhiteSpace($TopicUrl)) {
    $TopicUrls = @($TopicUrl)
}
$TopicCount = $TopicUrls.Count
if ($TopicCount -gt 0) {
    $TopicUrl = $TopicUrls[0]
    $script:ActiveTopicUrl = $TopicUrls[0]
}
else {
    $script:ActiveTopicUrl = $TopicUrl
}

if (-not [string]::IsNullOrWhiteSpace($TargetWindowTitleLike) -and
    $TargetWindowTitleLike -notmatch '[\*\?]') {
    $TargetWindowTitleLike = "*$TargetWindowTitleLike*"
}
if (-not [string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike) -and
    $RecognizerWindowTitleLike -notmatch '[\*\?]') {
    $RecognizerWindowTitleLike = "*$RecognizerWindowTitleLike*"
}
if ($saveHistory -and
    $TopicCount -gt 0 -and
    $TopicCount -eq [Math]::Max(1, $TopicUrlCount) -and
    -not [string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike)) {
    $savedKeyword = $RecognizerWindowTitleLike
    if ($savedKeyword -match '^\*(.*)\*$') {
        $savedKeyword = $Matches[1]
    }
    Save-TopicHistory `
        -Urls $TopicUrls `
        -RecognizerWindowTitleLike $savedKeyword
    Write-Host (
        '已保存本次使用的 {0} 个网址和识图窗口关键词。' -f
        $TopicUrls.Count
    ) -ForegroundColor Green
}
if ($SimulatedClickMissPercent -gt 0 -and -not $TestFailureInjection) {
    Write-Warning 'SimulatedClickMissPercent 仅用于“Scripts\测试点击失败重试.cmd”，本次正式流程不会注入模拟点击失败。'
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA) {
    throw '请使用 STA 模式运行此脚本。'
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

if (-not $TestRecognizer -and
    -not $TestFailureInjection -and
    -not $SelfCheckOnly -and
    -not $DryRun -and
    $CommentsPerTopic -lt 1) {
    throw '每个话题连续发送的评论数量必须大于 0。'
}
$scheduleCommentsPerTopic = if ($CommentsPerTopic -ge 1) {
    $CommentsPerTopic
}
else {
    1
}

if ($replies.Count -gt 0) {
    $scheduleStartNumber = $StartNumber
    $resumeTopicIndex = 0
    $lastProgressStatus = '未找到匹配的进度记录'
    $lastCompletedNumber = [Math]::Max(0, $StartNumber - 1)
    $topicHashSource = if ($TopicCount -gt 0) {
        $TopicUrls -join "`n"
    }
    else {
        $TopicUrl
    }
    $hashSource = (
        $topicHashSource +
        "`ncomments-per-topic=$scheduleCommentsPerTopic" +
        "`nstart=$StartNumber`nend=$EndNumber`n" +
        ($replies -join "`n")
    )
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
            if ($null -ne $progress.PSObject.Properties['ScheduleStartNumber']) {
                $scheduleStartNumber = [int]$progress.ScheduleStartNumber
            }
            $lastProgressStatus = if ([string]::IsNullOrWhiteSpace($resumeStatus)) {
                '状态未知'
            }
            else {
                $resumeStatus
            }
            $lastCompletedNumber = if ($currentNumber -gt 0) {
                if ($resumeStatus -eq 'Success') {
                    $currentNumber
                }
                else {
                    [Math]::Max(0, $currentNumber - 1)
                }
            }
            else {
                [Math]::Max(0, $resumeNumber - 1)
            }

            if ($resumeStatus -in @('Submitting', 'Uncertain') -and
                $currentNumber -gt 0) {
                $resumeNumber = $currentNumber
                Write-Host (
                    '上次第 {0} 条结果不确定，将直接重新发送本条。' -f
                    $currentNumber
                ) -ForegroundColor Yellow
            }

            if ($resumeNumber -ge 1 -and $resumeNumber -gt $StartNumber) {
                $StartNumber = $resumeNumber
            }
            if ($TopicCount -gt 0) {
                $commentOffset = [Math]::Max(0, $StartNumber - $scheduleStartNumber)
                $resumeTopicIndex = (
                    [Math]::Floor($commentOffset / $scheduleCommentsPerTopic) %
                    $TopicCount
                )
            }
        }
    }

    if (-not $DryRun -and
        -not $TestRecognizer -and
        -not $TestFailureInjection -and
        -not $SelfCheckOnly) {
        $automaticNextNumber = $StartNumber
        $remainingCount = [Math]::Max(0, $EndNumber - $automaticNextNumber + 1)
        $automaticStateText = if ($automaticNextNumber -gt $EndNumber) {
            '全部完成'
        }
        else {
            "准备从第 $automaticNextNumber 条继续"
        }

        Write-Host ''
        Write-Host '================ 发送进度确认 =================' -ForegroundColor Cyan
        Write-Host ("配置范围       : 第 {0} 条 - 第 {1} 条" -f
            $scheduleStartNumber,
            $EndNumber)
        Write-Host ("进度状态       : {0}" -f $lastProgressStatus)
        Write-Host ("上次成功推断   : 第 {0} 条" -f $lastCompletedNumber)
        Write-Host ("自动记录结果   : {0}" -f $automaticStateText)
        Write-Host ("剩余评论数量   : {0} 条" -f $remainingCount)
        if ($skipProgressPrompt) {
            Write-Host '已选择“一键使用上次配置”，将直接采用自动记录进度。' -ForegroundColor Green
        }
        else {
            Write-Host '如果记录正确，直接回车继续。'
            Write-Host '如果记录不准确，请输入“上次最后成功发送到的评论编号”（可输入 0）。'
        }
        Write-Host '================================================' -ForegroundColor Cyan

        if (-not $skipProgressPrompt) {
            while ($true) {
                $progressInput = Read-TextWithEscape '上次最后成功发送到第几条'
                if ([string]::IsNullOrWhiteSpace($progressInput)) {
                    break
                }

                $manualCompletedNumber = -1
                if ([int]::TryParse($progressInput, [ref]$manualCompletedNumber) -and
                    $manualCompletedNumber -ge 0 -and
                    $manualCompletedNumber -le $EndNumber) {
                    $lastCompletedNumber = $manualCompletedNumber
                    $StartNumber = $manualCompletedNumber + 1
                    if ($TopicCount -gt 0) {
                        $commentOffset = [Math]::Max(
                            0,
                            $StartNumber - $scheduleStartNumber
                        )
                        $resumeTopicIndex = (
                            [Math]::Floor($commentOffset / $scheduleCommentsPerTopic) %
                            $TopicCount
                        )
                    }
                    break
                }
                Write-Warning "请输入 0-$EndNumber 之间的整数。"
            }
        }

        if ($StartNumber -le $EndNumber) {
            Write-Host (
                '本次将从第 {0} 条开始，剩余 {1} 条。' -f
                $StartNumber,
                ($EndNumber - $StartNumber + 1)
            ) -ForegroundColor Green
        }
    }

    if ($StartNumber -gt $EndNumber) {
        Write-Host ''
        Write-Host '================ 本批次已全部完成 ================' -ForegroundColor Green
        Write-Host ("已完成评论范围：第 {0} 条 - 第 {1} 条" -f
            $scheduleStartNumber,
            $EndNumber)
        Write-Host ("最后成功评论  ：第 {0} 条" -f $lastCompletedNumber)
        Write-Host '程序没有发生崩溃，也没有剩余评论需要发送。' -ForegroundColor Green
        Write-Host '如需重新发送，请先检查页面并使用“重置发送进度.cmd”。'
        Write-Host '================================================' -ForegroundColor Green
        while ($true) {
            $completedChoice = Read-TextWithEscape (
                '[1] 打开配置设置  [0] 或直接回车退出'
            )
            if ([string]::IsNullOrWhiteSpace($completedChoice) -or
                $completedChoice -eq '0') {
                break
            }
            if ($completedChoice -eq '1') {
                Open-ConfigurationSettings
                Write-Host '配置设置已关闭，请重新启动自动回复以应用新配置。' -ForegroundColor Green
                break
            }
            if ($completedChoice -match '^(c|C)$') {
                Open-ConfigurationSettings
                Write-Host '配置设置已关闭，请重新启动自动回复以应用新配置。' -ForegroundColor Green
                break
            }
            Write-Warning '请输入 1、C 或 0。'
        }
        return
    }
    $script:InitialTopicIndex = [int](
        [Math]::Max(
            0,
            $resumeTopicIndex % [Math]::Max(1, $TopicCount)
        )
    )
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
            if ($TopicCount -gt 0 -and $scheduleCommentsPerTopic -ge 1) {
                $previewTopicIndex = (
                    [Math]::Floor(
                        ($i - $scheduleStartNumber) / $scheduleCommentsPerTopic
                    ) % $TopicCount
                )
                '{0:D2}. [话题 {1}/{2}] [{3,2}] {4}' -f
                    $i,
                    ($previewTopicIndex + 1),
                    $TopicCount,
                    $replies[$i - 1].Length,
                    $replies[$i - 1]
            }
            else {
                '{0:D2}. [{1,2}] {2}' -f $i, $replies[$i - 1].Length, $replies[$i - 1]
            }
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
    public static extern int GetWindowLong(IntPtr hWnd, int index);

    [DllImport("user32.dll")]
    public static extern int SetWindowLong(IntPtr hWnd, int index, int newStyle);

    [DllImport("user32.dll")]
    public static extern bool SetLayeredWindowAttributes(
        IntPtr hWnd,
        uint colorKey,
        byte alpha,
        uint flags
    );

    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(
        IntPtr hWnd,
        IntPtr insertAfter,
        int x,
        int y,
        int width,
        int height,
        uint flags
    );

    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hWnd, int x, int y, int width, int height, bool repaint);

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT rectangle);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern IntPtr WindowFromPoint(POINT point);

    [DllImport("user32.dll")]
    public static extern IntPtr GetAncestor(IntPtr hWnd, uint flags);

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

    public static void ApplyTopmostOverlay(IntPtr hwnd, byte opacity)
    {
        const int GwlExStyle = -20;
        const int WsExTransparent = 0x00000020;
        const int WsExLayered = 0x00080000;
        const int WsExNoActivate = 0x08000000;
        const uint LwaAlpha = 0x00000002;
        const uint SwpNoSize = 0x0001;
        const uint SwpNoMove = 0x0002;
        const uint SwpNoActivate = 0x0010;

        int style = GetWindowLong(hwnd, GwlExStyle);
        SetWindowLong(
            hwnd,
            GwlExStyle,
            style | WsExLayered | WsExTransparent | WsExNoActivate
        );
        SetLayeredWindowAttributes(hwnd, 0, opacity, LwaAlpha);
        SetWindowPos(
            hwnd,
            new IntPtr(-1),
            0,
            0,
            0,
            0,
            SwpNoSize | SwpNoMove | SwpNoActivate
        );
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
    Write-Host $line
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
        [int]$Attempt = 0,
        [int]$TopicIndex = 0,
        [int]$TopicCount = 0,
        [int]$CommentsPerTopic = 0,
        [int]$ScheduleStartNumber = 0
    )

    $state = [pscustomobject]@{
        TaskHash   = $taskHash
        NextNumber = $NextNumber
        Status     = $Status
        CurrentNumber = $CurrentNumber
        Attempt    = $Attempt
        TopicIndex = $TopicIndex
        TopicCount = $TopicCount
        CommentsPerTopic = $CommentsPerTopic
        ScheduleStartNumber = $ScheduleStartNumber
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
                $window.Current.ClassName -like $BrowserWindowClassName) {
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
    $urlMatchedWindow = $null
    $targetUri = $null
    if (-not [string]::IsNullOrWhiteSpace($script:ActiveTopicUrl)) {
        try {
            $targetUri = [Uri]$script:ActiveTopicUrl
        }
        catch {
        }
    }

    foreach ($window in $windows) {
        try {
            if ($window.Current.ClassName -notlike $BrowserWindowClassName) {
                continue
            }
            if (-not [string]::IsNullOrWhiteSpace($RecognizerWindowTitleLike) -and
                $window.Current.Name -like $RecognizerWindowTitleLike) {
                continue
            }

            if (-not [string]::IsNullOrWhiteSpace($TargetWindowTitleLike) -and
                $window.Current.Name -like $TargetWindowTitleLike) {
                $script:TargetWindowHandle = [IntPtr]$window.Current.NativeWindowHandle
                return $window
            }

            $address = Get-WindowAddress -Window $window
            if ([string]::IsNullOrWhiteSpace($address)) {
                continue
            }

            if ($null -eq $fallback) {
                $fallback = $window
            }

            if ($null -ne $targetUri) {
                try {
                    $currentUri = [Uri]$address
                    if ($currentUri.Host -eq $targetUri.Host) {
                        $urlMatchedWindow = $window
                    }
                }
                catch {
                }
            }
        }
        catch {
            # Ignore windows that close while they are being checked.
        }
    }

    $selectedWindow = if ($urlMatchedWindow) { $urlMatchedWindow } else { $fallback }
    if ($selectedWindow) {
        $script:TargetWindowHandle = [IntPtr]$selectedWindow.Current.NativeWindowHandle
        return $selectedWindow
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

    [void](Activate-Window -Window $TargetWindow)
    $addressBar = Wait-ById -Root $TargetWindow -AutomationId $AddressBarAutomationId
    Click-Element -Element $addressBar -Window $TargetWindow
    [DesktopNative]::CtrlA()
    Set-ClipboardText $Url
    [DesktopNative]::CtrlV()
    [DesktopNative]::PressEnter()
    Wait-WithEscapeCheck -Milliseconds 4000
}

function Activate-Window {
    param([Parameter(Mandatory)]$Window)

    $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
    if ($hwnd -eq [IntPtr]::Zero -or -not [DesktopNative]::IsWindow($hwnd)) {
        throw '目标窗口已关闭或窗口句柄无效。'
    }

    [void][DesktopNative]::ShowWindow($hwnd, 9)
    [void][DesktopNative]::BringWindowToTop($hwnd)
    [void][DesktopNative]::SetForegroundWindow($hwnd)

    for ($attempt = 1; $attempt -le 10; $attempt++) {
        Wait-WithEscapeCheck -Milliseconds 120
        if ([DesktopNative]::GetForegroundWindow() -eq $hwnd) {
            return $true
        }
        [void][DesktopNative]::BringWindowToTop($hwnd)
        [void][DesktopNative]::SetForegroundWindow($hwnd)
        if ($attempt -ge 3) {
            [DesktopNative]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
            [void][DesktopNative]::SetForegroundWindow($hwnd)
            [DesktopNative]::keybd_event(0x12, 0, [DesktopNative]::KeyUp, [UIntPtr]::Zero)
        }
    }

    return $false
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

function Get-RootWindowAtPoint {
    param(
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y
    )

    $point = New-Object DesktopNative+POINT
    $point.X = $X
    $point.Y = $Y
    $hitWindow = [DesktopNative]::WindowFromPoint($point)
    if ($hitWindow -eq [IntPtr]::Zero) {
        return [IntPtr]::Zero
    }

    $rootWindow = [DesktopNative]::GetAncestor($hitWindow, 2)
    if ($rootWindow -ne [IntPtr]::Zero) {
        return $rootWindow
    }
    return $hitWindow
}

function Test-PointHitsWindow {
    param(
        [Parameter(Mandatory)][IntPtr]$WindowHandle,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y
    )

    return (Get-RootWindowAtPoint -X $X -Y $Y) -eq $WindowHandle
}

function Click-Safely {
    param(
        [Parameter(Mandatory)]$Window,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y,
        [string]$Operation = '页面控件'
    )

    $targetHandle = [IntPtr]$Window.Current.NativeWindowHandle
    $activated = Activate-Window -Window $Window
    Assert-PointInsideWindow -Window $Window -X $X -Y $Y
    $consoleHandle = [DesktopNative]::GetConsoleWindow()
    $consoleTemporarilyHidden = $false

    if (-not $activated -and
        -not (Test-PointHitsWindow -WindowHandle $targetHandle -X $X -Y $Y)) {
        $hitWindow = Get-RootWindowAtPoint -X $X -Y $Y
        if ($consoleHandle -ne [IntPtr]::Zero -and $hitWindow -eq $consoleHandle) {
            [void][DesktopNative]::ShowWindow($consoleHandle, 0)
            $consoleTemporarilyHidden = $true
            Start-Sleep -Milliseconds 80
        }

        if (-not (Test-PointHitsWindow -WindowHandle $targetHandle -X $X -Y $Y)) {
            if ($consoleTemporarilyHidden) {
                [void][DesktopNative]::ShowWindow($consoleHandle, 9)
            }
            throw '目标窗口未在前台，且点击坐标没有命中目标窗口，已取消点击。'
        }
    }

    try {
        [DesktopNative]::Click($X, $Y)
        Start-Sleep -Milliseconds 180
        if ([DesktopNative]::GetForegroundWindow() -ne $targetHandle) {
            throw '点击后目标窗口仍未获得前台焦点，已停止后续输入。'
        }
    }
    finally {
        if ($consoleTemporarilyHidden) {
            [void][DesktopNative]::ShowWindow($consoleHandle, 9)
            $opacity = [byte][Math]::Round(
                255 * ($ConsoleOverlayOpacityPercent / 100.0)
            )
            [DesktopNative]::ApplyTopmostOverlay($consoleHandle, $opacity)
        }
    }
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
    $consoleHandle = [DesktopNative]::GetConsoleWindow()
    $consoleHeight = [Math]::Min($ConsoleOverlayHeightPixels, $area.Height)
    $consoleWidth = [int][Math]::Round(
        $area.Width * ($ConsoleOverlayWidthPercent / 100.0)
    )
    $consoleLeft = $area.Left + [int](($area.Width - $consoleWidth) / 2)
    $consoleTop = $area.Top + $ConsoleOverlayTopPixels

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
    if ($consoleHandle -ne [IntPtr]::Zero -and
        [DesktopNative]::IsWindow($consoleHandle)) {
        [void][DesktopNative]::ShowWindow($consoleHandle, 9)
        [void][DesktopNative]::MoveWindow(
            $consoleHandle,
            $consoleLeft,
            $consoleTop,
            $consoleWidth,
            $consoleHeight,
            $true
        )
        $opacity = [byte][Math]::Round(
            255 * ($ConsoleOverlayOpacityPercent / 100.0)
        )
        [DesktopNative]::ApplyTopmostOverlay($consoleHandle, $opacity)
    }
    Wait-WithEscapeCheck -Milliseconds 600
}

function Invoke-StartupSelfCheck {
    param([string]$Url)

    $lastError = ''
    for ($attempt = 1; $attempt -le $StartupSelfCheckAttempts; $attempt++) {
        try {
            $targetWindow = Get-TargetWindowElement
            Navigate-TargetTopic -TargetWindow $targetWindow -Url $Url
            $recognizerWindow = Get-RecognizerWindowElement
            Arrange-WorkflowWindows `
                -TargetWindow $targetWindow `
                -RecognizerWindow $recognizerWindow
            Scroll-ToForm -TargetWindow $targetWindow

            [void](Wait-ById `
                -Root $targetWindow `
                -AutomationId $CaptchaImageAutomationId `
                -TimeoutSeconds 6)
            [void](Wait-ById `
                -Root $targetWindow `
                -AutomationId $CaptchaInputAutomationId `
                -TimeoutSeconds 6)
            [void](Wait-ById `
                -Root $targetWindow `
                -AutomationId $SubmitButtonAutomationId `
                -TimeoutSeconds 6)
            [void](Get-FormEditorPoint -TargetWindow $targetWindow)

            Write-Log (
                '启动自检通过：目标网页、识图窗口和回复表单均可用（第 {0} 次）。' -f
                $attempt
            )
            return [pscustomobject]@{
                TargetWindow     = $targetWindow
                RecognizerWindow = $recognizerWindow
            }
        }
        catch {
            if ($_.Exception.Data['StopWorkflow'] -eq $true) {
                throw
            }

            $lastError = $_.Exception.Message
            Write-Log (
                '启动自检第 {0}/{1} 次失败：{2}' -f
                $attempt,
                $StartupSelfCheckAttempts,
                $lastError
            )
            if ($attempt -lt $StartupSelfCheckAttempts) {
                Write-Host (
                    '等待 {0} 秒后自动重新检查...' -f
                    $StartupSelfCheckRetrySeconds
                ) -ForegroundColor Yellow
                Wait-WithEscapeCheck -Milliseconds (
                    $StartupSelfCheckRetrySeconds * 1000
                )
            }
        }
    }

    throw "启动自检失败，已自动重试 $StartupSelfCheckAttempts 次：$lastError"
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
        Assert-WorkflowNotStopped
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

    [void](Activate-Window -Window $TargetWindow)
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
    Wait-WithEscapeCheck -Milliseconds 700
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
    $rows = @(
        foreach ($element in $textElements) {
            try {
                $name = $element.Current.Name.Trim()
                if (-not $name -or $name.Length -gt 200) {
                    continue
                }
                $rectangle = $element.Current.BoundingRectangle
                [pscustomobject]@{
                    Text = $name
                    Y    = $rectangle.Y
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

function Convert-RecognizerResponseToCode {
    param([Parameter(Mandatory)][string]$RawText)

    $normalized = $RawText.Normalize(
        [System.Text.NormalizationForm]::FormKC
    ).ToUpperInvariant()
    $normalized = [regex]::Replace($normalized, '\s+', '')
    $normalized = $normalized.Replace('>', '7').Replace('<', '7')
    $normalized = $normalized.Replace('!', '1').Replace('|', '1')

    $ignoredTokens = @('CODE', 'THIS', 'THAT', 'WITH', 'FROM', 'IMAGE', 'TEXT')
    $matches = [regex]::Matches(
        $normalized,
        '(?<![A-Z0-9])[A-Z0-9]{4}(?![A-Z0-9])'
    )
    foreach ($match in $matches) {
        if ($ignoredTokens -notcontains $match.Value) {
            return $match.Value
        }
    }

    $alphanumeric = [regex]::Replace($normalized, '[^A-Z0-9]', '')
    if ($alphanumeric.Length -eq 4 -and
        $ignoredTokens -notcontains $alphanumeric) {
        return $alphanumeric
    }

    throw "识图 AI 返回内容无法转换为四位验证码：$RawText"
}

function Test-RecognizerResponseCandidate {
    param([Parameter(Mandatory)][string]$Text)

    $value = $Text.Trim()
    if ([string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 120) {
        return $false
    }
    if ($value -match '^(今天|昨天|前天|上午|下午|晚上|凌晨)?\s*\d{1,2}:\d{2}') {
        return $false
    }
    if ($value -match '^\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}') {
        return $false
    }
    if ($value -match '^(图片|发送|上传|复制|重新生成|停止生成)') {
        return $false
    }
    return $value -match '[A-Za-z0-9>!＜＜＞|]'
}

function Get-RecognizerCode {
    param(
        [Parameter(Mandatory)]$RecognizerWindow,
        [Parameter(Mandatory)]$BeforeCounts,
        [int]$TimeoutSeconds = 30
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        Wait-WithEscapeCheck -Milliseconds 500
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

        $response = $newResponses |
            Where-Object {
                Test-RecognizerResponseCandidate -Text $_.Text
            } |
            Sort-Object Y |
            Select-Object -Last 1
        if ($response) {
            Wait-WithEscapeCheck -Milliseconds 700
            $settledSnapshot = Get-RecognizerCodeSnapshot `
                -RecognizerWindow $RecognizerWindow
            $settledResponses = @(
                $settledSnapshot.Rows |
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
            $settledResponse = $settledResponses |
                Where-Object {
                    Test-RecognizerResponseCandidate -Text $_.Text
                } |
                Sort-Object Y |
                Select-Object -Last 1
            if ($settledResponse) {
                $response = $settledResponse
            }

            $candidateRows = @(
                if ($settledResponses) {
                    $settledResponses
                }
                else {
                    $newResponses
                }
            ) |
                Where-Object {
                    Test-RecognizerResponseCandidate -Text $_.Text
                } |
                Sort-Object Y -Descending

            $conversionErrors = @()
            foreach ($candidate in $candidateRows) {
                try {
                    $rawText = $candidate.Text.Trim()
                    $code = Convert-RecognizerResponseToCode -RawText $rawText
                    Write-Log "识图原始结果：$rawText；规范化结果：$code"
                    return $code
                }
                catch {
                    $conversionErrors += $_.Exception.Message
                }
            }

            if ($conversionErrors.Count -gt 0) {
                throw (
                    '识图 AI 返回了无法转换的文本：' +
                    (($candidateRows | ForEach-Object { $_.Text }) -join ' | ')
                )
            }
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
    [void](Activate-Window -Window $recognizer)
    Focus-RecognizerInput -RecognizerWindow $recognizer
    [DesktopNative]::CtrlV()
    Wait-WithEscapeCheck -Milliseconds $RecognizerSendDelayMilliseconds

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
    Wait-WithEscapeCheck -Milliseconds 300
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
    Wait-WithEscapeCheck -Milliseconds 150
    Click-Element -Element $submitButton -Window $TargetWindow
}

function Refresh-CaptchaImage {
    param([Parameter(Mandatory)]$TargetWindow)

    $captcha = Wait-ById `
        -Root $TargetWindow `
        -AutomationId $CaptchaImageAutomationId
    Click-Element -Element $captcha -Window $TargetWindow
    Wait-WithEscapeCheck -Milliseconds 1000
    Write-Log '识图失败，已刷新验证码图片，等待下一次识别。'
}

function Test-ReplyVisible {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text
    )

    $normalizedText = [regex]::Replace($Text.Trim(), '\s', '')
    $elementTypes = @(
        [System.Windows.Automation.ControlType]::Text,
        [System.Windows.Automation.ControlType]::Hyperlink
    )

    foreach ($elementType in $elementTypes) {
        $elements = Find-ByControlType -Root $TargetWindow -ControlType $elementType
        foreach ($element in $elements) {
            try {
                $name = [regex]::Replace($element.Current.Name.Trim(), '\s', '')
                if ($name -eq $normalizedText) {
                    return $true
                }
                if ($name.Length -ge $normalizedText.Length -and
                    $name.Length -le $normalizedText.Length + 40 -and
                    $name.Contains($normalizedText)) {
                    return $true
                }
            }
            catch {
            }
        }
    }
    return $false
}

function Get-FormError {
    param([Parameter(Mandatory)]$TargetWindow)

    $errorElement = Find-ById -Root $TargetWindow -AutomationId $FormErrorAutomationId
    if ($errorElement) {
        try {
            $configuredError = $errorElement.Current.Name.Trim()
            if (-not $errorElement.Current.IsOffscreen -and
                -not [string]::IsNullOrWhiteSpace($configuredError)) {
                return $configuredError
            }
        }
        catch {
        }
    }

    $anchor = Find-ById -Root $TargetWindow -AutomationId $CaptchaInputAutomationId
    $anchorRectangle = $null
    if ($anchor) {
        try {
            $anchorRectangle = $anchor.Current.BoundingRectangle
        }
        catch {
        }
    }

    $texts = Find-ByControlType -Root $TargetWindow -ControlType ([System.Windows.Automation.ControlType]::Text)
    foreach ($element in $texts) {
        try {
            if ($element.Current.IsOffscreen) {
                continue
            }

            $name = $element.Current.Name.Trim()
            if ([string]::IsNullOrWhiteSpace($name) -or
                $name -notmatch $FormErrorTextRegex) {
                continue
            }

            if ($null -ne $anchorRectangle) {
                $rectangle = $element.Current.BoundingRectangle
                if ($rectangle.IsEmpty -or
                    $rectangle.Bottom -lt ($anchorRectangle.Top - 90) -or
                    $rectangle.Top -gt ($anchorRectangle.Bottom + 90) -or
                    $rectangle.Right -lt ($anchorRectangle.Left - 350) -or
                    $rectangle.Left -gt ($anchorRectangle.Right + 200)) {
                    continue
                }
            }

            return $name
        }
        catch {
        }
    }

    return ''
}

function Navigate-ToLastReplyPage {
    param([Parameter(Mandatory)]$TargetWindow)

    $pageLinks = @()
    $hyperlinks = Find-ByControlType `
        -Root $TargetWindow `
        -ControlType ([System.Windows.Automation.ControlType]::Hyperlink)
    foreach ($element in $hyperlinks) {
        try {
            $name = $element.Current.Name.Trim()
            if ($name -match '^\d{1,4}$' -and
                -not $element.Current.IsOffscreen -and
                $element.Current.IsEnabled) {
                $pageLinks += [pscustomobject]@{
                    Number  = [int]$name
                    Element = $element
                }
            }
        }
        catch {
        }
    }

    if ($pageLinks.Count -eq 0) {
        return $false
    }

    $lastLink = $pageLinks | Sort-Object Number -Descending | Select-Object -First 1
    $largestVisiblePage = $lastLink.Number
    $texts = Find-ByControlType `
        -Root $TargetWindow `
        -ControlType ([System.Windows.Automation.ControlType]::Text)
    foreach ($element in $texts) {
        try {
            $name = $element.Current.Name.Trim()
            if ($name -match '^\d{1,4}$' -and
                -not $element.Current.IsOffscreen) {
                $largestVisiblePage = [Math]::Max($largestVisiblePage, [int]$name)
            }
        }
        catch {
        }
    }

    # When the current page number is rendered as text, it is usually the last page.
    if ($largestVisiblePage -gt $lastLink.Number) {
        return $false
    }

    try {
        $invokePattern = $null
        if ($lastLink.Element.TryGetCurrentPattern(
            [System.Windows.Automation.InvokePattern]::Pattern,
            [ref]$invokePattern
        )) {
            $invokePattern.Invoke()
        }
        else {
            if ($lastLink.Element.Current.IsOffscreen) {
                return $false
            }
            Click-Element -Element $lastLink.Element -Window $TargetWindow
        }
        Wait-WithEscapeCheck -Milliseconds 2000
        Write-Log "已跳转到已验证评论的最后一页（第 $($lastLink.Number) 页）。"
        return $true
    }
    catch {
        return $false
    }
}

function Wait-ReplyOutcome {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][string]$Text,
        [string]$PreviousError = '',
        [int]$TimeoutSeconds = 30
    )

    # Allow the page to finish its submit request before reading stale errors.
    Wait-WithEscapeCheck -Milliseconds 1500
    $startedAt = Get-Date
    $deadline = $startedAt.AddSeconds($TimeoutSeconds)
    $nextPageRefreshAt = $startedAt.AddSeconds(4)
    $pageRefreshCount = 0
    $lastError = ''

    do {
        $visible = Test-ReplyVisible -TargetWindow $TargetWindow -Text $Text
        if ($visible) {
            return [pscustomobject]@{
                Status = 'Success'
                Error  = ''
            }
        }

        $lastError = Get-FormError -TargetWindow $TargetWindow
        $elapsedSeconds = ((Get-Date) - $startedAt).TotalSeconds
        if ($lastError -and
            ($lastError -ne $PreviousError -or $elapsedSeconds -ge 8)) {
            return [pscustomobject]@{
                Status = 'Failed'
                Error  = $lastError
            }
        }

        if ($pageRefreshCount -lt 3 -and (Get-Date) -ge $nextPageRefreshAt) {
            try {
                $TargetWindow = Get-TargetWindowElement
                Scroll-ToForm -TargetWindow $TargetWindow
                [void](Navigate-ToLastReplyPage -TargetWindow $TargetWindow)
                Wait-WithEscapeCheck -Milliseconds 1000
            }
            catch {
            }
            $pageRefreshCount++
            $nextPageRefreshAt = (Get-Date).AddSeconds(8)
        }

        Wait-WithEscapeCheck -Milliseconds 500
    } while ((Get-Date) -lt $deadline)

    if ($lastError) {
        return [pscustomobject]@{
            Status = 'Failed'
            Error  = $lastError
        }
    }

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

function Assert-WorkflowNotStopped {
    $escapeState = [int][DesktopNative]::GetAsyncKeyState(0x1B)
    if (($escapeState -band 0x8000) -ne 0 -or ($escapeState -band 0x0001) -ne 0) {
        $stopException = [System.Exception]::new('用户按下 Esc，程序已结束。')
        $stopException.Data['StopWorkflow'] = $true
        throw $stopException
    }
}

function Wait-WithEscapeCheck {
    param([Parameter(Mandatory)][int]$Milliseconds)

    $deadline = (Get-Date).AddMilliseconds($Milliseconds)
    do {
        Assert-WorkflowNotStopped
        $remaining = [int][Math]::Ceiling(($deadline - (Get-Date)).TotalMilliseconds)
        if ($remaining -le 0) {
            break
        }
        Start-Sleep -Milliseconds ([Math]::Min(250, $remaining))
    } while ($true)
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
                Assert-WorkflowNotStopped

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
            Assert-WorkflowNotStopped
            if ($startedAt.Elapsed.TotalSeconds -ge $MaximumDurationSeconds -or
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
            Assert-WorkflowNotStopped
            if ([DesktopNative]::GetForegroundWindow() -ne $targetWindowHandle) {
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
                Wait-WithEscapeCheck -Milliseconds (
                    [Math]::Min($interval, $remainingMilliseconds)
                )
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

function Invoke-IdleActivityRound {
    param(
        [Parameter(Mandatory)]$TargetWindow,
        [Parameter(Mandatory)][int]$RoundNumber,
        [Parameter(Mandatory)][int]$RoundCount,
        [Parameter(Mandatory)][int]$MaximumDurationSeconds
    )

    $roundStartedAt = [System.Diagnostics.Stopwatch]::StartNew()
    $movementSeconds = 0
    $scrollSeconds = 0
    $interrupted = $false

    try {
        if ($EnableIdleMouseMove -and $MaximumDurationSeconds -ge 2) {
            $movementBudget = [Math]::Max(
                1,
                [int][Math]::Floor($MaximumDurationSeconds * 0.6)
            )
            $maximumMovement = [Math]::Min($IdleMouseMoveMaxSeconds, $movementBudget)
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
                    $interrupted = [bool]$movement.Interrupted
                    $movementEndText = if ($movement.Interrupted) {
                        '目标窗口失焦或坐标越界，提前结束'
                    }
                    else {
                        '正常结束并恢复原位置'
                    }
                    Write-Log (
                        '空闲活动第 {0}/{1} 组：光标随机移动 {2} 秒（计划 {3} 秒），{4}。' -f
                        $RoundNumber,
                        $RoundCount,
                        $movementSeconds,
                        $plannedMovement,
                        $movementEndText
                    )
                }
                catch {
                    if ($_.Exception.Data['StopWorkflow'] -eq $true) {
                        throw
                    }
                    $interrupted = $true
                    Write-Warning "第 $RoundNumber 组光标移动已跳过：$($_.Exception.Message)"
                }
            }
        }

        $remainingForScroll = [Math]::Max(
            0,
            $MaximumDurationSeconds - $roundStartedAt.Elapsed.TotalSeconds
        )
        if ($EnableIdleScroll -and -not $interrupted -and $remainingForScroll -ge 1) {
            $maximumScrollDuration = [Math]::Min(
                $IdleScrollMaxDurationSeconds,
                [int][Math]::Floor($remainingForScroll)
            )
            if ($maximumScrollDuration -ge 1) {
                try {
                    $scroll = Invoke-IdleMouseScroll `
                        -TargetWindow $TargetWindow `
                        -MaximumDurationSeconds $maximumScrollDuration
                    $scrollSeconds = [int]$scroll.ElapsedSeconds
                    $interrupted = [bool]$scroll.Interrupted
                    $scrollEndText = if ($scroll.Interrupted) {
                        '因窗口失焦或坐标越界而提前结束'
                    }
                    else {
                        '正常结束'
                    }
                    Write-Log (
                        '空闲活动第 {0}/{1} 组：滚轮 {2} 次（上滑 {3} 次、下滑 {4} 次，约 {5} 秒），{6}。' -f
                        $RoundNumber,
                        $RoundCount,
                        $scroll.Events,
                        $scroll.UpEvents,
                        $scroll.DownEvents,
                        $scrollSeconds,
                        $scrollEndText
                    )
                }
                catch {
                    if ($_.Exception.Data['StopWorkflow'] -eq $true) {
                        throw
                    }
                    $interrupted = $true
                    Write-Warning "第 $RoundNumber 组滚轮操作已跳过：$($_.Exception.Message)"
                }
            }
        }
    }
    finally {
        $roundStartedAt.Stop()
    }

    [pscustomobject]@{
        ElapsedSeconds = $roundStartedAt.Elapsed.TotalSeconds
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

    if (($EnableIdleMouseMove -or $EnableIdleScroll) -and $seconds -gt 1) {
        $plannedRounds = $script:RandomGenerator.Next(
            $IdleActivityRoundMin,
            $IdleActivityRoundMax + 1
        )
        Write-Log "本次等待将随机执行 $plannedRounds 组空闲活动。"

        for ($round = 1; $round -le $plannedRounds; $round++) {
            $remainingSeconds = $seconds - $waitStartedAt.Elapsed.TotalSeconds
            if ($remainingSeconds -le 1) {
                break
            }

            $roundsLeft = $plannedRounds - $round + 1
            $reservedSeconds = [Math]::Max(
                0,
                ($roundsLeft - 1) * ($IdleActivityPauseMinMilliseconds / 1000.0)
            )
            $roundBudget = [int][Math]::Floor(
                ($remainingSeconds - $reservedSeconds) / $roundsLeft
            )
            if ($roundBudget -lt 1) {
                break
            }

            $activity = Invoke-IdleActivityRound `
                -TargetWindow $TargetWindow `
                -RoundNumber $round `
                -RoundCount $plannedRounds `
                -MaximumDurationSeconds $roundBudget
            if ($activity.Interrupted) {
                break
            }

            if ($round -lt $plannedRounds) {
                $remainingMilliseconds = [int](
                    ($seconds * 1000) - $waitStartedAt.Elapsed.TotalMilliseconds
                )
                $futureRounds = $plannedRounds - $round
                $minimumReservedMilliseconds = (
                    $futureRounds * $IdleActivityPauseMinMilliseconds
                )
                $maximumPause = [Math]::Min(
                    $IdleActivityPauseMaxMilliseconds,
                    $remainingMilliseconds - $minimumReservedMilliseconds
                )
                if ($maximumPause -ge $IdleActivityPauseMinMilliseconds) {
                    $pauseMilliseconds = $script:RandomGenerator.Next(
                        $IdleActivityPauseMinMilliseconds,
                        $maximumPause + 1
                    )
                    Write-Log (
                        '空闲活动第 {0}/{1} 组结束，暂停 {2:0.0} 秒后执行下一组。' -f
                        $round,
                        $plannedRounds,
                        ($pauseMilliseconds / 1000.0)
                    )
                    Wait-WithEscapeCheck -Milliseconds $pauseMilliseconds
                }
            }
        }
    }

    $remainingMilliseconds = [int][Math]::Ceiling(
        ($seconds * 1000) - $waitStartedAt.Elapsed.TotalMilliseconds
    )
    if ($remainingMilliseconds -gt 0) {
        Wait-WithEscapeCheck -Milliseconds $remainingMilliseconds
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
if ($SelfCheckOnly) {
    $ready = Invoke-StartupSelfCheck -Url $TopicUrl
    Write-Host (
        '自检完成：目标窗口“{0}”，识图窗口“{1}”。' -f
        $ready.TargetWindow.Current.Name,
        $ready.RecognizerWindow.Current.Name
    ) -ForegroundColor Green
    return
}

if ($TestRecognizer) {
    $ready = Invoke-StartupSelfCheck -Url $TopicUrl
    $targetWindow = $ready.TargetWindow
    $recognizerWindow = $ready.RecognizerWindow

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
    '开始执行：第 {0} 条至第 {1} 条；话题 {2} 个，每个连续 {3} 条；成功间隔 {4}-{5} 秒，失败间隔 {6}-{7} 秒。' -f
    $StartNumber,
    $EndNumber,
    $TopicCount,
    $scheduleCommentsPerTopic,
    $IntervalMinSeconds,
    $IntervalMaxSeconds,
    $FailedDelayMinSeconds,
    $FailedDelayMaxSeconds
)
Write-Log '请保持 target page 与识图 AI 窗口已登录并取消最小化。'

try {
    $consecutiveFailures = 0
    $number = $StartNumber
    $topicIndex = $script:InitialTopicIndex
    Set-WorkflowStatus -CurrentNumber $null -Status '准备开始'

    while ($number -le $EndNumber) {
        $topicIndex = $topicIndex % $TopicCount
        $currentTopicUrl = $TopicUrls[$topicIndex]
        $batchStartNumber = $number
        $batchEndNumber = [Math]::Min(
            $EndNumber,
            $batchStartNumber + $scheduleCommentsPerTopic - 1
        )
        $script:ActiveTopicUrl = $currentTopicUrl

        $topicNumber = $topicIndex + 1
        $script:StatusTopicNumber = $topicNumber
        $script:StatusTopicCount = $TopicCount
        Set-WorkflowStatus `
            -CurrentNumber $batchStartNumber `
            -Status '正在自检'
        Write-Host (
            '正在处理话题 {0} / {1}：第 {2}-{3} 条评论' -f
            $topicNumber,
            $TopicCount,
            $batchStartNumber,
            $batchEndNumber
        ) -ForegroundColor Cyan
        Write-Log (
            '正在处理话题 {0}/{1}，本批评论第 {2}-{3} 条。' -f
            $topicNumber,
            $TopicCount,
            $batchStartNumber,
            $batchEndNumber
        )

        $ready = Invoke-StartupSelfCheck -Url $currentTopicUrl
        $targetWindow = $ready.TargetWindow

        for ($number = $batchStartNumber; $number -le $batchEndNumber; $number++) {
        Assert-WorkflowNotStopped
        $text = $replies[$number - 1]
        $success = $false
        $attempt = 0

        Set-WorkflowStatus -CurrentNumber $number -Status '开始处理'
        Write-Host (
            '当前进度：第 {0} / {1} 条' -f
            $number,
            $EndNumber
        ) -ForegroundColor Cyan
        Write-Log ("第 {0:D2} 条开始：{1}" -f $number, $text)

        while (-not $success) {
            $attempt++
            Set-WorkflowStatus -CurrentNumber $number -Status "第 $attempt 次尝试"
            $imagePath = Join-Path $env:TEMP ("captcha-{0:D2}-{1}.png" -f $number, $attempt)
            $failureMessage = $null
            try {
                Save-Progress `
                    -NextNumber $number `
                    -Status 'Processing' `
                    -CurrentNumber $number `
                    -Attempt $attempt `
                    -TopicIndex $topicIndex `
                    -TopicCount $TopicCount `
                    -CommentsPerTopic $scheduleCommentsPerTopic `
                    -ScheduleStartNumber $scheduleStartNumber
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
                Set-WorkflowStatus -CurrentNumber $number -Status '正在提交'
                [void](Activate-Window -Window $targetWindow)
                $previousError = Get-FormError -TargetWindow $targetWindow
                Save-Progress `
                    -NextNumber $number `
                    -Status 'Submitting' `
                    -CurrentNumber $number `
                    -Attempt $attempt `
                    -TopicIndex $topicIndex `
                    -TopicCount $TopicCount `
                    -CommentsPerTopic $scheduleCommentsPerTopic `
                    -ScheduleStartNumber $scheduleStartNumber
                Enter-CaptchaAndSubmit -TargetWindow $targetWindow -Code $code

                $targetWindow = Get-TargetWindowElement
                $outcome = Wait-ReplyOutcome `
                    -TargetWindow $targetWindow `
                    -Text $text `
                    -PreviousError $previousError `
                    -TimeoutSeconds $ReplyOutcomeTimeoutSeconds

                if ($outcome.Status -eq 'Success') {
                    $success = $true
                    $consecutiveFailures = 0
                    Set-WorkflowStatus -CurrentNumber $number -Status '发布成功'
                    Write-Log "第 $number 条发布成功。"
                    $nextTopicIndex = if ($number -eq $batchEndNumber -and
                        $number -lt $EndNumber) {
                        ($topicIndex + 1) % $TopicCount
                    }
                    else {
                        $topicIndex
                    }
                    Save-Progress `
                        -NextNumber ($number + 1) `
                        -Status 'Success' `
                        -CurrentNumber $number `
                        -Attempt $attempt `
                        -TopicIndex $nextTopicIndex `
                        -TopicCount $TopicCount `
                        -CommentsPerTopic $scheduleCommentsPerTopic `
                        -ScheduleStartNumber $scheduleStartNumber
                    break
                }

                if ($outcome.Status -eq 'Uncertain') {
                    $failureMessage = '提交结果不确定，自动重新发送本条'
                    Set-WorkflowStatus -CurrentNumber $number -Status '结果不确定，准备重发'
                    Write-Log "第 $number 条提交结果不确定，将自动重新发送本条。"
                    Save-Progress `
                        -NextNumber $number `
                        -Status 'RetryableFailure' `
                        -CurrentNumber $number `
                        -Attempt $attempt `
                        -TopicIndex $topicIndex `
                        -TopicCount $TopicCount `
                        -CommentsPerTopic $scheduleCommentsPerTopic `
                        -ScheduleStartNumber $scheduleStartNumber
                }
                else {
                    $failureMessage = $outcome.Error
                    Save-Progress `
                        -NextNumber $number `
                        -Status 'RetryableFailure' `
                        -CurrentNumber $number `
                        -Attempt $attempt `
                        -TopicIndex $topicIndex `
                        -TopicCount $TopicCount `
                        -CommentsPerTopic $scheduleCommentsPerTopic `
                        -ScheduleStartNumber $scheduleStartNumber
                }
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

                if ($RefreshCaptchaOnFailure -and
                    ([string]$failureMessage -match
                        '识图|验证码|无法转换|四位|格式无效')) {
                    try {
                        $targetWindow = Get-TargetWindowElement
                        Scroll-ToForm -TargetWindow $targetWindow
                        Refresh-CaptchaImage -TargetWindow $targetWindow
                    }
                    catch {
                        Write-Log "自动刷新验证码失败：$($_.Exception.Message)"
                    }
                }

                Set-WorkflowStatus -CurrentNumber $number -Status '等待后重试'
                Wait-RandomDelay `
                    -Minimum $FailedDelayMinSeconds `
                    -Maximum $FailedDelayMaxSeconds `
                    -Reason "第 $number 条发送失败" `
                    -TargetWindow $targetWindow
            }
        }

        if ($number -lt $EndNumber) {
            Set-WorkflowStatus -CurrentNumber $number -Status '已成功，等待下一条'
            Wait-RandomDelay `
                -Minimum $IntervalMinSeconds `
                -Maximum $IntervalMaxSeconds `
                -Reason "第 $number 条发布成功" `
                -TargetWindow $targetWindow
        }
        }
        Write-Log (
            '话题 {0}/{1} 本批完成：第 {2}-{3} 条。' -f
            $topicNumber,
            $TopicCount,
            $batchStartNumber,
            $batchEndNumber
        )
        $topicIndex = ($topicIndex + 1) % $TopicCount
    }

    Write-Log "全部完成：已处理到第 $EndNumber 条。"
    $script:StatusTopicNumber = 0
    Set-WorkflowStatus -CurrentNumber $EndNumber -Status '全部完成'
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
