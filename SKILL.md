---
name: shipping-with-codex
description: 当用户给定一个目标、并要求与 Codex 一起自主推进时使用。触发语包括「和 codex 一起自主推进」「和 codex 把……做了」「ship / 实现 X with codex」等。适用于把一个功能或缺陷修复整体交给你自主完成、不希望被逐步打断确认、最终交付一个干净 PR 的场景。用于 Claude Code 作为实现者、Codex 作为评审者的协作项目。
---

# 和 Codex 一起自主推进

把「用户定目标 → Claude 实现 → Codex 评审 → 干净 PR」固化成一条自主流水线。用户说出触发语后**不再逐步确认**，按本流程一路跑到 PR 且 CI 绿，中途只在真正阻塞的分叉才问用户。

## 适配到你的项目

本 skill 从一个 monorepo（NestJS API + Next.js web + 共享 TS 包，Turborepo 风格）实战提炼。**核心原则、流程结构、Codex watchdog 口径都与项目无关，可直接套用。**

`init-task.sh` 会自动适配大多数 Turborepo 风格 monorepo（默认共享包目录 `packages/shared`、构建命令 `npm run build:shared`、包名从其 `package.json` 的 `name` 读、worktree 放 `.claude/worktrees/`）。不符合默认约定时用**环境变量**覆盖，无需改文件：

| 环境变量 | 含义 | 默认 |
|---|---|---|
| `SHARED_DIR` | 共享包目录 | `packages/shared` |
| `SHARED_PKG` | 共享包名 | 从 `$SHARED_DIR/package.json` 探测 |
| `BUILD_SHARED_CMD` | 构建共享包的命令 | `npm run build:shared` |
| `WORKTREE_BASE` | worktree 存放目录 | `.claude/worktrees` |

正文里的 `build:api` / `typecheck:web` / `apps/api` / `apps/web` 是示例——换成你项目里对应的**非变异**检查命令和目录。`build:web`（即 `next build`）泛指那个「在 worktree 里会失败、必须交给 CI 的重型构建」。

## 四条核心原则

1. **Claude 永远是 executor，Codex 永远只是 reviewer。** 不让同一个模型评审自己的实现——这会陷入 same-model self-review 的 sycophancy（自己很难挑出自己的盲区）。Codex 的全部价值就在于它是另一双眼睛。
2. **Codex 是不稳定的稀缺资源，只在 Heavy 任务上召唤。** 它慢，且会假死（见 Watchdog）。Light 任务不值得为它承担时间成本和假死风险。
3. **所有判断前置到 Step 1 一次做完。** 先把 Heavy / Light 定死，后面照走，不中途反复回潮。
4. **流程结构固定，阈值可调。** 步骤不变；下方表格里的阈值（超时、行数、文件数）按需调整。

## 触发

用户给定目标 + 说「和 codex 一起自主推进」（或等价表达）→ 进入下面的流水线，自主推进到 Step 5。

需求不清时，先用 superpowers:brainstorming 把目标问清楚，再进 Step 0。

## 流水线

### Step 0 — 工作区初始化（无条件，不论任务大小）

```bash
bash init-task.sh <slug> [base-ref]
```

脚本做四件事并自检：① 建 `.claude/worktrees/<slug>` worktree + `feat/<slug>` 分支（默认从 `main`）；② 修 workspace 共享包（`@<scope>/shared`）的相对 symlink；③ 在 worktree 内构建共享包 dist；④ 校验 dist 真的产出、symlink 有效，否则报错退出。之后所有实现都在这个 worktree 内进行。

**为什么无条件做**：多个 agent 可能共享同一主工作树，HEAD 是全局共享状态——别的 agent 切分支会把你的 HEAD 一起带走，导致 commit 落错分支。独立 worktree 从根上隔离这个风险。

### Step 1 — 分流（30 秒，按规则）

**任一命中即 Heavy：**

- 改 `*.service.ts` / 业务核心逻辑（口径、状态机、数据流）
- schema / migration / auth / 支付
- 跨 3+ 文件的功能改动

**否则为 Light：** 前端样式 / 文案 / 字段；单文件 < 100 行的修复；测试 / 配置 / 文档。

- **Heavy → 走 Step 0→5 全程。Light → 走 Step 0→3→5（跳过 2 和 4）。**
- **歧义时默认 Light。** 漏判 Heavy 只是事后补一轮 Codex、多十几分钟；误把 Light 当 Heavy 是白白浪费十几分钟 + 假死风险。
- `*.service.ts` 一律 Heavy 是**有意的保守偏差**（核心层多审不亏），不要因为「这个 service 改动很小」破例。

### Step 2 — Plan + Codex 计划评审（仅 Heavy，Light 跳过）

