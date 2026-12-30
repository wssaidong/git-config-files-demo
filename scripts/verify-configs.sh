#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# verify-configs.sh —— Git 配置文件体检（只读）
#
# 两种模式：
#   自检模式：bash scripts/verify-configs.sh
#             检查本仓库（demo），含行为演示级检查
#   体检模式：bash scripts/verify-configs.sh --target <repo>
#             检查任意仓库：缺文件记为"缺失"（不算失败），结构问题才判失败
#
# 零依赖：bash + git + python3（PyYAML 有则用，无则降级）
#
# 对应文章：https://caishaodong-blog.x-wil.com/dev-tools/git-config-files/
# ─────────────────────────────────────────────────────────────
set -uo pipefail

SELF_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$SELF_DIR"
QUIET=0

while [ $# -gt 0 ]; do
  case "$1" in
    --target)  REPO="${2:-}"; shift 2 ;;
    --quiet)   QUIET=1; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

if [ ! -d "$REPO" ]; then
  echo "❌ 目标目录不存在：$REPO" >&2
  exit 2
fi
REPO="$(cd "$REPO" && pwd)"
IS_SELF=0
[ "$REPO" = "$SELF_DIR" ] && IS_SELF=1
cd "$REPO" || exit 2

PASS=0; FAIL=0; SKIP=0; MISS=0

ok()   { PASS=$((PASS + 1)); [ "$QUIET" -eq 1 ] || printf '  ✅ %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  ❌ %s\n' "$1"; [ -n "${2:-}" ] && printf '       ↳ %s\n' "$2"; return 0; }
skip() { SKIP=$((SKIP + 1)); [ "$QUIET" -eq 1 ] || printf '  ⏭️  %s\n' "$1"; }
miss() { MISS=$((MISS + 1)); printf '  📭 %s\n' "$1"; [ -n "${2:-}" ] && printf '       ↳ %s\n' "$2"; return 0; }
sec()  { [ "$QUIET" -eq 1 ] || printf '\n▌ %s\n' "$1"; }
has()  { grep -q -- "$2" "$1" 2>/dev/null && return 0 || return 1; }

# 体检模式下"缺文件"= 缺失（不判失败）；自检模式下"缺文件"= 失败
need() {
  if [ -f "$1" ]; then return 0; fi
  if [ "$IS_SELF" -eq 1 ]; then bad "$1 缺失" "$2"; else miss "$1 缺失" "$2"; fi
  return 1
}

printf '╔══════════════════════════════════════════════════════════╗\n'
printf '║  Git 配置文件体检 · %-44s ║\n' "$(basename "$REPO")"
if [ "$IS_SELF" -eq 1 ]; then MODE='自检（demo 仓库，含行为演示）'; else MODE='体检（外部仓库，只读不改）'; fi
printf '║  模式: %s\n' "$MODE"
printf '╚══════════════════════════════════════════════════════════╝\n'

