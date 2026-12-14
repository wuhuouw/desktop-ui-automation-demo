#Requires -Version 5.1

[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$CommentsPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$programDirectory = Split-Path -Parent $PSCommandPath
$baseDirectory = Split-Path -Parent $programDirectory

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $baseDirectory 'Config\config.json'
}
if ([string]::IsNullOrWhiteSpace($CommentsPath)) {
    $CommentsPath = Join-Path $baseDirectory 'Config\comments.txt'
}
$commentsPath = $CommentsPath
$commentsExamplePath = Join-Path $baseDirectory 'Config\comments.example.txt'

function Read-WorkflowConfig {
    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        throw "配置文件不存在：$ConfigPath"
    }
    return Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Save-WorkflowConfig {
    param([Parameter(Mandatory)]$Config)

    $json = $Config | ConvertTo-Json -Depth 10
    $temporaryPath = "$ConfigPath.tmp"
    [System.IO.File]::WriteAllText(
        $temporaryPath,
        $json,
        [System.Text.UTF8Encoding]::new($false)
    )
    Move-Item -LiteralPath $temporaryPath -Destination $ConfigPath -Force
}

function Set-ConfigValue {
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value
    )

    if ($null -eq $Config.PSObject.Properties[$Name]) {
        Add-Member -InputObject $Config -MemberType NoteProperty -Name $Name -Value $Value
    }
    else {
        $Config.$Name = $Value
    }
}

function Read-IntegerValue {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][int]$Current,
        [Parameter(Mandatory)][int]$Minimum,
        [Parameter(Mandatory)][int]$Maximum
    )

    while ($true) {
        $raw = (Read-Host (
            '{0}（当前 {1}，范围 {2}-{3}，直接回车保留）' -f
            $Label,
            $Current,
            $Minimum,
            $Maximum
        )).Trim()
        if ([string]::IsNullOrWhiteSpace($raw)) {
            if ($Current -ge $Minimum -and $Current -le $Maximum) {
                return $Current
            }
            Write-Warning "当前值 $Current 不在 $Minimum-$Maximum 范围内，请输入新值。"
            continue
        }

        $value = 0
        if ([int]::TryParse($raw, [ref]$value) -and
            $value -ge $Minimum -and
            $value -le $Maximum) {
            return $value
        }
        Write-Warning "请输入 $Minimum 到 $Maximum 之间的整数。"
    }
}

function Read-DoubleValue {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][double]$Current,
        [Parameter(Mandatory)][double]$Minimum,
        [Parameter(Mandatory)][double]$Maximum
    )

    while ($true) {
        $raw = (Read-Host (
            '{0}（当前 {1}，范围 {2}-{3}，直接回车保留）' -f
            $Label,
            $Current,
            $Minimum,
            $Maximum
        )).Trim()
        if ([string]::IsNullOrWhiteSpace($raw)) {
            if ($Current -ge $Minimum -and $Current -le $Maximum) {
                return $Current
            }
            Write-Warning "当前值 $Current 不在 $Minimum-$Maximum 范围内，请输入新值。"
            continue
        }

        $value = 0.0
        if ([double]::TryParse($raw, [ref]$value) -and
            $value -ge $Minimum -and
            $value -le $Maximum) {
            return $value
        }
        Write-Warning "请输入 $Minimum 到 $Maximum 之间的数字。"
    }
}

function Read-BooleanValue {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][bool]$Current
    )

    $currentText = if ($Current) { '开启' } else { '关闭' }
    while ($true) {
        $raw = (Read-Host (
            '{0}（当前 {1}；Y 开启，N 关闭，直接回车保留）' -f
            $Label,
            $currentText
        )).Trim()
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return $Current
        }
        if ($raw -match '^(y|yes|是|开启|1)$') {
            return $true
        }
        if ($raw -match '^(n|no|否|关闭|0)$') {
            return $false
        }
        Write-Warning '请输入 Y 或 N。'
    }
}

