<div align="center">

# Desktop UI Automation Demo

**A Windows PowerShell workflow for controlled desktop automation.**

**Version 4.0**

![Version](https://img.shields.io/badge/version-4.0-2563EB?style=flat-square)
![Platform](https://img.shields.io/badge/platform-Windows-0078D4?style=flat-square)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=flat-square)

</div>

> [!CAUTION]
> **Authorized use only**
>
> This project performs real mouse and keyboard actions against desktop
> applications and can publish content under the account active in the target
> browser. Use it only on systems, accounts, pages, and services that you own or
> have explicit permission to automate. You are solely responsible for the
> configuration, content, timing, and legal basis of every execution.
>
> Do not use this project for unauthorized access, account takeover, access-control
> bypass, CAPTCHA circumvention, rate-limit evasion, bulk spam, engagement
> manipulation, fraud, harassment, privacy violations, collection of personal
> data, or any activity that violates applicable law, platform rules, or service
> terms.
>
> Automation may cause duplicate submissions, incorrect content, account
> restrictions, suspension, or other irreversible effects. Review every code
> change, configuration value, comment file, and target environment before
> running the workflow. Stop immediately if the target page, account state, or
> execution result is unexpected. If you do not accept these responsibilities,
> do not run this project.

## Legal Responsibility

No license, permission, or authorization to access, automate, or publish on any
third-party system is granted by this repository. Before use, obtain documented
authorization from the system owner and from the owner of the account that will
be operated. Authorization to access a page does not automatically authorize
automated posting, data collection, or large-scale interaction.

To the maximum extent permitted by applicable law, users accept full and sole
responsibility for all civil, administrative, regulatory, and criminal
consequences arising from their use or misuse of this project. This includes
claims, penalties, losses, account actions, service interruptions, content
removal, reputational harm, and third-party damages. The authors and contributors
disclaim responsibility for any unauthorized, unlawful, negligent, or prohibited
use and do not provide legal advice.

## Overview

This project is a Windows desktop automation example. It captures a CAPTCHA from
a logged-in browser page, sends it to a recognizer window, fills the returned
code, submits a prepared comment, and verifies the result through Windows UI
Automation.

The workflow includes startup self-checks, automatic retries, resumable
progress, randomized wait times, safe coordinate validation, and a visible
command-window overlay. It is an experimental learning project, not a
general-purpose production tool.

Requirements: Windows, PowerShell 5.1 or later, a logged-in browser, a logged-in
recognizer window, and permission to control the mouse and keyboard.

## Quick Start

1. Sign in to the target page and recognizer window.
2. Run `配置设置.cmd` and choose the settings to change from the Chinese menu.
3. Optionally run `Scripts\测试识图功能.cmd` to test recognition without publishing.
4. Run `启动自动回复.cmd`.
5. Reuse the previously saved URL set or enter the configured number of new URLs.
6. Enter a keyword from the recognizer window title.

After those inputs, the workflow runs automatically. No confirmation is required
during normal operation. Press `Esc` to terminate the entire program.

## Configuration

The main settings are in `Config\config.json`:

- `StartNumber` and `EndNumber` select the comment range.
- `IntervalMinSeconds` and `IntervalMaxSeconds` control success delays.
- `FailedDelayMinSeconds` and `FailedDelayMaxSeconds` control retry delays.
- `EnableIdleMouseMove` and `EnableIdleScroll` enable idle activity.
- `ConsoleOverlay*` settings control the CMD overlay’s size, position, and opacity.

Invalid values are rejected with a clear startup error.

`配置设置.cmd` provides a Chinese menu for common settings. It validates
ranges, rejects conflicting minimum/maximum values, and saves atomically without
changing the English JSON keys used by the automation script. The same menu can
view, add, modify, or delete comments directly in CMD without opening Notepad.
Every field in `config.json`, including URLs, window selectors, Automation IDs,
error patterns, form offsets, self-check settings, and legacy compatibility
fields, is editable through the CMD menu.

`Config\comments.txt` is a local-only file and is ignored by Git. A fresh clone
creates it from `Config\comments.example.txt` when the editor launcher runs.

## Multiple Topics

URLs rotate in the order entered. The comment file is consumed globally without
repetition. For example, with URLs `A, B, C` and three comments per topic, the
schedule is `A: 1-3`, `B: 4-6`, `C: 7-9`, `A: 10-12`, and so on.

Configure the expected URL count and comments per topic in `配置设置.cmd` under
`多话题、网址与窗口识别`. The startup workflow then asks only for that many URLs
and the recognizer keyword.

Newly entered URLs are saved locally with a timestamp. Later starts display that
timestamp and URL list, then offer to reuse it, enter a new list, or cancel.

Before every batch, the workflow opens the selected URL, runs its startup check,
and then sends that batch. Progress stores the next topic index, so interrupted
runs resume at the correct topic and comment.

## Automatic Execution

The startup check verifies the browser, recognizer, form, CAPTCHA image, input,
and submit button. Failed checks are logged and retried automatically.

The CMD window title continuously shows the current comment, total range, and
state, such as `自动回复 | 第 8 / 50 条 | 正在提交`. A colored progress line is
also printed whenever the next comment begins.

Between comments, several randomized activity groups move the cursor and use the
mouse wheel inside the target page. Groups are separated by randomized pauses.
No mouse clicks are emitted, and focus and coordinates are validated first.

The recognizer and browser share the screen in two columns. The CMD window stays
above both as a translucent, mouse-pass-through overlay. If necessary, it is
temporarily hidden for a click and restored afterward.

## Progress and Recovery

`Records\progress.json` stores a task hash, position, topic index, batch size,
state, and attempt count.
`Records\reply.log` contains runtime logs and should be reviewed before sharing.

If a submission cannot be confirmed within 30 seconds, it is marked retryable
and sent again after the configured delay. A successful submission may
occasionally be followed by a duplicate. Press `Esc` to stop and preserve
progress.

## Privacy and Limitations

The repository contains no credentials, cookies, tokens, or personal data. The
URL and recognizer keyword are requested at runtime and are not saved by the
workflow. The optional local URL-history file and comment configuration are
excluded from source control.

Automation depends on page accessibility and selectors. Layout changes,
pagination, delayed loading, focus restrictions, or CAPTCHA errors may interrupt
execution. Long-term compatibility and duplicate-free operation are not
guaranteed.

## Disclaimer

This project is provided as-is. The authors are not responsible for user actions,
published content, account status, or direct or indirect loss resulting from use.
