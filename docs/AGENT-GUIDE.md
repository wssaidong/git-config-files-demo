# AI Agent 使用指南

> **给 agent 读的入口文档。**（仓库根目录的 `AGENTS.md` 是 agent 指令文件，需要人工授权才能写入，所以内容放在这里。）
>
> 目标：让 agent 把**任意一个项目**标准化到本仓库示范的规范水平，且全程可验证。

---

## 0. 本工具包能做什么

| 用途 | 命令 | 是否写文件 |
|:--|:--|:--:|
| ① **体检**某个仓库的配置是否达标 | `bash scripts/verify-configs.sh --target <repo>` | ❌ 只读 |
| ② **改造**：把缺失的配置补齐 | `bash scripts/standardize.sh --target <repo> --profile <p>` | ✅ 幂等写入 |
| ③ **自检**本仓库自身是否还达标 | `bash scripts/verify-configs.sh` | ❌ 只读 |

零依赖：只需要 `bash` + `git` + `python3`（有 PyYAML 则用它解析 YAML，没有则降级为正则/文本检查）。整个目录可以拷到任何机器直接用。

---

## 1. 铁律（agent 必须遵守）

| # | 规则 | 为什么 |
|:--|:--|:--|
| 1 | **绝不 `git add -A` / `git add .`** | 会把中间产物一起提交。只用**白名单路径**逐个 add |
| 2 | **绝不改用户的 `~/.gitconfig`** | 全局配置是个人偏好；仓库级行为写进目标仓库的文件 |
| 3 | **绝不改目标仓库的 git 历史** | 不 rebase / amend / reset 已有提交 |
| 4 | **先备份再覆盖** | 同名文件默认跳过并报告；`--force` 才覆盖，且先存 `.bak` |
| 5 | **不改业务代码** | 只动配置文件；发现代码问题**报告**，不顺手改 |
| 6 | **每步可验证** | 改完跑 `verify-configs.sh --target <repo>`，**0 失败**才算完成 |
| 7 | **不装依赖** | 不要为了跑检查去 `npm install` / `pip install` |
| 8 | **诚实汇报** | 跳过项、跳过原因、无法验证项，都要写进汇报 |

---

## 2. 选 profile

| 目标项目 | profile | 预提交机制 | 缩进 |
|:--|:--|:--|:--|
| Node / TS | `node` | husky + lint-staged（eslint / prettier） | 2 空格 |
| Python | `python` | pre-commit（ruff / check-yaml / detect-private-key） | 4 空格 |
| Go | `go` | gofmt | tab |
| 其他 / 不确定 | `base` | 只跑零依赖提交信息校验 | 2 空格 |

**不确定就用 `base`**：通用 8 件套在任何语言项目里都不会有害。

通用 8 件套：

```
.gitignore   .gitattributes   .editorconfig   .gitmessage
.husky/pre-commit   .husky/commit-msg
.github/workflows/ci.yml   .github/CODEOWNERS
```

完整清单（**机器可读**）：[`spec/config-inventory.yaml`](spec/config-inventory.yaml)。**工具链读它做决策，agent 也读它做取舍——不要在代码里另抄一份清单。**

---

## 3. SOP（8 步）

### Step 1 · 侦察（只读）

```bash
cd <target>
git rev-parse --show-toplevel
git remote get-url origin          # 推断 owner
ls -a | grep -E '^\.(git|editor|husky|pre|github)'
ls .github/workflows/ 2>/dev/null
git log --oneline -5
```

**验收**：能用一句话说清"目标是什么项目、已有哪些配置、缺哪些"。

### Step 2 · 体检

```bash
bash <toolkit>/scripts/verify-configs.sh --target <target>
```

输出分三类：**✅ 通过 / ❌ 不达标（结构问题）/ 📭 缺失（缺文件）**。缺文件在体检模式下**不算失败**，它就是改造阶段的待办清单。

### Step 3 · 补齐（先 dry-run）

```bash
bash <toolkit>/scripts/standardize.sh --target <target> --profile node --dry-run
bash <toolkit>/scripts/standardize.sh --target <target> --profile node
```

dry-run 报告会分成四块：**将创建 / 保持不变 / 已备份 / 需要人处理**。

### Step 4 · 替换占位符与语义内容

`standardize.sh` 已自动处理：`CODEOWNERS` 的 owner（从 `git remote` 推断，可用 `--owner` 覆盖）、`ci.yml` 的语言相关 run 步骤、`.husky/pre-commit` 的语言相关钩子、`.gitignore` 的语言相关片段。

仍需 agent 判断的：

- `.gitignore`：是否要补充项目特有目录（数据目录、模型权重、IDE 私有配置）
- `.gitattributes`：是否有 `.bat`/`.ps1` 需要 CRLF 例外；大文件是否要接 LFS
- `ci.yml`：`run` 步骤是否与项目真实的 lint/test 命令一致
- `CODEOWNERS`：owner 是否是真实存在的团队/账号

### Step 5 · 接入 hook（最常被漏的一步）

