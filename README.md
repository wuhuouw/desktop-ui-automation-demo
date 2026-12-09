# 自动回复流程工具

本项目是一个基于 Windows 桌面 UI 自动化的技术学习示例，用于演示窗口定位、图片裁切、进程间剪贴板交互、结果读取、失败重试和断点续发等基础流程。

> [!IMPORTANT]
> **本项目仅供学习、研究与技术交流使用。**
>
> 使用者应确保其对目标页面的操作已获得明确授权，并严格遵守适用法律法规、网站规则及服务条款。严禁将本项目用于未授权访问、绕过访问控制、刷量、欺诈、骚扰、垃圾信息发布或其他违法违规用途。因不当使用产生的一切后果由使用者自行承担。

## 功能

- 从当前已登录的浏览器页面读取图形验证码区域。
- 使用可配置的识图窗口识别四位验证码。
- 自动填写并提交预先编辑的评论。
- 支持失败后延时重试。
- 支持断点续发，不重复发送已成功的内容。
- 不预置网址、账号、厂商名称或示例评论。

## 环境要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1
- 一个已登录的目标网页窗口
- 一个已登录的识图窗口

## 目录结构

```text
自动回复工具/
├─ 启动自动回复.cmd
├─ 测试识图功能.cmd
├─ 编辑配置和评论.cmd
├─ 重置发送进度.cmd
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

`progress.json` 和 `reply.log` 是运行时生成的本地文件，不应提交到代码仓库。

## 快速开始

1. 打开目标网页窗口并完成登录。
2. 打开识图窗口并完成登录。
3. 双击 `编辑配置和评论.cmd`。
4. 在 `comments.txt` 中按一行一条填写评论。
5. 在 `config.json` 中设置起止条数和等待时间。
6. 保存文件。
7. 双击 `测试识图功能.cmd` 验证识别流程。
8. 测试成功后双击 `启动自动回复.cmd`。

## 配置说明

| 字段 | 说明 |
| --- | --- |
| `TopicUrl` | 目标页面地址；建议留空，运行时输入 |
| `StartNumber` | 起始评论编号 |
| `EndNumber` | 结束评论编号 |
| `IntervalSeconds` | 成功发送后的间隔秒数 |
| `FailedAttemptDelaySeconds` | 失败后的重试间隔秒数 |
| `MaxConsecutiveFailures` | 最大连续失败次数 |
| `RecognizerTimeoutSeconds` | 等待识别结果的最长时间 |
| `RecognizerWindowTitleLike` | 识图窗口标题关键词 |
| `RecognizerInputAutomationId` | 输入框自动化 ID，可选 |
| `RecognizerSendAutomationId` | 发送按钮自动化 ID，可选 |
| `RecognizerInputXPercent` | 输入框备用横坐标百分比 |
| `RecognizerInputYPercent` | 输入框备用纵坐标百分比 |
| `RecognizerSendDelayMilliseconds` | 粘贴图片后发送前的等待毫秒数 |

## 隐私说明

- 项目不包含账号、密码、Cookie、令牌或个人身份信息。
- 项目不预存任何目标网址或识图服务名称。
- 运行过程中输入的网址仅保留在当前进程内存中。
- `progress.json` 仅保存不可逆任务哈希和下一条编号。
- 使用前请检查本地生成的日志和进度文件，避免误提交。

## 停止与重置

- 在命令窗口中按 `Ctrl+C` 可停止流程。
- 双击 `重置发送进度.cmd` 可清除断点记录。

## 责任声明

本项目按现状提供，不承诺适用于任何特定用途，也不保证目标页面结构长期稳定。作者不对使用者的行为、发布内容、账号状态或由此产生的任何直接、间接损失承担责任。
