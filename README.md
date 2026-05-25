# shipping-with-codex

一套 **Claude Code（实现者）+ Codex（评审者）** 协作、把一个目标自主推进到「干净 PR + CI 绿」的工作流 skill。

> 从一个 NestJS API + Next.js web + 共享 TS 包的 monorepo 实战提炼。本仓库是**通用模板**——`SKILL.md` 顶部的「适配到你的项目」列出了要替换的占位符（共享包名、目录布局、验证命令等）。核心原则、流程结构、Codex 假死判定（watchdog）与项目无关，可直接套用。

## 触发

在 Claude Code 里给定一个目标 + 说「**和 codex 一起自主推进**」（或 "ship X with codex"）即进入流程，之后自主推进到 PR，中途只在真正阻塞的分叉才问你。

## 安装

把整个目录放进 Claude Code 的 skills 目录（个人级 `~/.claude/skills/`，或项目级 `.claude/skills/`）：

```bash
git clone https://github.com/nanzhi84/shipping-with-codex ~/.claude/skills/shipping-with-codex
```

Codex 侧同理，放到其 skills 目录。然后按 `SKILL.md` 顶部对照表改好占位符、`chmod +x init-task.sh`。

## 核心思路

- **Claude 永远是 executor，Codex 永远是 reviewer**——避免同一模型自审自己实现时的 sycophancy。
- **Codex 是不稳定的稀缺资源**，只在 Heavy 任务（核心逻辑 / schema / auth / 跨多文件）上召唤；Light 任务 Claude 自审即可。
- 每个任务先用**独立 git worktree 隔离**，避免多 agent 共享主工作树时 commit 落错分支。
- **Codex 会假死**：按「2 分钟无进度」判死，绝不信 `status=running`；hard cap 只是防永久卡死的兜底。
- 启动 Codex 评审后**并行自审同一份代码**，填满等待期 + 给假死兜底。
- 收尾：**主动开 PR + 显式等 CI 绿 + 保证 PR 干净**。

完整流程见 [`SKILL.md`](./SKILL.md)，Step 0 脚本见 [`init-task.sh`](./init-task.sh)。
