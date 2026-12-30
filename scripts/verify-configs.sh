#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# verify-configs.sh —— 本 demo 的核心：逐条验证每个 Git 配置文件
#                      **真的生效**（不是检查文件存在，是检查行为）
#
# 零依赖：只需要 bash + git + python3。CI 与 pre-commit 都跑它。
# 用法：
#   bash scripts/verify-configs.sh            # 完整输出
#   bash scripts/verify-configs.sh --quiet    # 只在失败时输出（给 hook 用）
#
# 对应文章：https://caishaodong-blog.x-wil.com/dev-tools/git-config-files/
# ─────────────────────────────────────────────────────────────
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
REPO="$(pwd)"

PASS=0
FAIL=0
SKIP=0
QUIET=0
[ "${1:-}" = "--quiet" ] && QUIET=1

ok()   { PASS=$((PASS + 1)); [ "$QUIET" -eq 1 ] || printf '  ✅ %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  ❌ %s\n' "$1"; [ -n "${2:-}" ] && printf '       ↳ %s\n' "$2"; return 0; }
skip() { SKIP=$((SKIP + 1)); [ "$QUIET" -eq 1 ] || printf '  ⏭️  %s\n' "$1"; }
sec()  { [ "$QUIET" -eq 1 ] || printf '\n▌ %s\n' "$1"; }
has()  { grep -q -- "$2" "$1" 2>/dev/null && return 0 || return 1; }

printf '╔══════════════════════════════════════════════════════════╗\n'
printf '║  Git 配置文件行为自检 · git-config-files-demo              ║\n'
printf '║  仓库: %-52s ║\n' "$REPO"
printf '╚══════════════════════════════════════════════════════════╝\n'

# ─────────────────────────────────────────────────────────────
sec "[C1] .gitignore —— 不追踪什么"
# ─────────────────────────────────────────────────────────────
if [ -f .gitignore ]; then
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
    out=$(git check-ignore -v samples/tracked-but-ignored.txt 2>/dev/null)
    if [ -n "$out" ]; then
      ok "已追踪文件仍在索引里，但 .gitignore 依然命中它 → 证明忽略规则对已追踪文件无效"
    else
      bad "已追踪文件演示失效" "文件已被追踪但 check-ignore 没有命中规则"
    fi
  else
    bad "已追踪文件演示缺失" "samples/tracked-but-ignored.txt 未被提交（需 git add -f）"
  fi
else
  bad ".gitignore 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C2] .gitattributes —— 怎么处理文件"
# ─────────────────────────────────────────────────────────────
if [ -f .gitattributes ]; then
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
  bad ".gitattributes 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C3] .editorconfig —— 统一编辑器风格"
# ─────────────────────────────────────────────────────────────
if [ -f .editorconfig ]; then
  res=$(python3 - <<'PY' 2>&1
import configparser, fnmatch, sys
cp = configparser.ConfigParser(strict=False)
cp.read('.editorconfig')
if not cp.has_section('*'):
    print('ERR:缺少 [*] 基础段'); sys.exit(1)

def resolve(path):
    out = dict(cp['*'])
    for sec in cp.sections():
        if sec == '*':
            continue
        pat = sec
        if fnmatch.fnmatch(path, pat):
            for k, v in cp[sec].items():
                out[k] = v
    return out

checks = [
    ('main.py', 'indent_size', '4'),
    ('app.js', 'indent_size', '2'),
    ('README.md', 'trim_trailing_whitespace', 'false'),
    ('Makefile', 'indent_style', 'tab'),
]
bad = []
for path, key, want in checks:
    got = resolve(path).get(key)
    if got != want:
        bad.append(f'{path}: {key} 期望 {want} 实际 {got}')
    else:
        print(f'OK {path} {key}={got}')
if bad:
    print('ERR ' + '; '.join(bad)); sys.exit(1)
PY
)
  if [ $? -eq 0 ]; then
    printf '%s\n' "$res" | while IFS= read -r line; do ok "${line#OK }"; done
  else
    bad ".editorconfig 解析或取值不符" "$(printf '%s' "$res" | grep '^ERR' | head -3)"
  fi
else
  bad ".editorconfig 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C4] .gitmessage —— 提交信息模板"