function Read-TextValue {
    param(
        [Parameter(Mandatory)][string]$Label,
        [string]$Current = '',
        [bool]$AllowEmpty = $true
    )

    $display = if ([string]::IsNullOrWhiteSpace($Current)) { '空' } else { $Current }
    $emptyHint = if ($AllowEmpty) { '，输入 - 可清空' } else { '' }
    while ($true) {
        $raw = (Read-Host (
            '{0}（当前：{1}{2}；直接回车保留）' -f
            $Label,
            $display,
            $emptyHint
        )).Trim()
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return $Current
        }
        if ($raw -eq '-' -and $AllowEmpty) {
            return ''
        }
        if ([string]::IsNullOrWhiteSpace($raw) -and -not $AllowEmpty) {
            Write-Warning '此项不能为空。'
            continue
        }
        return $raw
    }
}

function Read-UrlValue {
    param([string]$Current = '')

    while ($true) {
        $value = Read-TextValue `
            -Label '目标话题网址' `
            -Current $Current `
            -AllowEmpty $true
        if ([string]::IsNullOrWhiteSpace($value) -or
            $value -match '^https?://') {
            return $value
        }
        Write-Warning '请输入以网络协议开头的完整目标地址。'
    }
}

function Read-RegexValue {
    param([string]$Current)

    while ($true) {
        $value = Read-TextValue `
            -Label '页面错误提示正则表达式' `
            -Current $Current `
            -AllowEmpty $false
        try {
            [void][regex]::new($value)
            return $value
        }
        catch {
            Write-Warning "正则表达式无效：$($_.Exception.Message)"
        }
    }
}

function Read-CommentLines {
    if (-not (Test-Path -LiteralPath $commentsPath)) {
        if (Test-Path -LiteralPath $commentsExamplePath) {
            Copy-Item -LiteralPath $commentsExamplePath -Destination $commentsPath
        }
        else {
            [System.IO.File]::WriteAllText(
                $commentsPath,
                '',
                [System.Text.UTF8Encoding]::new($false)
            )
        }
    }

    return @(
        Get-Content -LiteralPath $commentsPath -Encoding UTF8 |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_.Length -gt 0 -and -not $_.StartsWith('#') }
    )
}

function Save-CommentLines {
    param([string[]]$Lines)

    $output = @(
        '# 一行填写一条评论。'
        '# 空白行和以 # 开头的行会被忽略。'
        '# 每条评论限制为 15-25 字。'
    )
    if ($Lines.Count -gt 0) {
        $output += $Lines
    }

    [System.IO.File]::WriteAllLines(
        $commentsPath,
        $output,
        [System.Text.UTF8Encoding]::new($false)
    )
}

function Read-ValidCommentText {
    param([string]$Prompt = '请输入新评论')

    while ($true) {
        $text = (Read-Host $Prompt).Trim()
        if ($text.Length -ge 15 -and $text.Length -le 25) {
            return $text
        }
        Write-Warning "评论长度必须为 15-25 字，当前为 $($text.Length) 字。"
    }
}