Claude 按下方[模板](#plan-模板step-2)写 plan → 同线程交 Codex 评审 → 按反馈改 plan → 进 Step 3。

- 写 plan 用 superpowers:writing-plans。
- Codex 计划评审同样挂 Watchdog，hard cap 用 10min 的宽松值。

### Step 3 — 实现（Claude，在 worktree 内）

- 实现完 **Claude 自审一遍** slop + 明显 bug（Heavy / Light 都做；这是兜底，不替代 Codex）。实现功能 / 修 bug 适用时用 superpowers:test-driven-development。
- **验证只用非变异命令**：`build:shared` / `build:api` / `typecheck:web` / `jest`（换成你项目的对应命令）。
- **禁跑**：
  - `npm run build:web`（即 `next build`）—— worktree 里 Turbopack root 推断失败，报错与代码无关。
  - `npm run lint` —— `--fix` 会借用父仓库较新的工具链改一堆无关文件。
  - 这两项由 Step 5 的 CI 在干净 checkout 里兜住。

### Step 4 — Codex 代码评审（仅 Heavy，Light 跳过）

- **显式说明审什么**，不要「帮我看看」。模板：「审 `<模块>` 的功能正确性 + edge cases + 口径对齐，跳过样式和命名」。
- **工具**：用 `codex:rescue` 的 Agent 调用（完成会被 harness 自动通知）。**不要**用后台 shell 跑 companion review——那要自己轮询，容易被假死骗。
- **并行自审（关键）**：启动 Codex 评审后，Claude **立即对同一份代码并行自审**（slop + bug + 口径对齐），不空转、不开下一个任务。
  - Codex 正常返回 → 合并两边发现，逐条处理。
  - Codex 假死（见 Watchdog）→ `cancel`，此时自审结果已就绪，零额外等待直接进 Step 5。
- **重试上限 1 次。** 两次都假死，转 Claude 自审兜底，并在 PR 描述里标注「Codex review 未完成，仅 Claude 自审 + 人测」，提示人测时重点看这块。

### Step 5 — PR + CI + 人测（无条件，Light 也做）

- **主动开 PR**（不管 Heavy / Light，都开）。
- **显式等 CI 跑绿**：不绿就修，直到绿。这一步正好覆盖 worktree 里禁跑的 `build:web` / `lint`。
- **PR 必须干净**：只含本任务改动，commit 聚焦，不夹带无关文件。
- 人工跑一遍验证命令 → merge。
- merge 后清理：`git worktree remove .claude/worktrees/<slug>` + 删 `feat/<slug>` 分支。

## Codex Watchdog（判死口径，统一）

Codex 会假死：`status` 一直标 `running`，但底层命令早已挂起。**绝不要信 status**，按两个计时器判：

- **主判据 — stagnation**：Codex 的 log / output 文件 mtime、或 Progress 最新行，**连续 2 分钟无变化** → 判死 → `cancel`。
- **兜底 — hard cap**：计划评审 10min、代码评审 15min。**仅用于防永久卡死**——只要还在出进度（mtime 在涨），哪怕慢也让它继续，别用 hard cap 嫌它慢就杀（Codex 本来就慢，hard cap 误判是大忌）。

判活只看 mtime / Progress 行有没有换命令。重试上限 1 次，再失败转自审兜底。

## 阈值（可调）

| 参数 | 默认值 |
|---|---|
| stagnation 判死（无进度时长） | 2 min |
| hard cap — 计划评审 | 10 min |
| hard cap — 代码评审 | 15 min |
| Codex 重试上限 | 1 次 |
| Light 判定：单文件改动上限 | 100 行 |
| Heavy 判定：跨文件数 | ≥ 3 |

## Plan 模板（Step 2）

```markdown
# Plan: <slug>

## Goal
[一句话，用户可见的结果]

## Touch surface
- path/file1.ts — 改什么
- path/file2.ts — 改什么
- migrations / configs / tests — 列出来

## Approach
[1–2 段技术选型 + 为什么这么选]

### Alternatives considered
- 方案 B — 否决理由
- 方案 C — 推迟理由

## Edge cases & risks
- [edge case] — 怎么处理
- [risk] — 怎么 mitigate
- Out of scope: [明确排除在外的]

## Verification
- [ ] 非变异检查（build / typecheck / 单测）通过
- [ ] 新增测试：[清单]
- [ ] 手动验证：[步骤]
```

`Touch surface` / `Alternatives considered` / `Out of scope` 是 Codex 最能挑出真问题的地方，别省。

## 配合 superpowers

- 需求模糊 → superpowers:brainstorming
- 写 plan / 拆步骤 → superpowers:writing-plans
- 实现功能、修 bug → superpowers:test-driven-development
- 宣布完成前 → superpowers:verification-before-completion（先跑命令看输出，再下结论）

## 常见错误（STOP）

| 苗头 | 实际 |
|---|---|
| 「任务小，直接在主树改」 | 共享 HEAD 会被别的 agent 切走 → commit 落错分支。先跑 Step 0。 |
| 「Codex status 还是 running，应该在跑」 | 可能已假死。看 mtime，不看 status。 |
| 等 Codex 时空转 | 应并行自审，顺便给假死兜底。 |
| 在 worktree 跑 `build:web` / `lint` | 前者必失败、后者乱改文件。用 typecheck + 单测，重型构建 / lint 交给 CI。 |
| Light 任务也召唤 Codex | 浪费时间 + 假死风险。Light 跳过 Step 2、4。 |
| 给 Codex「帮我看看」 | 评审价值低。显式说审什么、跳什么。 |
| 没等 CI 绿就宣布完成 | CI 是 worktree 验证的必要补充。等绿，不绿就修。 |
