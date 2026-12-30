#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# standardize.sh —— 给任意目标仓库补齐 Git 配置文件（幂等）
#
# 与 verify-configs.sh 配套：
#   verify-configs.sh --target <repo>   体检（只读）
#   standardize.sh    --target <repo>   改造（写入，幂等）
#
# 用法：
#   bash scripts/standardize.sh --target <repo> [--profile base|node|python|go]
#                               [--dry-run] [--force] [--owner <github-handle>]
#
# 铁律：
#   · 已存在的文件默认**不覆盖**（--force 才覆盖，且先备份成 .bak）
#   · 只写配置文件，不碰业务代码、不碰 git 历史
#   · 目标仓库不是 git 仓库 → 直接拒绝
# ─────────────────────────────────────────────────────────────
set -uo pipefail

TOOLKIT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET=""
PROFILE="base"
DRY=0
FORCE=0
OWNER=""

while [ $# -gt 0 ]; do
  case "$1" in
    --target)  TARGET="${2:-}"; shift 2 ;;
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --owner)   OWNER="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --force)   FORCE=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

if [ -z "$TARGET" ]; then
  echo "❌ 必须指定 --target <repo>" >&2
  exit 2
fi
if [ ! -d "$TARGET" ]; then
  echo "❌ 目标目录不存在：$TARGET" >&2
  exit 2
fi
TARGET="$(cd "$TARGET" && pwd)"
if ! git -C "$TARGET" rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "❌ 目标不是一个 git 仓库：$TARGET" >&2
  exit 2
fi
case "$PROFILE" in
  base|node|python|go) ;;
  *) echo "❌ profile 只能是 base|node|python|go（收到 $PROFILE）" >&2; exit 2 ;;
esac

# 推断 owner（优先 --owner，其次 git remote，最后问人）
if [ -z "$OWNER" ]; then
  OWNER=$(git -C "$TARGET" remote get-url origin 2>/dev/null \
    | sed -E 's|.*github\.com[:/]||; s|\.git$||; s|.*/||')
fi
[ -z "$OWNER" ] && OWNER="YOUR_ORG"

echo "╔══════════════════════════════════════════════════════════╗"
echo "║  Git 配置标准化 · profile=$PROFILE $( [ $DRY -eq 1 ] && echo '(DRY-RUN 不写文件)' )"
echo "╚══════════════════════════════════════════════════════════╝"
echo "  目标仓库 : $TARGET"
echo "  工具包   : $TOOLKIT"
echo "  owner    : $OWNER"
echo ""

TARGET="$TARGET" TOOLKIT="$TOOLKIT" PROFILE="$PROFILE" DRY="$DRY" FORCE="$FORCE" OWNER="$OWNER" \
python3 - <<'PY'
import os, shutil, subprocess, sys, re
from pathlib import Path

TARGET = Path(os.environ["TARGET"])
TOOLKIT = Path(os.environ["TOOLKIT"])
PROFILE = os.environ["PROFILE"]
DRY = os.environ["DRY"] == "1"
FORCE = os.environ["FORCE"] == "1"
OWNER = os.environ["OWNER"]

# ── 读清单（PyYAML 缺失则用内置兜底列表）──────────────────────────
SPEC = TOOLKIT / "spec" / "config-inventory.yaml"
files_meta, do_not = [], []
try:
    import yaml
    spec = yaml.safe_load(SPEC.read_text())
    files_meta = spec.get("files", [])
    do_not = spec.get("do_not", [])
    profiles = spec.get("profiles", {})
    wanted = set()
    p = profiles.get(PROFILE, {})
    chain, cur = [], PROFILE
    while cur:
        chain.append(cur)
        cur = (profiles.get(cur) or {}).get("extends")
    for name in chain:
        wanted.update((profiles.get(name) or {}).get("files", []))
    # profile 专属文件
    wanted.update({m["path"] for m in files_meta if PROFILE in (m.get("applies_to") or [])})
except Exception as exc:  # noqa: BLE001
    print(f"  ⚠️  读取 spec 失败（{exc}），改用内置兜底清单")
    wanted = {".gitignore", ".gitattributes", ".editorconfig", ".gitmessage",
              ".husky/pre-commit", ".husky/commit-msg",
              ".github/workflows/ci.yml", ".github/CODEOWNERS"}

meta_by_path = {m["path"]: m for m in files_meta}
created, skipped, backed_up, todos = [], [], [], []

# ── 各文件的"落地方式"（需要按目标项目改写的走 generator）──────────
CI_TMPL = """name: CI

on:
  pull_request:
    branches: [{branch}]
  push:
    branches: [{branch}]
  workflow_dispatch:

concurrency:
  group: ci-${{{{ github.ref }}}}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  verify:
    name: 检查
    runs-on: ubuntu-latest
    timeout-minutes: 10
    strategy:
      fail-fast: false
      matrix:
        {matrix}
    steps:
      - uses: actions/checkout@v4
{setup}
      - name: {check_name}
        run: {check_cmd}
"""