function Edit-CommentsInConsole {
    while ($true) {
        $lines = @(Read-CommentLines)
        Write-Host ''
        Write-Host '================== 评论编辑 ==================' -ForegroundColor Cyan
        Write-Host ("当前评论数量：{0}" -f $lines.Count)
        Write-Host '[1] 查看全部评论'
        Write-Host '[2] 添加一条评论'
        Write-Host '[3] 连续添加多条评论'
        Write-Host '[4] 修改指定评论'
        Write-Host '[5] 删除指定评论'
        Write-Host '[6] 清空全部评论'
        Write-Host '[0] 返回配置菜单'
        Write-Host '===============================================' -ForegroundColor Cyan

        switch ((Read-Host '请选择评论操作').Trim()) {
            '1' {
                if ($lines.Count -eq 0) {
                    Write-Host '当前没有评论。' -ForegroundColor Yellow
                }
                else {
                    for ($index = 0; $index -lt $lines.Count; $index++) {
                        Write-Host (
                            '{0,3}. [{1,2}字] {2}' -f
                            ($index + 1),
                            $lines[$index].Length,
                            $lines[$index]
                        )
                    }
                }
            }
            '2' {
                $text = Read-ValidCommentText
                $lines += $text
                Save-CommentLines -Lines $lines
                Write-Host '评论已添加。' -ForegroundColor Green
            }
            '3' {
                $added = 0
                while ($true) {
                    $text = (Read-Host '输入评论；直接回车结束连续添加').Trim()
                    if ([string]::IsNullOrWhiteSpace($text)) {
                        break
                    }
                    if ($text.Length -lt 15 -or $text.Length -gt 25) {
                        Write-Warning "长度必须为 15-25 字，当前为 $($text.Length) 字。"
                        continue
                    }
                    $lines += $text
                    $added++
                    Save-CommentLines -Lines $lines
                    Write-Host ("已添加第 {0} 条。" -f $added) -ForegroundColor Green
                }
            }
            '4' {
                if ($lines.Count -eq 0) {
                    Write-Warning '当前没有可修改的评论。'
                    continue
                }
                $number = Read-IntegerValue `
                    -Label "要修改的评论编号（1-$($lines.Count)）" `
                    -Current 1 `
                    -Minimum 1 `
                    -Maximum $lines.Count
                Write-Host ("原评论：{0}" -f $lines[$number - 1])
                $lines[$number - 1] = Read-ValidCommentText -Prompt '请输入修改后的评论'
                Save-CommentLines -Lines $lines
                Write-Host '评论已修改。' -ForegroundColor Green
            }
            '5' {
                if ($lines.Count -eq 0) {
                    Write-Warning '当前没有可删除的评论。'
                    continue
                }
                $number = Read-IntegerValue `
                    -Label "要删除的评论编号（1-$($lines.Count)）" `
                    -Current 1 `
                    -Minimum 1 `
                    -Maximum $lines.Count
                Write-Host ("将删除：{0}" -f $lines[$number - 1])
                $confirm = (Read-Host '确认删除请输入 Y').Trim()
                if ($confirm -match '^(y|yes|是)$') {
                    $remaining = @(
                        for ($index = 0; $index -lt $lines.Count; $index++) {
                            if ($index -ne ($number - 1)) {
                                $lines[$index]
                            }
                        }
                    )
                    Save-CommentLines -Lines $remaining
                    Write-Host '评论已删除。' -ForegroundColor Green
                }
            }
            '6' {
                if ($lines.Count -eq 0) {
                    Write-Warning '当前没有评论。'
                    continue
                }
                Write-Host '此操作会删除全部评论。' -ForegroundColor Yellow
                $confirm = (Read-Host '确认清空请输入 DELETE').Trim()
                if ($confirm -eq 'DELETE') {
                    Save-CommentLines -Lines @()
                    Write-Host '全部评论已清空。' -ForegroundColor Green
                }
            }
            '0' {
                return
            }
            default {
                Write-Warning '请输入 0-6 之间的选项。'
            }
        }
        Start-Sleep -Milliseconds 500
    }
}