# ─────────────────────────────────────────────────────────────
sec "[C1] .gitignore —— 不追踪什么"
# ─────────────────────────────────────────────────────────────
if need .gitignore "决定哪些文件不进版本库"; then
  if [ "$IS_SELF" -eq 1 ]; then
    out=$(git check-ignore -v samples/build/app.js 2>/dev/null)
    if [ -n "$out" ] && printf '%s' "$out" | grep -q 'build/'; then
      ok "目录规则生效：samples/build/app.js ← $(printf '%s' "$out" | awk '{print $2" "$3}')"
    else
      bad "目录规则未生效" "期望被 build/ 规则命中，实际: ${out:-无}"
    fi
    if git check-ignore -q samples/keep.log 2>/dev/null; then
      bad "否定规则未生效" "samples/keep.log 被 *.log 忽略后没有用 !samples/keep.log 救回来"
    else
      ok "否定规则生效：samples/keep.log 不再被忽略（后写的规则赢）"
    fi
    out=$(git check-ignore -v samples/sub/nested.log 2>/dev/null)
    if [ -n "$out" ] && printf '%s' "$out" | grep -q '\*\.log'; then
      ok "通配规则生效：samples/sub/nested.log ← *.log"
    else
      bad "通配规则未生效" "实际: ${out:-无}"
    fi
    if git ls-files --error-unmatch samples/tracked-but-ignored.txt >/dev/null 2>&1; then
      # ⚠️ 已追踪文件用默认的 check-ignore 查不到（它只对未追踪路径生效），
      #    必须加 --no-index 才能看到"规则其实命中了它"——这正是忽略规则对已追踪文件无效的机制
      out=$(git check-ignore -v --no-index samples/tracked-but-ignored.txt 2>/dev/null)
      if [ -n "$out" ]; then
        ok "已追踪文件：忽略规则依然命中它（--no-index 可见），但它在索引里 → 规则对它无效"
      else
        bad "已追踪文件演示失效" "文件已追踪但 check-ignore --no-index 没命中规则"
      fi
    else
      bad "已追踪文件演示缺失" "samples/tracked-but-ignored.txt 未被提交（需 git add -f）"
    fi
  else
    n=$(grep -cvE '^\s*(#|$)' .gitignore 2>/dev/null)
    if [ "${n:-0}" -gt 0 ]; then ok "存在 $n 条有效忽略规则"
    else bad ".gitignore 里没有任何有效规则"; fi
    if has .gitignore '\.env'; then ok "含 .env 保护规则"; else bad "未忽略 .env（密钥泄露风险）"; fi
    if has .gitignore '!'; then ok "含否定规则示例"; else skip "没有否定规则（可选）"; fi
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C2] .gitattributes —— 怎么处理文件"
# ─────────────────────────────────────────────────────────────
if need .gitattributes "决定换行符/二进制/diff/LFS 行为"; then
  if [ "$IS_SELF" -eq 1 ]; then
    attr=$(git check-attr text eol -- samples/windows/legacy.bat 2>/dev/null)
    if printf '%s' "$attr" | grep -q 'eol: crlf' && printf '%s' "$attr" | grep -q 'text: set'; then
      ok "Windows 脚本强制 CRLF：$(printf '%s' "$attr" | tr '\n' ' ')"
    else
      bad ".bat 的 eol 未设为 crlf" "$attr"
    fi
    attr=$(git check-attr text -- samples/binary/logo.png 2>/dev/null)
    if printf '%s' "$attr" | grep -q 'text: unset'; then
      ok "二进制文件被标记为 -text（禁止行尾转换）"
    else
      bad "二进制文件未标记 -text" "$attr"
    fi
    attr=$(git check-attr eol -- samples/app.js 2>/dev/null)
    if printf '%s' "$attr" | grep -q 'eol: lf'; then
      ok "普通文本统一 LF 检出"
    else
      bad "文本未统一为 eol=lf" "$attr"
    fi
    attr=$(git check-attr linguist-generated -- samples/generated/bundle.js 2>/dev/null)
    if printf '%s' "$attr" | grep -q 'linguist-generated: set'; then
      ok "生成物已标记 linguist-generated（GitHub 语言统计会忽略）"
    else
      bad "生成物未标记 linguist-generated" "$attr"
    fi
    eol=$(git ls-files --eol samples/app.js 2>/dev/null)
    if [ -n "$eol" ]; then
      ok "git ls-files --eol 实测：$(printf '%s' "$eol" | awk '{print $1" "$2" "$3" "$4}')"
    else
      skip "git ls-files --eol 无输出（文件尚未进入索引）"
    fi
  else
    if has .gitattributes 'eol=lf'; then ok "含 eol=lf 统一行尾"; else bad "未统一行尾（跨平台会打架）"; fi
    if has .gitattributes 'binary'; then ok "含二进制标记"; else skip "没有二进制标记（可选）"; fi
    if has .gitattributes 'linguist-generated'; then ok "含 linguist-generated 标记"; else skip "没有 linguist 标记（可选）"; fi
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C3] .editorconfig —— 统一编辑器风格"
# ─────────────────────────────────────────────────────────────
if need .editorconfig "统一缩进/换行/尾空格"; then
  res=$(python3 - <<'PY' 2>&1
import fnmatch, re, sys
# ⚠️ 不能用 configparser：EditorConfig 规范要求 root = true 出现在**第一个段之前**，
#    而 configparser 遇到没有段头的首行会直接抛 MissingSectionHeaderError。
sections, cur = {}, None
for raw in open('.editorconfig', encoding='utf-8'):
    line = raw.strip()
    if not line or line.startswith('#') or line.startswith(';'):
        continue
    m = re.match(r'^\[(.+)\]$', line)
    if m:
        cur = m.group(1)
        sections.setdefault(cur, {})
        continue
    if '=' in line and cur is not None:
        k, _, v = line.partition('=')
        sections[cur][k.strip()] = v.strip()
base = sections.get('*')
if not base:
    print('ERR:缺少 [*] 基础段'); sys.exit(1)
def resolve(path):
    out = dict(base)
    for sec, kv in sections.items():
        if sec == '*': continue
        if fnmatch.fnmatch(path, sec):
            out.update(kv)
    return out
checks = [('main.py','indent_size','4'), ('app.js','indent_size','2'),
          ('README.md','trim_trailing_whitespace','false'), ('Makefile','indent_style','tab')]
bad = []
for path, key, want in checks:
    got = resolve(path).get(key)
    if got != want: bad.append(f'{path}: {key} 期望 {want} 实际 {got}')
    else: print(f'OK {path} {key}={got}')
if bad: print('ERR ' + '; '.join(bad)); sys.exit(1)
PY
)
  if [ $? -eq 0 ]; then
    printf '%s\n' "$res" | while IFS= read -r line; do ok "${line#OK }"; done
  else
    bad ".editorconfig 解析或取值不符" "$(printf '%s' "$res" | grep '^ERR' | head -3)"
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C4] .gitmessage —— 提交信息模板"
# ─────────────────────────────────────────────────────────────
if need .gitmessage "规范提交信息写法"; then
  if has .gitmessage '<type>'; then ok "模板含 <type> 骨架"; else bad ".gitmessage 缺少类型骨架"; fi
  if has .gitmessage 'BREAKING CHANGE'; then ok "模板说明了破坏性变更写法"; else skip "未说明 BREAKING CHANGE（可选）"; fi
  tpl=$(git config --local commit.template 2>/dev/null)
  if [ -n "$tpl" ]; then
    if [ "$tpl" = ".gitmessage" ]; then ok "本仓库已配置 commit.template = .gitmessage"
    else bad "commit.template 指向了别处" "$tpl"; fi
  else
    skip "未配置 commit.template（bash scripts/bootstrap.sh 可一键配置）"
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C5] commitlint.config.js —— 提交信息规则"
# ─────────────────────────────────────────────────────────────
if [ -f commitlint.config.js ]; then
  if has commitlint.config.js '@commitlint/config-conventional'; then ok "继承 conventional 规范"
  else bad "未继承 @commitlint/config-conventional"; fi
  if has commitlint.config.js "header-max-length"; then ok "限制主题行长度"; else bad "缺少 header-max-length 规则"; fi
  if command -v node >/dev/null 2>&1; then
    if node --check commitlint.config.js >/dev/null 2>&1; then ok "node 语法校验通过（node $(node -v)）"
    else bad "commitlint.config.js 语法错误"; fi
  else
    skip "未安装 node，跳过 JS 语法校验"
  fi