```bash
cd <target>
git config --local core.hooksPath .husky
git config --local commit.template .gitmessage
chmod +x .husky/pre-commit .husky/commit-msg
```

`standardize.sh` 会自动设置前两条（除非检测到已有 `core.hooksPath` 指向别处——那种情况它**不覆盖**，只在报告里提示）。

**验收**：`git config --local core.hooksPath` → `.husky`；`ls -l .husky/` 全是 `-rwxr-xr-x`。

### Step 6 · 复检

```bash
bash <toolkit>/scripts/verify-configs.sh --target <target>
```

**验收**：0 失败。缺失项要么补齐，要么在汇报里说明原因。

### Step 7 · 提交（白名单）

```bash
git add .gitignore .gitattributes .editorconfig .gitmessage \
        .husky/pre-commit .husky/commit-msg \
        .github/workflows/ci.yml .github/CODEOWNERS
git commit -m "chore(config): 标准化 Git 配置文件"
```

**验收**：`git show --stat HEAD` 里**只有配置文件**，没有业务代码。

### Step 8 · 汇报

用 [第 6 节](#6-汇报模板) 的格式输出。

---

## 4. 验收标准（Definition of Done）

- [ ] `verify-configs.sh --target <repo>` **0 失败**
- [ ] 新增配置全部进版本控制（`git status` 无未跟踪的配置文件）
- [ ] `core.hooksPath` = `.husky`，`.husky/*` 权限 755
- [ ] `git commit -m "fix stuff"` **被拒绝**（证明 commit-msg 钩子生效）
- [ ] `git commit -m "feat(demo): 演示"` **通过**
- [ ] `git check-ignore -v <构建产物>` 有输出
- [ ] 提交里没有业务代码改动
- [ ] 汇报写清：改了什么 / 验证结果 / 遗留项与原因

---

## 5. 故障排查

| 现象 | 原因 | 解法 |
|:--|:--|:--|
| hook 完全不触发 | `core.hooksPath` 没设或指向别处 | `git config --local core.hooksPath .husky`；`git config --show-origin core.hooksPath` 确认来源 |
| hook 文件在但不执行 | 权限不是 755 | `chmod +x .husky/*` |
| Windows 上 hook 不跑 | 换行符是 CRLF | `.gitattributes` 加 `*.sh text eol=lf` |
| commitlint 不生效 | 依赖没装 / 钩子没接 npm | 用零依赖的 `scripts/check-commit-msg.py` 替代 |
| 换行符又乱了 | 只设了 `core.autocrlf` | 以 `.gitattributes` 为准，本地再设 `core.autocrlf=input` |
| CI 不触发 | `on` 只写了 `pull_request` | 补 `push: branches: [main]` |
| CODEOWNERS 不生效 | `.github/` 与 `docs/` 同时存在 | 位置优先级 `.github/` > `docs/` > 根目录，只留一个 |
| 依赖升级 PR 太多 | dependabot 没分组 | 加 `groups:` |
| `git add` 报 ignored | 文件既被忽略又确实要入库 | `git add -f <path>`（**并确认不是密钥**） |

---

## 6. 汇报模板

```markdown
## 标准化完成：<repo>

**改动**（只列配置文件）
| 文件 | 动作 | 说明 |
|:--|:--|:--|
| .gitignore | 新增 | 按 Node 项目补了 node_modules/ 与 .env |
| .husky/pre-commit | 新增 | 指向 lint-staged |

**验证**
- verify-configs.sh --target <repo>：通过 31 / 失败 0 / 缺失 0 / 跳过 0
- `git commit -m "fix stuff"` 被拒绝 ✅
- core.hooksPath = .husky ✅

**遗留**
- <明确列出未完成/未验证的项 + 原因>
```

> 不许出现"基本完成""大部分已配置"——要么给数字，要么明确写"未做"。

---

## 7. 边界（工具刻意不做的事）

- 不改目标的 `~/.gitconfig`（全局）
- 不 rebase / amend / reset 已有提交
- 不覆盖目标已有的同类配置（除非 `--force`，且会先备份）
- 不在标准化任务里改业务代码
- 不为了让检查通过而删检查项
- 不用 `git add -A`

清单见 `spec/config-inventory.yaml` 的 `do_not` 段。

---

## 8. 相关文件

| 文件 | 作用 |
|:--|:--|
| [`spec/config-inventory.yaml`](spec/config-inventory.yaml) | 机器可读清单（category / priority / applies_to / verify / notes / do_not） |
| [`docs/AGENT-STANDARDIZE.md`](docs/AGENT-STANDARDIZE.md) | 人类版 SOP、决策矩阵、边界情况 |
| [`docs/ARTICLE-MAPPING.md`](docs/ARTICLE-MAPPING.md) | 博客文章 ↔ 本仓库文件逐条对照 |
| `scripts/verify-configs.sh` | 体检（只读，支持 `--target`） |
| `scripts/standardize.sh` | 改造（写入，幂等，支持 `--profile` / `--dry-run` / `--force`） |
| `scripts/check-commit-msg.py` | 零依赖提交信息校验器 |
| `scripts/bootstrap.sh` | 把配置接到自己的 git 上 |
