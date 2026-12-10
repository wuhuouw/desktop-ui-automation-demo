<div align="center">

# Desktop UI Automation Demo

**A configurable Windows UI automation workflow for learning and authorized testing.**

<sub>Local-first · Configurable selectors · Resumable progress · Randomized pacing</sub>

<br>

![Version](https://img.shields.io/badge/version-2.0-2563EB?style=for-the-badge)
![Platform](https://img.shields.io/badge/platform-Windows-0078D4?style=for-the-badge)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=for-the-badge)
![UI Automation](https://img.shields.io/badge/UI%20Automation-Windows-334155?style=for-the-badge)

<br>

[Overview](#overview) ·
[Workflow](#workflow) ·
[Quick Start](#quick-start) ·
[Configuration](#configuration) ·
[Recovery](#progress-and-recovery) ·
[Privacy](#privacy)

</div>

---

> [!IMPORTANT]
> **Use only with explicit authorization.**
>
> Users must have permission to operate on the target page and must comply with
> all applicable laws, platform rules, and terms of service. Do not use this
> project for unauthorized access, access-control bypass, spam, fraud,
> harassment, or other unlawful activity. Users are solely responsible for
> their actions and any consequences.

## Overview

This project is a Windows desktop UI automation example for learning and
technical experimentation. It demonstrates how to combine window discovery,
image capture, clipboard exchange, Windows UI Automation, retry handling,
randomized pacing, safe idle interaction, and resumable progress in a single
PowerShell workflow.

The project is intentionally scoped as an automation study. It is not a
general-purpose production bot and does not guarantee compatibility with a
specific website or long-term page structure.

<table>
<tr>
<td width="33%" valign="top">
<strong>Platform</strong><br><br>
Windows desktop<br>
PowerShell 5.1+
</td>
<td width="33%" valign="top">
<strong>Automation layer</strong><br><br>
UI Automation<br>
Window APIs · Clipboard
</td>
<td width="33%" valign="top">
<strong>Workflow</strong><br><br>
Capture → Recognize<br>
Submit → Verify → Resume
</td>
</tr>
<tr>
<td width="33%" valign="top">
<strong>Reliability</strong><br><br>
Coordinate checks<br>
Foreground checks<br>
Retry recovery
</td>
<td width="33%" valign="top">
<strong>Idle interaction</strong><br><br>
Bounded cursor movement<br>
Wheel scrolling
</td>
<td width="33%" valign="top">
<strong>Configuration</strong><br><br>
JSON settings<br>
Line-based comments
</td>
</tr>
</table>

## Workflow

```mermaid
%%{init: {'theme':'base', 'themeVariables': {
  'primaryColor':'#eff6ff',
  'primaryTextColor':'#0f172a',
  'primaryBorderColor':'#2563eb',
  'lineColor':'#64748b',
  'secondaryColor':'#f8fafc',
  'tertiaryColor':'#ffffff'
}}}%%
flowchart LR
    A([Target page]) --> B[Capture CAPTCHA]
    B --> C[Recognizer window]
    C --> D[Fill and submit]
    D --> E{Page outcome}
    E -->|Success| F[Save progress]
    E -->|Recognized failure| G[Randomized retry]
    E -->|Uncertain| H[Manual review]
    F --> I[Idle cursor and wheel activity]
    I --> A
```

## Capabilities

| Area | Included |
| --- | --- |
| **Capture** | Extract the CAPTCHA region from a logged-in browser page |
| **Recognition** | Send the image to a configurable recognizer window |
| **Submission** | Fill and submit pre-edited comments through UI Automation |
| **Pacing** | Randomize success delays and failure retry delays |
| **Idle behavior** | Move the cursor and scroll the target page without clicking |
| **Safety** | Validate windows, foreground state, and click coordinates |
| **Recovery** | Resume saved progress and stop on uncertain outcomes |
| **Testing** | Inject simulated click failures in an isolated test mode |

## Requirements

| Requirement | Details |
| --- | --- |
| Operating system | Supported Windows desktop environment |
| Runtime | Windows PowerShell 5.1 or later |
| Browser | A logged-in target browser window |
| Recognizer | A logged-in recognizer window |
| Input control | The workflow must control the mouse and keyboard while active |

## Quick Start

| Step | Action |
| :---: | --- |
| **01** | Open and sign in to the target browser page |
| **02** | Open and sign in to the recognizer window |
| **03** | Run `编辑配置和评论.cmd` and review both configuration files |
| **04** | Save `comments.txt` and `config.json` |
| **05** | Run `测试识图功能.cmd` to verify CAPTCHA recognition |
| **06** | Run `测试点击失败重试.cmd` to verify retry recovery |
| **07** | Run `启动自动回复.cmd` |
| **08** | Enter the target URL and a stable recognizer title keyword |

> [!TIP]
> Keep both windows open, signed in, and unminimized. Do not move the mouse or
> use the keyboard while the workflow is interacting with the browser.

## Project Layout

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

## Configuration

The sections below are collapsed to keep the README compact. Expand only the
group you need.

<details>
<summary><strong>Timing and Recovery</strong></summary>

<br>

| Field | Description |
| --- | --- |
| `TopicUrl` | Target page URL; leave empty to prompt at runtime |
| `StartNumber` | First configured comment number |
| `EndNumber` | Last configured comment number |
| `IntervalMinSeconds` | Minimum randomized delay after a successful submission |
| `IntervalMaxSeconds` | Maximum randomized delay after a successful submission |
| `FailedDelayMinSeconds` | Minimum randomized retry delay after a failure |
| `FailedDelayMaxSeconds` | Maximum randomized retry delay after a failure |
| `MaxConsecutiveFailures` | Maximum number of consecutive failed attempts |
| `RandomSeed` | Random seed; `-1` creates a new sequence on each run |
| `SimulatedClickMissPercent` | Simulated click-miss probability; isolated tests only |

Legacy `IntervalSeconds` and `FailedAttemptDelaySeconds` values are used only
when the corresponding randomized interval fields are absent.

</details>

<details>
<summary><strong>Idle Interaction</strong></summary>

<br>

| Field | Description |
| --- | --- |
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

</details>

<details>
<summary><strong>Recognizer</strong></summary>

<br>

| Field | Description |
| --- | --- |
| `RecognizerTimeoutSeconds` | Maximum time to wait for a recognizer response |
| `RecognizerWindowTitleLike` | Keyword used to find the recognizer window |
| `RecognizerInputAutomationId` | Optional automation ID for the recognizer input |
| `RecognizerSendAutomationId` | Optional automation ID for the recognizer send button |
| `RecognizerInputXPercent` | Fallback horizontal input position as a percentage |
| `RecognizerInputYPercent` | Fallback vertical input position as a percentage |
| `RecognizerSendDelayMilliseconds` | Delay after pasting an image before sending |

</details>

<details>
<summary><strong>Target Page</strong></summary>

<br>

| Field | Description |
| --- | --- |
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

</details>

## Runtime Behavior

### Randomized Pacing

Successful submission delays are selected from `IntervalMinSeconds` through
`IntervalMaxSeconds`. Failure retry delays are selected from
`FailedDelayMinSeconds` through `FailedDelayMaxSeconds`. The selected delay and
the actual duration of idle activity are written to the log.

### Cursor Movement

When `EnableIdleMouseMove` is enabled, the cursor follows randomized smooth paths
inside the target page during the existing wait period. The workflow only moves
the cursor; it does not emit mouse-button down or up events. The original cursor
position is restored afterward. A mouse button or `Esc` interrupts the motion.

### Wheel Scrolling

When `EnableIdleScroll` is enabled, the workflow moves the cursor to randomized
points in the target page and sends randomized vertical wheel events. Direction,
event count, notch count, and interval are randomized. The workflow validates
window focus and coordinates before each action and never sends a mouse click.

Idle movement and scrolling stay within the configured wait period. Before the
next submission, the workflow scrolls back to the reply form.

## Progress and Recovery

| File | Purpose | Source control |
| --- | --- | --- |
| `Records/progress.json` | Task hash, next number, state, current number, and attempt count | Ignored |
| `Records/reply.log` | Timestamps, selected delays, recognizer results, and outcomes | Ignored |

Progress does not store the target URL or full comment text. If the page neither
shows the submitted comment nor a recognized error within the confirmation
window, the workflow stops with an uncertain outcome instead of retrying
automatically.

| Observed state | Recommended action |
| --- | --- |
| Comment is visible | Run `确认上次已发布.cmd` |
| Comment is not visible | Run `确认上次未发布.cmd` |

> [!WARNING]
> Check the target page before choosing a resolution. An incorrect choice can
> skip a comment or create a duplicate.

## Privacy

- The repository does not include account credentials, cookies, tokens, or
  personal identity information.
- The target URL is kept only in process memory and is not written to progress.
- Logs may contain comment text, recognition results, timings, and error details.
- Review runtime logs and progress files before committing or sharing a workspace.

## Limitations

- The automation depends on the accessibility support and selectors exposed by
  the target page.
- Layout or DOM changes may require selector and offset updates.
- Page pagination or delayed loading can cause a successful submission to be
  reported as uncertain.
- Hover-sensitive UI may react when the cursor moves across the page.
- Windows focus rules may prevent automation from bringing a window to the
  foreground.
- The project is experimental and does not guarantee long-term compatibility.

## Stop and Reset

- Press <kbd>Ctrl</kbd> + <kbd>C</kbd> in the command window to stop the workflow.
- Run `重置发送进度.cmd` only when you intentionally want to discard the saved
  position and restart from `StartNumber`.
- Only one workflow instance may run from the same project directory.

---

<div align="center">

**Experimental desktop automation study · Authorized use only**

</div>

## Disclaimer

This project is provided as-is. The authors make no guarantee of fitness for a
particular use case and are not responsible for user actions, published content,
account status, or any direct or indirect loss resulting from use of the project.