else
  skip "无 commitlint.config.js（零依赖替代：scripts/check-commit-msg.py）"
fi

# ─────────────────────────────────────────────────────────────
sec "[C6] .husky —— 把 hook 纳入版本控制"
# ─────────────────────────────────────────────────────────────
if [ -d .husky ]; then
  for h in pre-commit commit-msg; do
    if [ -x ".husky/$h" ]; then ok ".husky/$h 已入库且可执行（mode 755）"
    elif [ -f ".husky/$h" ]; then bad ".husky/$h 不可执行" "需要 chmod +x"
    else bad ".husky/$h 缺失"; fi
  done
  hp=$(git config --local core.hooksPath 2>/dev/null)
  if [ "$hp" = ".husky" ]; then ok "core.hooksPath = .husky（钩子对每个克隆者生效）"
  elif [ -z "$hp" ]; then skip "未设置 core.hooksPath（bash scripts/bootstrap.sh 可一键配置）"
  else bad "core.hooksPath 指向了别处" "$hp"; fi
  if [ -d .git/hooks ] && [ -z "$(git ls-files .git/hooks 2>/dev/null)" ]; then
    ok ".git/hooks/ 存在但不在版本控制里 → 这就是为什么要用 .husky"
  fi
else
  if [ "$IS_SELF" -eq 1 ]; then bad ".husky/ 目录不存在"; else miss ".husky/ 目录缺失" "用 standardize.sh --profile base 补齐"; fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C7] GitHub Actions —— 自动化检查"
