# Desktop UI Automation Demo

Version 2

This project is a Windows desktop UI automation example for learning and
technical experimentation. It demonstrates window discovery, image capture,
inter-process clipboard exchange, UI Automation-based result reading, retry
handling, randomized pacing, and resumable progress.

> [!IMPORTANT]
> **This project is provided for learning, research, and technical exchange only.**
>
> Users must have explicit authorization to operate on the target page and must
> comply with all applicable laws, platform rules, and terms of service. Do not
> use this project for unauthorized access, access-control bypass, spam,
> fraud, harassment, or any other unlawful activity. Users are solely
> responsible for their actions and any consequences.

## Features

- Capture the graphical CAPTCHA region from an already logged-in browser page.
- Send the captured image to a configurable recognizer window.
- Fill and submit pre-edited comments through desktop UI automation.
- Retry failed attempts with configurable delay ranges.
- Randomize delays between successful submissions and after failures.
- Move the cursor within the target page during idle waits without clicking.
- Scroll the target page up or down during idle waits without clicking.
- Inject simulated click failures for isolated retry testing.
- Validate target windows, foreground state, and click coordinates before input.
- Resume from saved progress and stop on uncertain submission outcomes.
- Keep page selectors and layout offsets configurable.

## Requirements

- A supported Windows desktop environment.
- Windows PowerShell 5.1 or later.
- A logged-in target browser window.
- A logged-in recognizer window.

## Project layout

```text
自动回复工具/
├─ 启动自动回复.cmd
├─ 测试识图功能.cmd
├─ 测试点击失败重试.cmd
├─ 编辑配置和评论.cmd
├─ 重置发送进度.cmd
├─ 确认上次已发布.cmd
├─ 确认上次未发布.cmd
├─ 使用说明.txt
├─ README.md
├─ Program/
│  └─ auto-reply.ps1
├─ Config/
│  ├─ config.json
│  └─ comments.txt
└─ Records/
   ├─ .gitkeep
   ├─ progress.json
   └─ reply.log
```

`progress.json` and `reply.log` are local runtime files and should not be
committed to source control.

## Quick start

1. Open and sign in to the target browser page.
2. Open and sign in to the recognizer window.
3. Double-click `编辑配置和评论.cmd`.
4. Review the comments in `comments.txt`.
5. Review the start/end range and timing settings in `config.json`.
6. Save the files.
7. Run `测试识图功能.cmd` to verify CAPTCHA recognition.
8. Run `测试点击失败重试.cmd` to verify simulated failure recovery.
9. Run `启动自动回复.cmd`.
10. Enter the target URL and a stable keyword from the recognizer window title.

Keep both windows open, signed in, and unminimized. Do not move the mouse or
use the keyboard while the workflow is interacting with the browser.

## Configuration