function Show-ConfigurationSummary {
    param([Parameter(Mandatory)]$Config)

    $mouseState = if ($Config.EnableIdleMouseMove) { '开启' } else { '关闭' }
    $scrollState = if ($Config.EnableIdleScroll) { '开启' } else { '关闭' }
    $commentCount = @(Read-CommentLines).Count

    Write-Host ''
    Write-Host '================== 自动回复配置 ==================' -ForegroundColor Cyan
    Write-Host ("评论文件       : {0} 条" -f $commentCount)
    Write-Host ("评论范围       : 第 {0} 条 - 第 {1} 条" -f
        $Config.StartNumber,
        $Config.EndNumber)
    Write-Host ("成功等待       : {0}-{1} 秒" -f
        $Config.IntervalMinSeconds,
        $Config.IntervalMaxSeconds)
    Write-Host ("失败重试       : {0}-{1} 秒，最多连续 {2} 次" -f
        $Config.FailedDelayMinSeconds,
        $Config.FailedDelayMaxSeconds,
        $Config.MaxConsecutiveFailures)
    Write-Host ("多话题调度     : 准备输入 {0} 个网址，每个连续 {1} 条" -f
        $Config.TopicUrlCount,
        $Config.CommentsPerTopic)
    $refreshCaptchaText = if ($Config.RefreshCaptchaOnFailure) { '开启' } else { '关闭' }
    Write-Host ("识图失败刷新   : {0}" -f $refreshCaptchaText)
    Write-Host ("空闲活动       : 光标{0}，滚轮{1}，每组间隔 {2}-{3} 秒" -f
        $mouseState,
        $scrollState,
        ($Config.IdleActivityPauseMinMilliseconds / 1000.0),
        ($Config.IdleActivityPauseMaxMilliseconds / 1000.0))
    Write-Host ("CMD 覆盖层     : 宽 {0}%，高 {1}px，透明度 {2}%" -f
        $Config.ConsoleOverlayWidthPercent,
        $Config.ConsoleOverlayHeightPixels,
        $Config.ConsoleOverlayOpacityPercent)
    Write-Host '==================================================' -ForegroundColor Cyan
    Write-Host '[1] 评论范围'
    Write-Host '[2] 成功等待时间'
    Write-Host '[3] 失败重试时间与次数'
    Write-Host '[4] 光标移动设置'
    Write-Host '[5] 滚轮滚动设置'
    Write-Host '[6] 多组空闲活动'
    Write-Host '[7] 识图等待与结果确认'
    Write-Host '[8] CMD 覆盖层'
    Write-Host '[9] 编辑评论（在 CMD 内操作）'
    Write-Host '[10] 多话题、网址与窗口识别'
    Write-Host '[11] 页面控件 Automation ID'
    Write-Host '[12] 回复表单与错误文字'
    Write-Host '[13] 识图输入控件'
    Write-Host '[14] 启动自检'
    Write-Host '[15] 兼容与测试参数'
    Write-Host '[16] 直接编辑原始 config.json'
    Write-Host '[0] 保存并退出'
    Write-Host '==================================================' -ForegroundColor Cyan
}

$config = Read-WorkflowConfig