# ─────────────────────────────────────────────────────────────
wf=""
for f in .github/workflows/*.yml .github/workflows/*.yaml; do [ -f "$f" ] && wf="$f" && break; done
if [ -n "$wf" ]; then
  res=$(python3 - "$wf" "$IS_SELF" <<'PY' 2>&1
import sys
try:
    import yaml
except ImportError:
    print('SKIP no-yaml'); sys.exit(2)
path, is_self = sys.argv[1], sys.argv[2] == '1'
d = yaml.safe_load(open(path))
errs = []
if d.get('on', d.get(True)) is None: errs.append('缺少 on 触发器')
conc = d.get('concurrency') or {}
if not conc.get('cancel-in-progress'): errs.append('缺少 concurrency.cancel-in-progress')
if 'permissions' not in d: errs.append('缺少 permissions 最小权限声明')
jobs = d.get('jobs') or {}
if not jobs: errs.append('没有 jobs')
for name, job in jobs.items():
    if 'timeout-minutes' not in job: errs.append(f'job {name} 缺少 timeout-minutes')
if is_self and 'scripts/verify-configs.sh' not in str(d):
    errs.append('工作流没有调用自检脚本')
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
print(f'OK 触发器/并发取消/最小权限/超时 四项齐备（{path}）')
PY
)
  code=$?
  if [ $code -eq 0 ]; then ok "${res#OK }"
  elif [ $code -eq 2 ]; then skip "无 PyYAML，跳过 YAML 结构校验"
  else bad "CI 工作流结构不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"; fi
else
  if [ "$IS_SELF" -eq 1 ]; then bad ".github/workflows/ 下没有 CI 配置"; else miss "没有 CI workflow" "用 standardize.sh 补齐"; fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C8] CODEOWNERS —— 评审路由"
# ─────────────────────────────────────────────────────────────
if need .github/CODEOWNERS "改到谁的文件就自动请谁评审"; then
  res=$(python3 - <<'PY' 2>&1
import fnmatch, sys
errs, owners = [], []
for raw in open('.github/CODEOWNERS'):
    line = raw.split('#')[0].strip()
    if not line: continue
    parts = line.split()
    if len(parts) < 2: errs.append(f'行缺少 owner: {raw.strip()}'); continue
    pat, own = parts[0], parts[1:]
    if ',' in ' '.join(own): errs.append(f'owner 用逗号分隔（应为空格）: {raw.strip()}')
    owners.append((pat, own))
def match(path):
    hit = None
    for pat, own in owners:
        p = pat.rstrip('/')
        if pat.startswith('/'):
            if path == pat or path.startswith(pat + '/'): hit = (pat, own)
        elif fnmatch.fnmatch(path, pat) or path.startswith(p + '/') or fnmatch.fnmatch(path, pat + '/*'):
            hit = (pat, own)
    return hit
if not owners: errs.append('CODEOWNERS 里没有任何规则')
for t in ('README.md', 'scripts/check-commit-msg.py'):
    m = match(t)
    if not m: errs.append(f'{t} 没有匹配到规则')
    else: print(f'OK {t} → {m[1][0]}（规则 {m[0]}）')
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    printf '%s\n' "$res" | while IFS= read -r line; do ok "${line#OK }"; done
  else
    bad "CODEOWNERS 规则不达标" "$(printf '%s' "$res" | grep '^ERR' | head -3)"
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C9] dependabot —— 依赖自动升级"
# ─────────────────────────────────────────────────────────────
if [ -f .github/dependabot.yml ]; then
  res=$(python3 - <<'PY' 2>&1
import sys
try:
    import yaml
except ImportError:
    print('SKIP no-yaml'); sys.exit(2)
d = yaml.safe_load(open('.github/dependabot.yml'))
errs = []
ups = d.get('updates') or []
if not ups: errs.append('没有 updates')
for u in ups:
    if not (u.get('schedule') or {}).get('interval'): errs.append('缺少 schedule.interval')
    if not u.get('groups'): errs.append('缺少 groups 分组（否则一次升级会开几十个 PR）')
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
print('OK 更新项已按 groups 分组（避免 PR 轰炸）')
PY
)
  code=$?
  if [ $code -eq 0 ]; then ok "${res#OK }"
  elif [ $code -eq 2 ]; then skip "无 PyYAML，跳过 YAML 结构校验"
  else bad "dependabot 配置不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"; fi
else
  skip "无 .github/dependabot.yml（可选）"
fi

# ─────────────────────────────────────────────────────────────
sec "[C10] .git-blame-ignore-revs —— 让 blame 跳过格式化提交"
# ─────────────────────────────────────────────────────────────
if [ -f .git-blame-ignore-revs ]; then
  sha=$(grep -vE '^\s*(#|$)' .git-blame-ignore-revs | head -1 | tr -d '[:space:]')
  if [ -z "$sha" ]; then
    skip "文件存在但还没有记录任何 SHA"
  elif printf '%s' "$sha" | grep -qE '^[0-9a-f]{40}$'; then
    ok "记录的 SHA 格式合法：${sha:0:12}…"
    if git cat-file -e "${sha}^{commit}" 2>/dev/null; then ok "该 SHA 确实存在于本仓库历史中"
    else bad "记录的 SHA 在仓库历史里不存在" "$sha"; fi
  else
    bad ".git-blame-ignore-revs 里没有合法的 40 位 SHA" "实际: ${sha:-空}"
  fi
else
  skip "无 .git-blame-ignore-revs（可选）"
fi

# ─────────────────────────────────────────────────────────────
sec "[C11] .mailmap —— 合并同一作者的多身份"
# ─────────────────────────────────────────────────────────────
if [ -f .mailmap ]; then
  # ⚠️ 不要写成 `git log ... | grep -q`：grep -q 命中即退出 → git log 收到 SIGPIPE →
  #    在 `set -o pipefail` 下整个管道状态非零，会把"匹配成功"误判成"匹配失败"。
  #    先把输出抓进变量，再判断。
  mapped=$(git log -n 20 --use-mailmap --format='%aN <%aE>' 2>/dev/null || true)
  if printf '%s' "$mapped" | grep -qi 'Wilson'; then
    ok "git log --use-mailmap 已把工作身份合并到主身份 Wilson"
  else
    bad "mailmap 未生效" "用 --use-mailmap 后仍看不到规范身份"
  fi
  raw_all=$(git log --no-use-mailmap --format='%aE' 2>/dev/null || true)
  raw=$(printf '%s\n' "$raw_all" | grep -c '@work.com' || true)
  if [ "${raw:-0}" -gt 0 ]; then
    ok "原始历史里确实存在 @work.com 身份（${raw} 个提交）→ 映射真的在起作用"
    ok "对照：原始 $(printf '%s\n' "$raw_all" | head -1) → 映射后 $(printf '%s' "$mapped" | head -1)"
  else
    skip "历史里没有 @work.com 身份的提交"
  fi
else
  skip "无 .mailmap（可选）"
fi

# ─────────────────────────────────────────────────────────────
sec "[C12] .pre-commit-config.yaml —— 提交前检查"
# ─────────────────────────────────────────────────────────────
if [ -f .pre-commit-config.yaml ]; then
  res=$(python3 - <<'PY' 2>&1
import sys
try:
    import yaml
except ImportError:
    print('SKIP no-yaml'); sys.exit(2)
d = yaml.safe_load(open('.pre-commit-config.yaml'))
ids = [h.get('id') for r in (d.get('repos') or []) for h in (r.get('hooks') or [])]
errs = []
for need in ('detect-private-key', 'check-added-large-files', 'trailing-whitespace'):
    if need not in ids: errs.append(f'缺少 hook: {need}')
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
print(f'OK 共 {len(ids)} 个 hook，含密钥检测与大文件拦截')
PY
)
  code=$?
  if [ $code -eq 0 ]; then ok "${res#OK }"
  elif [ $code -eq 2 ]; then skip "无 PyYAML，跳过 YAML 结构校验"
  else bad "pre-commit 配置不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"; fi
else
  skip "无 .pre-commit-config.yaml（Python 项目建议加）"
fi

# ─────────────────────────────────────────────────────────────
# C13 / C14 只对本仓库有意义（全局配置样例 / Node 工具链）
if [ "$IS_SELF" -eq 1 ]; then
  sec "[C13] docs/gitconfig-global.example —— 全局配置样例"
  if need docs/gitconfig-global.example "个人全局 git 配置的推荐写法"; then
    res=$(python3 - <<'PY' 2>&1
import configparser, sys
cp = configparser.ConfigParser(strict=False)
cp.read('docs/gitconfig-global.example')
errs = []
for sec in ('user','core','pull','rebase','push','fetch','rerere','merge','diff','alias'):
    if not cp.has_section(sec): errs.append(f'缺少 [{sec}] 段')
core = cp['core'] if cp.has_section('core') else {}
if core.get('hooksPath') != '.husky': errs.append('core.hooksPath 应为 .husky')
pull = cp['pull'] if cp.has_section('pull') else {}
if pull.get('rebase') != 'true': errs.append('pull.rebase 应为 true')
raw = open('docs/gitconfig-global.example').read()
for line in raw.splitlines():
    line = line.strip()
    if line.startswith('[includeIf "gitdir:') and not line.rstrip('"]').endswith('/'):
        errs.append('includeIf 的 gitdir 缺结尾斜杠: ' + line)
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
print('OK 10 个配置段齐备，includeIf 目录写法带结尾斜杠')
PY
)
    if [ $? -eq 0 ]; then ok "${res#OK }"; else bad "全局配置样例不达标" "$(printf '%s' "$res" | grep '^ERR' | head -3)"; fi
  fi

  sec "[C14] package.json —— lint-staged 配置"
  if need package.json "Node 项目的依赖与脚本"; then
    res=$(python3 - <<'PY' 2>&1
import json, sys
d = json.load(open('package.json'))
errs = []
ls = d.get('lint-staged') or {}
if not ls: errs.append('缺少 lint-staged 配置')
if 'verify' not in (d.get('scripts') or {}): errs.append('缺少 npm run verify 脚本')
if errs: print('ERR ' + '; '.join(errs)); sys.exit(1)
print(f"OK lint-staged 覆盖 {len(ls)} 类文件，npm run verify 已接线")
PY
)
    if [ $? -eq 0 ]; then ok "${res#OK }"; else bad "package.json 不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"; fi
  fi
fi

# ─────────────────────────────────────────────────────────────
sec "[C15] 端到端：提交信息校验器自测"
# ─────────────────────────────────────────────────────────────
if [ -f scripts/check-commit-msg.py ]; then
  tmp_ok=$(mktemp); tmp_bad=$(mktemp)
  printf 'feat(regime): 弱市环境改为不开仓\n' > "$tmp_ok"
  printf 'fix stuff\n' > "$tmp_bad"
  if python3 scripts/check-commit-msg.py "$tmp_ok" >/dev/null 2>&1; then ok "合法提交信息通过校验"
  else bad "合法提交信息被误拒"; fi
  if python3 scripts/check-commit-msg.py "$tmp_bad" >/dev/null 2>&1; then bad "非法提交信息（fix stuff）竟然通过了校验"
  else ok "非法提交信息被正确拒绝"; fi
  # --range 模式的回归测试。
  # ⚠️ 不能拿本仓库自己的 HEAD~1..HEAD 当样本：GitHub 的 PR checkout 是**合并提交**
  #    （refs/pull/N/merge），HEAD 的信息是 "Merge xxx into yyy"，本身就不符合规范 →
  #    会把"测试通过"变成"测试误报"。这里用临时仓库造固定夹具，结果可复现。
  tmprepo=$(mktemp -d)
  if ( cd "$tmprepo" && git init -q -b main && git config user.email t@t && git config user.name T \
       && printf 'a\n' > a.txt && git add a.txt && git commit -q -m "feat(demo): 合法提交" \
       && printf 'b\n' > b.txt && git add b.txt && git commit -q -m "fix stuff" \
       && printf 'c\n' > c.txt && git add c.txt && git commit -q -m "fix(demo): 又一条合法提交" ) >/dev/null 2>&1; then
    if ( cd "$tmprepo" && python3 "$SELF_DIR/scripts/check-commit-msg.py" --range HEAD~1..HEAD ) >/dev/null 2>&1; then
      ok "--range 模式可用（区间内只有合规提交时通过）"
    else
      bad "--range 模式误报" "区间内只有合规提交却判定不通过"
    fi
    if ( cd "$tmprepo" && python3 "$SELF_DIR/scripts/check-commit-msg.py" --range HEAD~2..HEAD~1 ) >/dev/null 2>&1; then
      bad "--range 模式漏报" "区间内含 'fix stuff' 却判定通过"
    else
      ok "--range 模式能抓出区间内的违规提交"
    fi
    rm -rf "$tmprepo"
  else
    skip "无法创建临时仓库，跳过 --range 回归测试"
  fi
  rm -f "$tmp_ok" "$tmp_bad"
else
  skip "无 scripts/check-commit-msg.py"
fi

# ─────────────────────────────────────────────────────────────
# C16 只对本仓库有意义（改造工具自测）
if [ "$IS_SELF" -eq 1 ]; then
  sec "[C16] standardize.sh —— 改造工具自测"
  tmpd=$(mktemp -d)
  if ( cd "$tmpd" && git init -q -b main && git config user.email t@t && git config user.name T ) >/dev/null 2>&1; then
    out=$(bash "$SELF_DIR/scripts/standardize.sh" --target "$tmpd" --profile node --dry-run 2>&1)
    if printf '%s' "$out" | grep -q '\.editorconfig'; then ok "dry-run 能规划出待补齐文件"
    else bad "standardize.sh dry-run 未产出规划"; fi
    bash "$SELF_DIR/scripts/standardize.sh" --target "$tmpd" --profile node >/dev/null 2>&1
    for f in .gitignore .editorconfig .gitmessage .husky/pre-commit .github/workflows/ci.yml .github/CODEOWNERS; do
      if [ -f "$tmpd/$f" ]; then ok "已落地 $f"; else bad "未落地 $f"; fi
    done
    if [ -x "$tmpd/.husky/pre-commit" ]; then ok "落地的 hook 权限为 755"; else bad "落地 hook 权限不是 755"; fi
    if grep -q 'lint-staged' "$tmpd/.husky/pre-commit"; then ok "node profile 的 hook 已换成 lint-staged"; else bad "node profile hook 内容不对"; fi
    if grep -qE '@[A-Za-z0-9_-]+' "$tmpd/.github/CODEOWNERS" 2>/dev/null; then ok "CODEOWNERS 已填入 owner"; else bad "CODEOWNERS owner 未填充"; fi
    rm -rf "$tmpd"
  else
    skip "无法创建临时仓库，跳过"
  fi
fi

# ─────────────────────────────────────────────────────────────
printf '\n══════════════════════════════════════════════════════════\n'
if [ "$QUIET" -eq 1 ]; then
  [ "$FAIL" -eq 0 ] || printf '体检失败：%d 项不通过\n' "$FAIL"
else
  printf '  通过 %d · 失败 %d · 缺失 %d · 跳过 %d\n' "$PASS" "$FAIL" "$MISS" "$SKIP"
  if [ "$FAIL" -eq 0 ]; then printf '  🎉 无结构性问题\n'; else printf '  ⚠️  有 %d 项不达标\n' "$FAIL"; fi
  if [ "$MISS" -gt 0 ] && [ "$IS_SELF" -eq 0 ]; then
    printf '  📭 缺失 %d 个文件 —— 用 standardize.sh --target <repo> 补齐\n' "$MISS"
  fi
fi
printf '══════════════════════════════════════════════════════════\n'

[ "$FAIL" -eq 0 ] || exit 1
exit 0
