# git-config-files-demo

> 《[Git 配置文件全景：.gitignore、.gitattributes、.editorconfig、.gitconfig 与 CI 工作流](https://caishaodong-blog.x-wil.com/dev-tools/git-config-files/)》的**可运行 demo**。
>
> 这不是一个"把示例抄一遍"的仓库——它把每个配置文件**真的跑一遍**，用可验证的输出证明它们生效了；
> 并且自带一套**给 AI agent 用的标准化工具**，可以把任意项目改造到同一规范水平。

---

## 1. 它解决什么

博客文章讲清了"有哪些配置文件、各自干什么"。但文章里的示例是**静态的**——复制过去不验证，很容易配错。

本仓库做两件事：

1. **证明**：每个配置文件的行为都用真实命令验证过（`git check-ignore` / `git check-attr` / `git ls-files --eol` / `git log --use-mailmap` …），而不是只检查文件存在。
2. **可迁移**：把"配置规范"变成两个命令——**体检**（只读）与**改造**（幂等写入），任何项目都能套用。

### 当前实测（2026-12-30，git 2.39.5 / macOS）

```
bash scripts/verify-configs.sh
  → 通过 39 · 失败 0 · 缺失 0 · 跳过 3     （16 组检查 C1–C16 全绿）

bash scripts/verify-configs.sh --target ~/code/caishaodong.blog
  → 通过 3 · 失败 3 · 缺失 4 · 跳过 5     （体检真实项目，列出缺口）
```

---

## 2. 30 秒上手

```bash
git clone https://github.com/wssaidong/git-config-files-demo.git
cd git-config-files-demo

bash scripts/verify-configs.sh      # 自检：看每个配置是不是真的生效
```

想把这套规范接到自己的仓库上：

```bash
# ① 体检目标仓库（只读）
bash scripts/verify-configs.sh --target /path/to/your-repo

# ② 补齐缺失配置（先 dry-run 看计划）
bash scripts/standardize.sh --target /path/to/your-repo --profile node --dry-run
bash scripts/standardize.sh --target /path/to/your-repo --profile node

# ③ 复检
bash scripts/verify-configs.sh --target /path/to/your-repo
```

> **AI agent 用法**：见 [`docs/AGENT-GUIDE.md`](docs/AGENT-GUIDE.md)（含铁律、8 步 SOP、验收清单、汇报模板）。
> 仓库根目录的 `AGENTS.md` 需要人工授权才能写入，所以内容放在 `docs/AGENT-GUIDE.md`。

**零依赖**：只要 `bash` + `git` + `python3`（有 PyYAML 则用，没有自动降级）。不需要 `npm install`，不需要 `pip install`。

---

## 3. 仓库结构

```
git-config-files-demo/
├── .gitignore              忽略规则（含否定规则、已追踪文件两个坑的实证）
├── .gitattributes          eol / 二进制 / linguist / LFS
├── .editorconfig           编辑器风格（root=true 在段前，解析需专用解析器）
├── .gitmessage             提交信息模板
├── .husky/
│   ├── pre-commit          提交前门禁（纳入版本控制）
│   └── commit-msg          提交信息校验（纳入版本控制）
├── .github/
│   ├── workflows/ci.yml    CI（并发取消 / 最小权限 / 超时 / 矩阵）
│   ├── CODEOWNERS          路径 → owner
│   ├── dependabot.yml      依赖升级（分组）
│   ├── PULL_REQUEST_TEMPLATE.md
│   └── ISSUE_TEMPLATE/bug_report.yml
├── .pre-commit-config.yaml Python 项目的提交前检查
├── commitlint.config.js    提交信息规则（Node 项目用）
├── package.json            lint-staged 配置
├── .git-blame-ignore-revs  记录纯格式化提交，让 blame 指向真正作者
├── .mailmap                合并同一作者的多身份
├── spec/
│   └── config-inventory.yaml   ★ 机器可读清单（工具链与 agent 都读它）
├── scripts/
│   ├── verify-configs.sh   ★ 体检（只读，支持 --target）
│   ├── standardize.sh      ★ 改造（幂等，支持 --profile/--dry-run/--force）
│   ├── check-commit-msg.py 零依赖提交信息校验器
│   └── bootstrap.sh        把配置接到自己的 git 上
├── docs/
│   ├── AGENT-GUIDE.md      ★ 给 AI agent 的操作手册
│   ├── AGENT-STANDARDIZE.md 人类版 SOP 与决策矩阵
│   ├── ARTICLE-MAPPING.md  博客文章 ↔ 本仓库逐条对照
│   └── gitconfig-global.example  ~/.gitconfig 推荐写法
└── samples/                行为演示样例（被忽略 / 被否定 / CRLF / 二进制 / 生成物）
```

---

## 4. 16 组检查在验什么

| 组 | 验的是"行为" | 关键命令 |
|:--|:--|:--|
| C1 | 目录规则 / 通配规则 / **否定规则** / **已追踪文件失效** | `git check-ignore -v [--no-index]` |
| C2 | `eol=crlf` / `-text` 二进制 / `linguist-generated` | `git check-attr -a`、`git ls-files --eol` |
| C3 | 按 glob 解析出 py=4 / js=2 / Makefile=tab | 自写 EditorConfig 解析器 |
| C4 | 模板骨架 + `commit.template` 指向 | `git config commit.template` |
| C5 | commitlint 规则存在 + JS 语法 | `node --check` |
| C6 | hook 权限 755 + `core.hooksPath` + **`.git/hooks` 不受版本控制** | `git config` / `git ls-files` |
| C7 | CI 的并发取消 / 最小权限 / 超时 / 矩阵 | PyYAML 解析 |
| C8 | 路径 → owner 匹配 + owner 不能用逗号 | 自写匹配器 |
| C9 | dependabot 必须分组 | PyYAML 解析 |
| C10 | 记录的 SHA 合法**且真实存在于历史** | `git cat-file -e` |
| C11 | 多身份合并真的生效 | `git log --use-mailmap` vs `--no-use-mailmap` |
| C12 | pre-commit 含密钥检测与大文件拦截 | PyYAML 解析 |
| C13 | 全局配置 10 段齐备 + **`includeIf` 目录必须带结尾斜杠** | 自写解析 |
| C14 | lint-staged 覆盖范围 + npm 脚本接线 | JSON 解析 |
| C15 | 提交信息校验器正反用例 | 真实调用校验器 |
| C16 | **改造工具自测**：dry-run → 落地 → 权限 → 幂等 | 临时仓库实跑 |

### 过程中真实踩到的 7 个坑（都已写进代码注释）

| 坑 | 现象 | 结论 |
|:--|:--|:--|
| `git check-ignore` 对**已追踪文件**不报 | 明明规则命中了却查不到 | 必须加 `--no-index`；这正是"忽略规则对已追踪文件无效"的机制 |
| `configparser` 解析不了 `.editorconfig` | `MissingSectionHeaderError` | EditorConfig 规范要求 `root = true` 在段前 → 改用专用解析器 |
| git 2.34+ `git log` **默认应用 mailmap** | 看不到原始身份 | 要看原始身份得用 `--no-use-mailmap` |
| bash 3.2 在 UTF-8 locale 下把全角 `）` 吃进变量名 | `KEYWORD?: unbound variable` | 变量紧邻非 ASCII 标点时必须写 `${VAR}` |
| `set -o pipefail` + `grep -q` 触发 **SIGPIPE** | 明明匹配成功却判失败（输出越长越易复现） | 先把输出抓进变量再判断，别在管道里用 `grep -q` |
| `subject-case` 强制小写会**误伤专有名词** | `Python 矩阵…` 被判不合规 | conventional 预设本就不含此规则 → 降为警告级 |
| GitHub 的 PR checkout 是**合并提交** | HEAD 信息是 `Merge xxx into yyy`，自检在 PR 上必然误报 | 自检夹具要**自带**，不能依赖仓库自身历史 |

---

## 5. 改造工具的行为约定

| 约定 | 说明 |
|:--|:--|
| **幂等** | 第二次跑，全部落在"保持不变" |
| **不覆盖** | 目标已有的同类文件默认跳过并报告；`--force` 才覆盖，且先存 `.bak` |
| **不改全局** | 只写目标仓库的文件 + 仓库级 `git config`（`core.hooksPath` / `commit.template`） |
| **不改历史** | 不 rebase / amend / reset |
| **不碰业务代码** | 只动配置文件 |
| **会报告密钥风险** | 扫到 `.env` 已在版本控制里就报警，不擅自处理 |

`--profile` 决定语言相关的部分：

| profile | 预提交机制 | CI 的 run 步骤 | 缩进 |
|:--|:--|:--|:--|
| `node` | `npx lint-staged` | `npm ci && npm run lint && npm test` | 2 |
| `python` | `pre-commit run --all-files` | `pip install -r requirements-dev.txt && pytest` | 4 |
| `go` | `gofmt -l` | `test -z "$(gofmt -l .)" && go vet ./...` | tab |
| `base` | 零依赖校验器 | 留 TODO 交给 agent 替换 | 2 |

---

## 6. CI

`.github/workflows/ci.yml` 在 PR 与 push 上跑 `scripts/verify-configs.sh`（Python 3.9 / 3.12 双版本矩阵），并且校验 PR 区间内的提交信息是否符合 Conventional Commits。

**这个 CI 本身就是 demo 的一部分**：它证明仓库里的配置不是摆设——任何一项被改坏，PR 直接红灯。

---

## 7. 与博客文章的对照

见 [`docs/ARTICLE-MAPPING.md`](docs/ARTICLE-MAPPING.md)：文章每一节 → 本仓库哪个文件 → 自检哪一组 → 验证的什么行为。

---

## 8. 许可

MIT。里面所有配置文件都是示例，图片/音频等二进制仅为行为演示（1×1 透明 PNG、CRLF 批处理样例）。