NODE_SETUP = """        with:
          node-version: ${{ matrix.node }}
          cache: 'npm'
"""
PY_SETUP = """        with:
          python-version: ${{ matrix.python-version }}
"""


def ci_content(branch: str) -> tuple[str, list[str]]:
    todo = []
    if PROFILE == "node":
        body = CI_TMPL.format(
            branch=branch, matrix="node: ['18', '20', '22']", setup=NODE_SETUP,
            check_name="安装依赖并运行 lint / test",
            check_cmd="npm ci\n          npm run lint\n          npm test",
        )
        todo.append("ci.yml 已生成 Node 版；请确认 package.json 里确实有 lint / test 脚本")
    elif PROFILE == "python":
        body = CI_TMPL.format(
            branch=branch, matrix="python-version: ['3.9', '3.12']", setup=PY_SETUP,
            check_name="安装依赖并运行测试",
            check_cmd="python -m pip install --upgrade pip\n          python -m pip install -r requirements-dev.txt\n          python -m pytest -q",
        )
        todo.append("ci.yml 已生成 Python 版；若项目没有 requirements-dev.txt，请改成实际依赖文件")
    elif PROFILE == "go":
        body = CI_TMPL.format(
            branch=branch, matrix="go: ['1.22', '1.23']", setup="",
            check_name="gofmt 与 go vet",
            check_cmd="test -z \"$(gofmt -l .)\"\n          go vet ./...",
        )
        todo.append("ci.yml 已生成 Go 版；gofmt 有未格式化文件时该步骤会失败，属预期行为")
    else:
        body = CI_TMPL.format(
            branch=branch, matrix="python-version: ['3.12']", setup=PY_SETUP,
            check_name="仓库自检（请替换为项目自己的 lint / test）",
            check_cmd="echo 'TODO(agent): 换成项目真实的 lint / test 命令'\n          bash scripts/verify-configs.sh",
        )
        todo.append("ci.yml 为 base 模板：必须把 run 步骤换成项目真实的 lint / test")
    return body, todo


def hook_pre_commit_body() -> tuple[str, list[str]]:
    todo = []
    if PROFILE == "node":
        body = "#!/usr/bin/env sh\n. \"$(dirname \"$0\")/_/husky.sh\"\n\nnpx --no-install lint-staged\n"
        todo.append("pre-commit hook 调用 lint-staged：需在 devDependencies 装 lint-staged 并配好 lint-staged 段")
    elif PROFILE == "python":
        body = "#!/usr/bin/env sh\n. \"$(dirname \"$0\")/_/husky.sh\"\n\npre-commit run --all-files\n"
        todo.append("pre-commit hook 调用 pre-commit：需 pip install pre-commit 并执行一次 pre-commit install")
    elif PROFILE == "go":
        body = "#!/usr/bin/env sh\n. \"$(dirname \"$0\")/_/husky.sh\"\n\ntest -z \"$(gofmt -l .)\"\n"
        todo.append("pre-commit hook 用 gofmt 检查格式；如需更强检查可加 golangci-lint")
    else:
        body = "#!/usr/bin/env sh\n. \"$(dirname \"$0\")/_/husky.sh\"\n\nbash scripts/check-commit-msg.py --help >/dev/null 2>&1 || true\n"
        todo.append("pre-commit hook 为 base 模板：建议换成项目自己的 lint 命令")
    return body, todo


def gitignore_extra() -> str:
    blocks = {
        "node": "\n# ── Node 专属 ──\nnode_modules/\nnpm-debug.log*\n.pnpm-store/\n",
        "python": "\n# ── Python 专属 ──\n__pycache__/\n*.py[cod]\n.venv/\n.pytest_cache/\n.mypy_cache/\n.ruff_cache/\n",
        "go": "\n# ── Go 专属 ──\nbin/\n*.exe\n*.test\n",
        "base": "\n# ── 通用补充（按项目实际调整）──\n*.tmp\n.cache/\n",
    }
    return blocks[PROFILE]


def write(rel: str, content: str, executable: bool = False) -> None:
    dest = TARGET / rel
    if dest.exists() and not FORCE:
        skipped.append(rel)
        return
    if dest.exists() and FORCE:
        shutil.copy2(dest, dest.with_suffix(dest.suffix + ".bak"))
        backed_up.append(rel + " → " + dest.with_suffix(dest.suffix + ".bak").name)
    if DRY:
        created.append(rel + "（dry-run）")
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(content, encoding="utf-8")
    if executable:
        dest.chmod(0o755)
    created.append(rel)


# ── 1) 从清单里挑出本 profile 该有的文件 ──────────────────────────
plan_paths = [m["path"] for m in files_meta if m["path"] in wanted] if files_meta else sorted(wanted)