| Field | Description |
| --- | --- |
| `TopicUrl` | Target page URL; leave empty to prompt at runtime |
| `StartNumber` | First configured comment number |
| `EndNumber` | Last configured comment number |
| `IntervalSeconds` | Legacy fixed success delay; used only when random interval fields are missing |
| `IntervalMinSeconds` | Minimum randomized delay after a successful submission |
| `IntervalMaxSeconds` | Maximum randomized delay after a successful submission |
| `FailedAttemptDelaySeconds` | Legacy fixed failure delay; used only when random interval fields are missing |
| `FailedDelayMinSeconds` | Minimum randomized retry delay after a failure |
| `FailedDelayMaxSeconds` | Maximum randomized retry delay after a failure |
| `MaxConsecutiveFailures` | Maximum number of consecutive failed attempts |
| `RandomSeed` | Random seed; `-1` creates a new random sequence on each run |
| `SimulatedClickMissPercent` | Simulated click-miss probability; isolated tests only |
| `EnableIdleMouseMove` | Enable cursor movement during idle waits |
| `IdleMouseMoveMinSeconds` | Minimum randomized cursor movement duration |
| `IdleMouseMoveMaxSeconds` | Maximum randomized cursor movement duration |
| `IdleMouseMoveMarginPixels` | Minimum distance from the target page bounds |
| `EnableIdleScroll` | Enable randomized wheel scrolling during idle waits |
| `IdleScrollMinEvents` | Minimum number of wheel events per idle wait |
| `IdleScrollMaxEvents` | Maximum number of wheel events per idle wait |
| `IdleScrollMinNotches` | Minimum number of wheel notches per event |
| `IdleScrollMaxNotches` | Maximum number of wheel notches per event |
| `IdleScrollMaxDurationSeconds` | Maximum duration of wheel activity per idle wait |
| `IdleScrollMinIntervalMilliseconds` | Minimum randomized interval between wheel events |
| `IdleScrollMaxIntervalMilliseconds` | Maximum randomized interval between wheel events |
| `RecognizerTimeoutSeconds` | Maximum time to wait for a recognizer response |
| `RecognizerWindowTitleLike` | Keyword used to find the recognizer window |
| `RecognizerInputAutomationId` | Optional automation ID for the recognizer input |
| `RecognizerSendAutomationId` | Optional automation ID for the recognizer send button |
| `RecognizerInputXPercent` | Fallback horizontal input position as a percentage |
| `RecognizerInputYPercent` | Fallback vertical input position as a percentage |
| `RecognizerSendDelayMilliseconds` | Delay after pasting an image before sending |
| `TargetWindowTitleLike` | Optional keyword for selecting the target browser window |
| `BrowserWindowClassName` | Browser top-level window class name |
| `AddressBarAutomationId` | Browser address-bar automation ID |
| `CaptchaImageAutomationId` | CAPTCHA image automation ID |
| `CaptchaInputAutomationId` | CAPTCHA input automation ID |
| `SubmitButtonAutomationId` | Submit-button automation ID |
| `FormErrorAutomationId` | Form error automation ID |
| `FormTitleText` | Text used to identify the reply form |
| `FormEditorOffsetX` | Horizontal editor offset from the form title |
| `FormEditorOffsetY` | Vertical editor offset from the form title |

## Randomized pacing and idle interaction

Successful submission delays are selected from
`IntervalMinSeconds` through `IntervalMaxSeconds`. Failure retry delays are
selected from `FailedDelayMinSeconds` through `FailedDelayMaxSeconds`. The
selected delay and the actual duration of idle activity are written to the log.

When `EnableIdleMouseMove` is enabled, the cursor follows randomized smooth paths
inside the target page during the existing wait period. The workflow only moves
the cursor; it does not emit mouse-button down or up events. The original cursor
position is restored afterward. A mouse button or `Esc` interrupts the motion.

When `EnableIdleScroll` is enabled, the workflow moves the cursor to randomized
points in the target page and sends randomized vertical wheel events. Direction,
event count, notch count, and interval are randomized. The workflow validates
window focus and coordinates before each action. It never sends a mouse click.

Idle movement and scrolling are confined to the configured wait period. Before
the next submission, the workflow scrolls back to the reply form.

## Progress and uncertain outcomes

Progress includes an irreversible task hash, next comment number, task state,
current comment number, and attempt count. It does not store the target URL or
comment text.

If the page neither shows the submitted comment nor a recognized error within
the confirmation window, the workflow stops with an uncertain outcome instead
of retrying automatically.

- If the comment is visible after manual inspection, run
  `确认上次已发布.cmd`.
- If the comment is not visible, run `确认上次未发布.cmd`.

Do not choose a resolution before checking the target page. An incorrect choice
can skip a comment or create a duplicate.

## Privacy

- The project does not include account credentials, cookies, tokens, or personal
  identity information.
- The target URL is kept only in process memory and is not written to progress.
- Runtime logs and progress files should be reviewed before committing.
- Logs may contain comment text, recognition results, timings, and error details.

## Stop and reset

- Press `Ctrl+C` in the command window to stop the workflow.
- Run `重置发送进度.cmd` only when you intentionally want to discard the saved
  position and restart from `StartNumber`.
- Only one workflow instance may run from the same project directory.

## Limitations

- The automation depends on browser accessibility support and selectors exposed
  by the target page.
- Layout or DOM changes may require selector and offset updates.
- Page pagination or delayed loading can cause a successful submission to be
  reported as uncertain.
- Hover-sensitive UI may react when the cursor moves over the page.
- This project is provided as-is and makes no guarantee of fitness for a
  particular use case or long-term compatibility with any target page.

## Disclaimer

The authors are not responsible for user actions, published content, account
status, or any direct or indirect loss resulting from the use of this project.