:mainMenu while ($true) {
    Show-ConfigurationSummary -Config $config
    $choice = (Read-Host '请选择要配置的项目').Trim()

    switch ($choice) {
        '1' {
            $start = Read-IntegerValue `
                -Label '起始评论编号' `
                -Current $config.StartNumber `
                -Minimum 1 `
                -Maximum 500
            $end = Read-IntegerValue `
                -Label '结束评论编号' `
                -Current $config.EndNumber `
                -Minimum $start `
                -Maximum 500
            Set-ConfigValue -Config $config -Name 'StartNumber' -Value $start
            Set-ConfigValue -Config $config -Name 'EndNumber' -Value $end
        }
        '2' {
            $minimum = Read-IntegerValue `
                -Label '成功发布后的最短等待秒数' `
                -Current $config.IntervalMinSeconds `
                -Minimum 20 `
                -Maximum 600
            $maximum = Read-IntegerValue `
                -Label '成功发布后的最长等待秒数' `
                -Current $config.IntervalMaxSeconds `
                -Minimum $minimum `
                -Maximum 600
            Set-ConfigValue -Config $config -Name 'IntervalMinSeconds' -Value $minimum
            Set-ConfigValue -Config $config -Name 'IntervalMaxSeconds' -Value $maximum
        }
        '3' {
            $minimum = Read-IntegerValue `
                -Label '失败后的最短重试秒数' `
                -Current $config.FailedDelayMinSeconds `
                -Minimum 1 `
                -Maximum 600
            $maximum = Read-IntegerValue `
                -Label '失败后的最长重试秒数' `
                -Current $config.FailedDelayMaxSeconds `
                -Minimum $minimum `
                -Maximum 600
            $failures = Read-IntegerValue `
                -Label '最大连续失败次数' `
                -Current $config.MaxConsecutiveFailures `
                -Minimum 1 `
                -Maximum 500
            Set-ConfigValue -Config $config -Name 'FailedDelayMinSeconds' -Value $minimum
            Set-ConfigValue -Config $config -Name 'FailedDelayMaxSeconds' -Value $maximum
            Set-ConfigValue -Config $config -Name 'MaxConsecutiveFailures' -Value $failures
        }
        '4' {
            $enabled = Read-BooleanValue `
                -Label '等待期间移动光标' `
                -Current $config.EnableIdleMouseMove
            $minimum = Read-IntegerValue `
                -Label '每组光标移动最短秒数' `
                -Current $config.IdleMouseMoveMinSeconds `
                -Minimum 1 `
                -Maximum 60
            $maximum = Read-IntegerValue `
                -Label '每组光标移动最长秒数' `
                -Current $config.IdleMouseMoveMaxSeconds `
                -Minimum $minimum `
                -Maximum 60
            $margin = Read-IntegerValue `
                -Label '距离网页边缘的像素' `
                -Current $config.IdleMouseMoveMarginPixels `
                -Minimum 0 `
                -Maximum 200
            Set-ConfigValue -Config $config -Name 'EnableIdleMouseMove' -Value $enabled
            Set-ConfigValue -Config $config -Name 'IdleMouseMoveMinSeconds' -Value $minimum
            Set-ConfigValue -Config $config -Name 'IdleMouseMoveMaxSeconds' -Value $maximum
            Set-ConfigValue -Config $config -Name 'IdleMouseMoveMarginPixels' -Value $margin
        }
        '5' {
            $enabled = Read-BooleanValue `
                -Label '等待期间滚动滚轮' `
                -Current $config.EnableIdleScroll
            $minEvents = Read-IntegerValue `
                -Label '每组最少滚动次数' `
                -Current $config.IdleScrollMinEvents `
                -Minimum 1 `
                -Maximum 20
            $maxEvents = Read-IntegerValue `
                -Label '每组最多滚动次数' `
                -Current $config.IdleScrollMaxEvents `
                -Minimum $minEvents `
                -Maximum 20
            $minNotches = Read-IntegerValue `
                -Label '每次最少滚动格数' `
                -Current $config.IdleScrollMinNotches `
                -Minimum 1 `
                -Maximum 10
            $maxNotches = Read-IntegerValue `
                -Label '每次最多滚动格数' `
                -Current $config.IdleScrollMaxNotches `
                -Minimum $minNotches `
                -Maximum 10
            $maxDuration = Read-IntegerValue `
                -Label '每组滚轮操作最长秒数' `
                -Current $config.IdleScrollMaxDurationSeconds `
                -Minimum 1 `
                -Maximum 30
            $minInterval = Read-IntegerValue `
                -Label '滚动事件最短间隔毫秒' `
                -Current $config.IdleScrollMinIntervalMilliseconds `
                -Minimum 100 `
                -Maximum 5000
            $maxInterval = Read-IntegerValue `
                -Label '滚动事件最长间隔毫秒' `
                -Current $config.IdleScrollMaxIntervalMilliseconds `
                -Minimum $minInterval `
                -Maximum 5000
            Set-ConfigValue -Config $config -Name 'EnableIdleScroll' -Value $enabled
            Set-ConfigValue -Config $config -Name 'IdleScrollMinEvents' -Value $minEvents
            Set-ConfigValue -Config $config -Name 'IdleScrollMaxEvents' -Value $maxEvents
            Set-ConfigValue -Config $config -Name 'IdleScrollMinNotches' -Value $minNotches
            Set-ConfigValue -Config $config -Name 'IdleScrollMaxNotches' -Value $maxNotches
            Set-ConfigValue -Config $config -Name 'IdleScrollMaxDurationSeconds' -Value $maxDuration
            Set-ConfigValue -Config $config -Name 'IdleScrollMinIntervalMilliseconds' -Value $minInterval
            Set-ConfigValue -Config $config -Name 'IdleScrollMaxIntervalMilliseconds' -Value $maxInterval
        }
        '6' {
            $minRounds = Read-IntegerValue `
                -Label '每次等待最少活动组数' `
                -Current $config.IdleActivityRoundMin `
                -Minimum 1 `
                -Maximum 10
            $maxRounds = Read-IntegerValue `
                -Label '每次等待最多活动组数' `
                -Current $config.IdleActivityRoundMax `
                -Minimum $minRounds `
                -Maximum 10
            $minPause = Read-IntegerValue `
                -Label '组间最短暂停毫秒' `
                -Current $config.IdleActivityPauseMinMilliseconds `
                -Minimum 100 `
                -Maximum 10000
            $maxPause = Read-IntegerValue `
                -Label '组间最长暂停毫秒' `
                -Current $config.IdleActivityPauseMaxMilliseconds `
                -Minimum $minPause `
                -Maximum 10000
            Set-ConfigValue -Config $config -Name 'IdleActivityRoundMin' -Value $minRounds
            Set-ConfigValue -Config $config -Name 'IdleActivityRoundMax' -Value $maxRounds
            Set-ConfigValue -Config $config -Name 'IdleActivityPauseMinMilliseconds' -Value $minPause
            Set-ConfigValue -Config $config -Name 'IdleActivityPauseMaxMilliseconds' -Value $maxPause
        }
        '7' {
            $refreshCaptcha = Read-BooleanValue `
                -Label '识图失败后自动刷新验证码' `
                -Current $config.RefreshCaptchaOnFailure
            $recognizerTimeout = Read-IntegerValue `
                -Label '等待识图结果的最长秒数' `
                -Current $config.RecognizerTimeoutSeconds `
                -Minimum 5 `
                -Maximum 300
            $resultTimeout = Read-IntegerValue `
                -Label '提交后确认结果的秒数' `
                -Current $config.ReplyOutcomeTimeoutSeconds `
                -Minimum 5 `
                -Maximum 120
            $sendDelay = Read-IntegerValue `
                -Label '粘贴验证码图片后等待毫秒' `
                -Current $config.RecognizerSendDelayMilliseconds `
                -Minimum 200 `
                -Maximum 10000
            Set-ConfigValue -Config $config -Name 'RecognizerTimeoutSeconds' -Value $recognizerTimeout
            Set-ConfigValue -Config $config -Name 'ReplyOutcomeTimeoutSeconds' -Value $resultTimeout
            Set-ConfigValue -Config $config -Name 'RecognizerSendDelayMilliseconds' -Value $sendDelay
            Set-ConfigValue -Config $config -Name 'RefreshCaptchaOnFailure' -Value $refreshCaptcha
        }
        '8' {
            $width = Read-DoubleValue `
                -Label 'CMD 覆盖层宽度百分比' `
                -Current $config.ConsoleOverlayWidthPercent `
                -Minimum 30 `
                -Maximum 100
            $height = Read-IntegerValue `
                -Label 'CMD 覆盖层高度像素' `
                -Current $config.ConsoleOverlayHeightPixels `
                -Minimum 100 `
                -Maximum 600
            $top = Read-IntegerValue `
                -Label '距屏幕顶部像素' `
                -Current $config.ConsoleOverlayTopPixels `
                -Minimum 0 `
                -Maximum 500
            $opacity = Read-IntegerValue `
                -Label 'CMD 不透明度百分比' `
                -Current $config.ConsoleOverlayOpacityPercent `
                -Minimum 40 `
                -Maximum 100
            Set-ConfigValue -Config $config -Name 'ConsoleOverlayWidthPercent' -Value $width
            Set-ConfigValue -Config $config -Name 'ConsoleOverlayHeightPixels' -Value $height
            Set-ConfigValue -Config $config -Name 'ConsoleOverlayTopPixels' -Value $top
            Set-ConfigValue -Config $config -Name 'ConsoleOverlayOpacityPercent' -Value $opacity
        }
        '9' {
            Edit-CommentsInConsole
            continue mainMenu
        }
        '10' {
            $topicUrlCount = Read-IntegerValue `
                -Label '启动时准备输入的网址数量' `
                -Current $config.TopicUrlCount `
                -Minimum 1 `
                -Maximum 100
            $commentsPerTopic = Read-IntegerValue `
                -Label '每个话题连续发送的评论数量' `
                -Current $config.CommentsPerTopic `
                -Minimum 1 `
                -Maximum 500
            $topicUrl = Read-UrlValue -Current $config.TopicUrl
            $targetTitle = Read-TextValue `
                -Label '目标浏览器窗口标题关键词（留空自动选择）' `
                -Current $config.TargetWindowTitleLike `
                -AllowEmpty $true
            $recognizerTitle = Read-TextValue `
                -Label '识图窗口标题关键词（留空则启动时手动输入）' `
                -Current $config.RecognizerWindowTitleLike `
                -AllowEmpty $true
            $browserClass = Read-TextValue `
                -Label '浏览器窗口类名' `
                -Current $config.BrowserWindowClassName `
                -AllowEmpty $false
            $addressId = Read-TextValue `
                -Label '浏览器地址栏 Automation ID' `
                -Current $config.AddressBarAutomationId `
                -AllowEmpty $false
            Set-ConfigValue -Config $config -Name 'TopicUrlCount' -Value $topicUrlCount
            Set-ConfigValue -Config $config -Name 'CommentsPerTopic' -Value $commentsPerTopic
            Set-ConfigValue -Config $config -Name 'TopicUrl' -Value $topicUrl
            Set-ConfigValue -Config $config -Name 'TargetWindowTitleLike' -Value $targetTitle
            Set-ConfigValue -Config $config -Name 'RecognizerWindowTitleLike' -Value $recognizerTitle
            Set-ConfigValue -Config $config -Name 'BrowserWindowClassName' -Value $browserClass
            Set-ConfigValue -Config $config -Name 'AddressBarAutomationId' -Value $addressId
        }
        '11' {
            $captchaImageId = Read-TextValue `
                -Label '验证码图片 Automation ID' `
                -Current $config.CaptchaImageAutomationId `
                -AllowEmpty $false
            $captchaInputId = Read-TextValue `
                -Label '验证码输入框 Automation ID' `
                -Current $config.CaptchaInputAutomationId `
                -AllowEmpty $false
            $submitButtonId = Read-TextValue `
                -Label '发布按钮 Automation ID' `
                -Current $config.SubmitButtonAutomationId `
                -AllowEmpty $false
            $formErrorId = Read-TextValue `
                -Label '页面错误提示 Automation ID' `
                -Current $config.FormErrorAutomationId `
                -AllowEmpty $false
            Set-ConfigValue -Config $config -Name 'CaptchaImageAutomationId' -Value $captchaImageId
            Set-ConfigValue -Config $config -Name 'CaptchaInputAutomationId' -Value $captchaInputId
            Set-ConfigValue -Config $config -Name 'SubmitButtonAutomationId' -Value $submitButtonId
            Set-ConfigValue -Config $config -Name 'FormErrorAutomationId' -Value $formErrorId
        }
        '12' {
            $errorRegex = Read-RegexValue -Current $config.FormErrorTextRegex
            $formTitle = Read-TextValue `
                -Label '回复表单标题文字' `
                -Current $config.FormTitleText `
                -AllowEmpty $false
            $offsetX = Read-IntegerValue `
                -Label '编辑区相对表单标题的横向偏移' `
                -Current $config.FormEditorOffsetX `
                -Minimum -2000 `
                -Maximum 2000
            $offsetY = Read-IntegerValue `
                -Label '编辑区相对表单标题的纵向偏移' `
                -Current $config.FormEditorOffsetY `
                -Minimum -2000 `
                -Maximum 2000
            Set-ConfigValue -Config $config -Name 'FormErrorTextRegex' -Value $errorRegex
            Set-ConfigValue -Config $config -Name 'FormTitleText' -Value $formTitle
            Set-ConfigValue -Config $config -Name 'FormEditorOffsetX' -Value $offsetX
            Set-ConfigValue -Config $config -Name 'FormEditorOffsetY' -Value $offsetY
        }
        '13' {
            $recognizerInputId = Read-TextValue `
                -Label '识图输入框 Automation ID（留空自动查找）' `
                -Current $config.RecognizerInputAutomationId `
                -AllowEmpty $true
            $recognizerSendId = Read-TextValue `
                -Label '识图发送按钮 Automation ID（留空按回车）' `
                -Current $config.RecognizerSendAutomationId `
                -AllowEmpty $true
            $inputX = Read-DoubleValue `
                -Label '识图输入框备用横向百分比' `
                -Current $config.RecognizerInputXPercent `
                -Minimum 0 `
                -Maximum 100
            $inputY = Read-DoubleValue `
                -Label '识图输入框备用纵向百分比' `
                -Current $config.RecognizerInputYPercent `
                -Minimum 0 `
                -Maximum 100
            Set-ConfigValue -Config $config -Name 'RecognizerInputAutomationId' -Value $recognizerInputId
            Set-ConfigValue -Config $config -Name 'RecognizerSendAutomationId' -Value $recognizerSendId
            Set-ConfigValue -Config $config -Name 'RecognizerInputXPercent' -Value $inputX
            Set-ConfigValue -Config $config -Name 'RecognizerInputYPercent' -Value $inputY
        }
        '14' {
            $checkAttempts = Read-IntegerValue `
                -Label '启动自检最多尝试次数' `
                -Current $config.StartupSelfCheckAttempts `
                -Minimum 1 `
                -Maximum 100
            $checkDelay = Read-IntegerValue `
                -Label '启动自检失败后的重试秒数' `
                -Current $config.StartupSelfCheckRetrySeconds `
                -Minimum 1 `
                -Maximum 60
            Set-ConfigValue -Config $config -Name 'StartupSelfCheckAttempts' -Value $checkAttempts
            Set-ConfigValue -Config $config -Name 'StartupSelfCheckRetrySeconds' -Value $checkDelay
        }
        '15' {
            $legacyInterval = Read-IntegerValue `
                -Label '旧版成功固定等待秒数' `
                -Current $config.IntervalSeconds `
                -Minimum 20 `
                -Maximum 600
            $legacyFailureDelay = Read-IntegerValue `
                -Label '旧版失败固定重试秒数' `
                -Current $config.FailedAttemptDelaySeconds `
                -Minimum 1 `
                -Maximum 600
            $randomSeed = Read-IntegerValue `
                -Label '随机种子（-1 表示每次随机）' `
                -Current $config.RandomSeed `
                -Minimum -1 `
                -Maximum 2147483647
            $simulatedMiss = Read-IntegerValue `
                -Label '模拟点击失败百分比（正式运行保持 0）' `
                -Current $config.SimulatedClickMissPercent `
                -Minimum 0 `
                -Maximum 100
            Set-ConfigValue -Config $config -Name 'IntervalSeconds' -Value $legacyInterval
            Set-ConfigValue -Config $config -Name 'FailedAttemptDelaySeconds' -Value $legacyFailureDelay
            Set-ConfigValue -Config $config -Name 'RandomSeed' -Value $randomSeed
            Set-ConfigValue -Config $config -Name 'SimulatedClickMissPercent' -Value $simulatedMiss
        }
        '16' {
            Start-Process notepad.exe -ArgumentList "`"$ConfigPath`"" -Wait
            try {
                $config = Read-WorkflowConfig
                Write-Host '原始配置已重新读取。' -ForegroundColor Green
            }
            catch {
                Write-Warning "原始配置格式无效：$($_.Exception.Message)"
            }
            Start-Sleep -Milliseconds 800
            continue mainMenu
        }
        '0' {
            Save-WorkflowConfig -Config $config
            Write-Host '配置已保存。' -ForegroundColor Green
            break mainMenu
        }
        default {
            Write-Warning '请输入 0-16 之间的选项。'
            Start-Sleep -Milliseconds 700
            continue mainMenu
        }
    }

    Save-WorkflowConfig -Config $config
    Write-Host '本项配置已保存。' -ForegroundColor Green
    Start-Sleep -Milliseconds 500
}