for rel in plan_paths:
    meta = meta_by_path.get(rel, {})
    # 清单里标成 skip 的文件**不自动生成**（多半含 demo 专属内容或需要真实信息）
    if meta.get("installer") == "skip":
        skipped.append(rel)
        note = (meta.get("notes") or "").strip().replace("\n", " ")[:72]
        todos.append(f"{rel}：工具不自动生成，需人工确认 —— {note}")
        continue

    src = TOOLKIT / rel
    if rel == ".github/workflows/ci.yml":
        branch = subprocess.run(["git", "-C", str(TARGET), "symbolic-ref", "--short", "HEAD"],
                                capture_output=True, text=True).stdout.strip() or "main"
        content, t = ci_content(branch)
        todos.extend(t)
        write(rel, content)
    elif rel == ".github/CODEOWNERS":
        if src.exists():
            content = src.read_text(encoding="utf-8").replace("@wssaidong", f"@{OWNER}")
            write(rel, content)
        else:
            write(rel, f"*    @{OWNER}\n")
    elif rel == ".gitignore":
        content = src.read_text(encoding="utf-8") if src.exists() else ""
        if 'gitignore_extra()' not in content:
            content += gitignore_extra()
        write(rel, content)
    elif rel == ".husky/pre-commit":
        body, t = hook_pre_commit_body()
        todos.extend(t)
        write(rel, body, executable=True)
    elif rel == ".husky/commit-msg":
        body = ("#!/usr/bin/env bash\nset -euo pipefail\nMSG_FILE=\"${1:?需要提交信息文件路径}\"\n"
                "SCRIPT_DIR=\"$(cd \"$(dirname \"$0\")\" && pwd)\"\n"
                "python3 \"${SCRIPT_DIR}/../scripts/check-commit-msg.py\" \"${MSG_FILE}\"\n")
        write(rel, body, executable=True)
    elif src.exists():
        write(rel, src.read_text(encoding="utf-8"))
    else:
        todos.append(f"{rel}：工具包内没有现成模板，需 agent 手工补")

# ── 2) commit-msg hook 依赖的校验器必须一起落地 ────────────────────
if ".husky/commit-msg" in created or any(c.startswith(".husky/commit-msg") for c in created):
    chk_src = TOOLKIT / "scripts" / "check-commit-msg.py"
    chk_dst = TARGET / "scripts" / "check-commit-msg.py"
    if chk_src.exists() and not chk_dst.exists():
        if DRY:
            created.append("scripts/check-commit-msg.py（dry-run）")
        else:
            chk_dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(chk_src, chk_dst)
            chk_dst.chmod(0o755)
            created.append("scripts/check-commit-msg.py")

# ── 3) 仓库级 git 配置（不改全局）──────────────────────────────────
hooks_path = subprocess.run(["git", "-C", str(TARGET), "config", "--local", "core.hooksPath"],
                             capture_output=True, text=True).stdout.strip()
if hooks_path and hooks_path != ".husky":
    todos.append(f"⚠️ 目标仓库 core.hooksPath 已指向 {hooks_path}（未改动）——请人工确认是否要改成 .husky")
elif not DRY:
    subprocess.run(["git", "-C", str(TARGET), "config", "--local", "core.hooksPath", ".husky"], check=False)
    subprocess.run(["git", "-C", str(TARGET), "config", "--local", "commit.template", ".gitmessage"], check=False)
    todos.append("已设置仓库级 git 配置：core.hooksPath=.husky、commit.template=.gitmessage")

# ── 4) 密钥风险扫描（只报告，不改）─────────────────────────────────
tracked_env = subprocess.run(
    ["git", "-C", str(TARGET), "ls-files"], capture_output=True, text=True).stdout.split()
env_hits = [f for f in tracked_env if f.endswith(".env") or f == ".env" or "/.env" in f]
if env_hits:
    todos.append(f"🚨 目标仓库有 .env 类文件被版本控制：{', '.join(env_hits[:5])} —— 若是密钥请立即 git rm --cached 并轮换")

# ── 报告 ───────────────────────────────────────────────────────────
print(f"▌ 将创建（{len(created)}）")
for c in created:
    print(f"  + {c}")
print(f"▌ 保持不变（{len(skipped)}）")
for s in skipped:
    print(f"  = {s}")
if backed_up:
    print(f"▌ 已备份（{len(backed_up)}）")
    for b in backed_up:
        print(f"  ↩ {b}")
if todos:
    print(f"▌ 需要人/agent 处理（{len(todos)}）")
    for t in todos:
        print(f"  ! {t}")
print()
print(f"  合计：新增 {len([c for c in created if 'dry-run' not in c])} · 跳过 {len(skipped)} · 待办 {len(todos)}")
if not DRY:
    print("\n  下一步：")
    print("    git config --local core.hooksPath .husky   # 若上一步未自动设置")
    print("    bash <toolkit>/scripts/verify-configs.sh --target <repo>   # 复检")
PY
rc=$?

echo
if [ "$rc" -ne 0 ]; then
  echo "❌ 标准化失败"
  exit "$rc"
fi
if [ "$DRY" -eq 1 ]; then
  echo "✅ DRY-RUN 结束（未写任何文件）"
else
  echo "✅ 标准化完成"
fi
exit 0