# ─────────────────────────────────────────────────────────────
if [ -f .gitmessage ]; then
  if has .gitmessage 'feat(<scope>):'; then
    ok "模板含 <type>(<scope>): 骨架"
  else
    bad ".gitmessage 缺少类型骨架"
  fi
  if has .gitmessage 'BREAKING CHANGE'; then
    ok "模板说明了破坏性变更写法"
  else
    bad ".gitmessage 未说明 BREAKING CHANGE"
  fi
  tpl=$(git config --local commit.template 2>/dev/null)
  if [ -n "$tpl" ]; then
    if [ "$tpl" = ".gitmessage" ]; then
      ok "本仓库已配置 commit.template = .gitmessage"
    else
      bad "commit.template 指向了别处" "$tpl"
    fi
  else
    skip "本仓库未配置 commit.template（跑 scripts/bootstrap.sh 可一键配置）"
  fi
else
  bad ".gitmessage 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C5] commitlint.config.js —— 提交信息规则"
# ─────────────────────────────────────────────────────────────
if [ -f commitlint.config.js ]; then
  if has commitlint.config.js '@commitlint/config-conventional'; then
    ok "继承 conventional 规范"
  else
    bad "未继承 @commitlint/config-conventional"
  fi
  if has commitlint.config.js "'header-max-length'"; then
    ok "限制主题行长度（header-max-length）"
  else
    bad "缺少 header-max-length 规则"
  fi
  if command -v node >/dev/null 2>&1; then
    if node --check commitlint.config.js >/dev/null 2>&1; then
      ok "node 语法校验通过（node $(node -v)）"
    else
      bad "commitlint.config.js 语法错误"
    fi
  else
    skip "未安装 node，跳过 JS 语法校验"
  fi
else
  bad "commitlint.config.js 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C6] .husky —— 把 hook 纳入版本控制"
# ─────────────────────────────────────────────────────────────
if [ -d .husky ]; then
  for h in pre-commit commit-msg; do
    if [ -x ".husky/$h" ]; then
      ok ".husky/$h 已入库且可执行（mode 755）"
    elif [ -f ".husky/$h" ]; then
      bad ".husky/$h 不可执行" "需要 chmod +x"
    else
      bad ".husky/$h 缺失"
    fi
  done
  hp=$(git config --local core.hooksPath 2>/dev/null)
  if [ "$hp" = ".husky" ]; then
    ok "core.hooksPath = .husky（钩子对每个克隆者生效）"
  elif [ -z "$hp" ]; then
    skip "未设置 core.hooksPath（跑 scripts/bootstrap.sh 可一键配置）"
  else
    bad "core.hooksPath 指向了别处" "$hp"
  fi
  if [ -d .git/hooks ] && [ -z "$(git ls-files .git/hooks 2>/dev/null)" ]; then
    ok ".git/hooks/ 存在但不在版本控制里 → 这就是为什么要用 .husky"
  else
    skip ".git/hooks/ 状态异常"
  fi
else
  bad ".husky/ 目录不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C7] .github/workflows/ci.yml —— 自动化检查"
