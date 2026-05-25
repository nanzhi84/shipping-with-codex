#!/usr/bin/env bash
# init-task.sh — shipping-with-codex 的 Step 0：工作区初始化（通用，自动探测）
#
# 用法（在仓库根目录运行）：
#   bash init-task.sh <slug> [base-ref]
#
# 为新任务创建隔离的 git worktree + 分支，并修好 workspace 共享包的解析，
# 避免两个常见坑：① 多 agent 共享主工作树导致 commit 落错分支；
# ② worktree 没有自己的 node_modules，共享包解析到陈旧 dist。
#
# 默认适配「packages/shared + npm run build:shared」这类 Turborepo 风格 monorepo，
# 共享包名自动从其 package.json 读。不符合默认约定时用环境变量覆盖，例如：
#   SHARED_DIR=libs/core BUILD_SHARED_CMD="pnpm build:core" bash init-task.sh my-task
set -euo pipefail

SHARED_DIR="${SHARED_DIR:-packages/shared}"          # 共享包目录
BUILD_SHARED_CMD="${BUILD_SHARED_CMD:-npm run build:shared}"  # 构建共享包 dist 的命令
WORKTREE_BASE="${WORKTREE_BASE:-.claude/worktrees}"  # worktree 存放目录（建议已被 .gitignore）

slug="${1:-}"
base="${2:-main}"

if [ -z "$slug" ]; then
  echo "用法: init-task.sh <slug> [base-ref]   （例: init-task.sh user-export）" >&2
  exit 1
fi

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

if [ ! -d "$SHARED_DIR" ]; then
  echo "✗ 找不到共享包目录 '$SHARED_DIR'；用 SHARED_DIR=<路径> 覆盖。" >&2
  exit 1
fi

# 共享包名：优先环境变量，否则从共享包 package.json 的 name 字段读
SHARED_PKG="${SHARED_PKG:-$(node -p "require('./$SHARED_DIR/package.json').name" 2>/dev/null || true)}"
if [ -z "$SHARED_PKG" ]; then
  echo "✗ 无法确定共享包名（读不到 $SHARED_DIR/package.json 的 name）；用 SHARED_PKG=@scope/name 覆盖。" >&2
  exit 1
fi

wt="$WORKTREE_BASE/$slug"
branch="feat/$slug"

if [ -e "$wt" ]; then
  echo "✗ worktree 已存在: $wt（换个 slug，或先 git worktree remove）" >&2
  exit 1
fi

echo "· 共享包 $SHARED_PKG（$SHARED_DIR）· 构建 '$BUILD_SHARED_CMD' · worktree $wt"

# 1) 建 worktree + 新分支（默认从 main 起；如需最新请先 git fetch）
git worktree add "$wt" -b "$branch" "$base"

# 2) 修共享包解析：相对 symlink，指向 worktree 自己的共享包目录
#    （相对路径相对 symlink 自身解析；用 realpath 自动算，避免手数 ../）
link_path="$wt/node_modules/$SHARED_PKG"
mkdir -p "$(dirname "$link_path")"
rel_target="$(realpath -m --relative-to="$(dirname "$link_path")" "$wt/$SHARED_DIR")"
ln -s "$rel_target" "$link_path"

# 3) 构建 worktree 自己的共享包 dist
#    否则 import 共享包会解析到空目录，报一堆 "no exported member"
( cd "$wt" && eval "$BUILD_SHARED_CMD" )

# 4) 自检：dist 必须真的产出，symlink 必须有效——不静默失败
dist="$wt/$SHARED_DIR/dist"
if [ ! -d "$dist" ] || [ -z "$(ls -A "$dist" 2>/dev/null)" ]; then
  echo "✗ 共享包构建未产出 dist（$dist 为空）。后续会报 'no exported member'，请先排查。" >&2
  exit 1
fi
if [ ! -e "$link_path" ]; then
  echo "✗ $SHARED_PKG symlink 无效" >&2
  exit 1
fi

echo "✓ 工作区就绪: $wt（分支 $branch，base $base）"
echo "  cd $wt"
echo "  实现都在此进行；验证只用你项目的非变异命令（build / typecheck / 单测）"
echo "  收尾: git worktree remove $wt 并删除分支 $branch"
