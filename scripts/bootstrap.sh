#!/usr/bin/env bash
# bootstrap.sh —— 一键把本仓库的配置"接到你的 git 上"
#
# 做三件事（都是仓库级配置，不污染全局 ~/.gitconfig）：
#   1. core.hooksPath = .husky      → hook 随仓库走，换机器也生效
#   2. commit.template = .gitmessage → 提交时自动带出模板
#   3. 给 .husky/* 加执行权限
#
# 用法：bash scripts/bootstrap.sh
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

echo "▌ 配置仓库级 git 行为"
git config --local core.hooksPath .husky
git config --local commit.template .gitmessage
git config --local core.excludesFile .gitignore
echo "  ✅ core.hooksPath   = $(git config --local core.hooksPath)"
echo "  ✅ commit.template  = $(git config --local commit.template)"

echo "▌ 设置 hook 可执行位"
chmod +x .husky/pre-commit .husky/commit-msg
ls -l .husky/ | tail -n +2 | awk '{print "  "$1" "$NF}'

echo "▌ 自检"
bash scripts/verify-configs.sh --quiet && echo "  ✅ 全部通过" || echo "  ❌ 有不达标项，跑 bash scripts/verify-configs.sh 看详情"

cat <<'EOF'

接下来试试：
  git commit -m "fix stuff"                       # 应被 commit-msg 钩子拒绝
  git commit -m "feat(demo): 演示提交信息门禁"     # 应通过
  git check-ignore -v samples/build/app.js        # 看 .gitignore 命中的是哪一行
  git check-attr -a samples/windows/legacy.bat    # 看 .gitattributes 的效果
EOF