# ─────────────────────────────────────────────────────────────
if [ -f .github/workflows/ci.yml ]; then
  res=$(python3 - <<'PY' 2>&1
import sys
try:
    import yaml
except ImportError:
    print('SKIP no-yaml'); sys.exit(2)
d = yaml.safe_load(open('.github/workflows/ci.yml'))
errs = []
on = d.get('on', d.get(True))
if on is None: errs.append('缺少 on 触发器')
conc = d.get('concurrency') or {}
if not conc.get('cancel-in-progress'): errs.append('缺少 concurrency.cancel-in-progress')
if 'permissions' not in d: errs.append('缺少 permissions 最小权限声明')
jobs = d.get('jobs') or {}
if not jobs: errs.append('没有 jobs')
for name, job in jobs.items():
    if 'timeout-minutes' not in job: errs.append(f'job {name} 缺少 timeout-minutes')
    if 'strategy' not in job and 'matrix' not in str(job): errs.append(f'job {name} 没有 matrix')
steps = str(d)
if 'scripts/verify-configs.sh' not in steps: errs.append('工作流没有调用自检脚本')
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
print('OK 触发器/并发取消/最小权限/超时/矩阵/调用自检 六项齐备')
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    ok "${res#OK }"
  elif [ $code -eq 2 ]; then
    skip "无 PyYAML，跳过 YAML 结构校验"
  else
    bad "CI 工作流结构不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"
  fi
else
  bad ".github/workflows/ci.yml 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C8] .github/CODEOWNERS —— 评审路由"
# ─────────────────────────────────────────────────────────────
if [ -f .github/CODEOWNERS ]; then
  res=$(python3 - <<'PY' 2>&1
import fnmatch, sys
errs = []
owners = []
for raw in open('.github/CODEOWNERS'):
    line = raw.split('#')[0].strip()
    if not line: continue
    parts = line.split()
    if len(parts) < 2:
        errs.append(f'行缺少 owner: {raw.strip()}'); continue
    pat, own = parts[0], parts[1:]
    if ',' in ' '.join(own):
        errs.append(f'owner 用逗号分隔（应为空格）: {raw.strip()}')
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

for target in ('samples/app.js', '.github/workflows/ci.yml', 'README.md'):
    m = match(target)
    if not m:
        errs.append(f'{target} 没有匹配到任何 CODEOWNERS 规则')
    else:
        print(f'OK {target} → {m[1][0]}（规则 {m[0]}）')
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    printf '%s\n' "$res" | while IFS= read -r line; do ok "${line#OK }"; done
  else
    bad "CODEOWNERS 规则不达标" "$(printf '%s' "$res" | grep '^ERR' | head -3)"
  fi
else
  bad ".github/CODEOWNERS 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C9] .github/dependabot.yml —— 依赖自动升级"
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
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
print('OK 更新项已按 groups 分组（避免 PR 轰炸）')
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    ok "${res#OK }"
  elif [ $code -eq 2 ]; then
    skip "无 PyYAML，跳过 YAML 结构校验"
  else
    bad "dependabot 配置不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"
  fi
else
  bad ".github/dependabot.yml 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C10] .git-blame-ignore-revs —— 让 blame 跳过格式化提交"
# ─────────────────────────────────────────────────────────────
if [ -f .git-blame-ignore-revs ]; then
  sha=$(grep -vE '^\s*(#|$)' .git-blame-ignore-revs | head -1 | tr -d '[:space:]')
  if printf '%s' "$sha" | grep -qE '^[0-9a-f]{40}$'; then
    ok "记录的 SHA 格式合法：${sha:0:12}…"
    if git cat-file -e "${sha}^{commit}" 2>/dev/null; then
      ok "该 SHA 确实存在于本仓库历史中"
    else
      bad "记录的 SHA 在仓库历史里不存在" "$sha"
    fi
  else
    bad ".git-blame-ignore-revs 里没有合法的 40 位 SHA" "实际: ${sha:-空}"
  fi
else
  bad ".git-blame-ignore-revs 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C11] .mailmap —— 合并同一作者的多身份"
# ─────────────────────────────────────────────────────────────
if [ -f .mailmap ]; then
  if git log --use-mailmap --format='%aN <%aE>' 2>/dev/null | grep -qi 'Wilson'; then
    ok "git log --use-mailmap 已把工作身份合并到主身份 Wilson"
  else
    bad "mailmap 未生效" "用 --use-mailmap 后仍看不到规范身份"
  fi
  raw=$(git log --format='%aE' 2>/dev/null | grep -c '@work.com' || true)
  if [ "${raw:-0}" -gt 0 ]; then
    ok "原始历史里确实存在 @work.com 身份（${raw} 个提交），说明映射是真的在干活"
  else
    skip "历史里没有 @work.com 身份的提交"
  fi
else
  bad ".mailmap 不存在"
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
ids = []
for r in d.get('repos') or []:
    for h in r.get('hooks') or []:
        ids.append(h.get('id'))
errs = []
for need in ('detect-private-key', 'check-added-large-files', 'trailing-whitespace'):
    if need not in ids: errs.append(f'缺少 hook: {need}')
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
print(f'OK 共 {len(ids)} 个 hook，含密钥检测与大文件拦截')
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    ok "${res#OK }"
  elif [ $code -eq 2 ]; then
    skip "无 PyYAML，跳过 YAML 结构校验"
  else
    bad "pre-commit 配置不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"
  fi
else
  bad ".pre-commit-config.yaml 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C13] docs/gitconfig-global.example —— 全局配置样例"
# ─────────────────────────────────────────────────────────────
if [ -f docs/gitconfig-global.example ]; then
  res=$(python3 - <<'PY' 2>&1
import configparser, sys
cp = configparser.ConfigParser(strict=False)
cp.read('docs/gitconfig-global.example')
errs = []
for sec in ('user', 'core', 'pull', 'rebase', 'push', 'fetch', 'rerere', 'merge', 'diff', 'alias'):
    if not cp.has_section(sec): errs.append(f'缺少 [{sec}] 段')
core = cp['core'] if cp.has_section('core') else {}
if core.get('hooksPath') != '.husky': errs.append('core.hooksPath 应为 .husky')
pull = cp['pull'] if cp.has_section('pull') else {}
if pull.get('rebase') != 'true': errs.append('pull.rebase 应为 true')
# includeIf 的目录写法必须带结尾斜杠
raw = open('docs/gitconfig-global.example').read()
bad_slash = []
for line in raw.splitlines():
    line = line.strip()
    if line.startswith('[includeIf "gitdir:') and not line.rstrip('"]').endswith('/'):
        bad_slash.append(line)
if bad_slash: errs.append('includeIf 的 gitdir 缺结尾斜杠: ' + bad_slash[0])
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
print('OK 10 个配置段齐备，includeIf 目录写法带结尾斜杠')
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    ok "${res#OK }"
  else
    bad "全局配置样例不达标" "$(printf '%s' "$res" | grep '^ERR' | head -3)"
  fi
else
  bad "docs/gitconfig-global.example 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C14] package.json —— lint-staged 配置"
# ─────────────────────────────────────────────────────────────
if [ -f package.json ]; then
  res=$(python3 - <<'PY' 2>&1
import json, sys
d = json.load(open('package.json'))
errs = []
ls = d.get('lint-staged') or {}
if not ls: errs.append('缺少 lint-staged 配置')
if 'scripts' not in d or 'verify' not in d['scripts']: errs.append('缺少 npm run verify 脚本')
if errs:
    print('ERR ' + '; '.join(errs)); sys.exit(1)
print(f"OK lint-staged 覆盖 {len(ls)} 类文件，npm run verify 已接线")
PY
)
  code=$?
  if [ $code -eq 0 ]; then
    ok "${res#OK }"
  else
    bad "package.json 不达标" "$(printf '%s' "$res" | grep '^ERR' | head -2)"
  fi
else
  bad "package.json 不存在"
fi

# ─────────────────────────────────────────────────────────────
sec "[C15] 端到端：提交信息校验器自测"
# ─────────────────────────────────────────────────────────────
tmp_ok=$(mktemp); tmp_bad=$(mktemp)
printf 'feat(regime): 弱市环境改为不开仓\n' > "$tmp_ok"
printf 'fix stuff\n' > "$tmp_bad"
if python3 scripts/check-commit-msg.py "$tmp_ok" >/dev/null 2>&1; then
  ok "合法提交信息通过校验"
else
  bad "合法提交信息被误拒"
fi
if python3 scripts/check-commit-msg.py "$tmp_bad" >/dev/null 2>&1; then
  bad "非法提交信息（fix stuff）竟然通过了校验"
else
  ok "非法提交信息被正确拒绝"
fi
rm -f "$tmp_ok" "$tmp_bad"

# ─────────────────────────────────────────────────────────────
printf '\n══════════════════════════════════════════════════════════\n'
if [ "$QUIET" -eq 1 ]; then
  [ "$FAIL" -eq 0 ] || printf '自检失败：%d 项不通过\n' "$FAIL"
else
  printf '  通过 %d · 失败 %d · 跳过 %d\n' "$PASS" "$FAIL" "$SKIP"
  if [ "$FAIL" -eq 0 ]; then
    printf '  🎉 全部配置文件行为符合预期\n'
  else
    printf '  ⚠️  有 %d 项不达标\n' "$FAIL"
  fi
fi
printf '══════════════════════════════════════════════════════════\n'

[ "$FAIL" -eq 0 ] || exit 1
exit 0
