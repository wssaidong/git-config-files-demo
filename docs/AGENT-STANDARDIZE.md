# 标准化 SOP（人类版）

> agent 版见 [AGENTS.md](../AGENTS.md)。本文件补充**为什么这么定**和**边界情况**。

## 1. 为什么需要标准化

团队规范失效的三个真实场景（详见博客文章 1.1）：

| 场景 | 现象 | 根因 |
|:--|:--|:--|
| 提交 8000 行格式化噪音 | 评审人直接跳过 diff | 没有 `.editorconfig` + formatter 门禁 |
| 保护规则只在某人本地 | 换台电脑就失效 | 规范存在本地而非仓库 |
| hook 装在个人机器 | 队友没有 | `.git/hooks/` 不受版本控制 |

结论：**规范必须落成仓库里的文件，并被 CI 强制执行**。

## 2. 决策矩阵：文件该进仓库还是留在本地

| 需求 | 文件 | 位置 | 理由 |
|:--|:--|:--|:--|
| 不追踪构建产物 | `.gitignore` | 仓库 | 所有人一致 |
| 换行符跨平台一致 | `.gitattributes` | 仓库 | 跟随代码走，队友机器也生效 |
| 编辑器缩进统一 | `.editorconfig` | 仓库 | 跟随代码走 |
| 个人别名 / 签名 | `~/.gitconfig` | **本地** | 个人偏好，不该强加 |
| 个人按仓库差异化 | `includeIf` | **本地** | 跨仓库切身份 |
| 提交信息格式 | `.gitmessage` + commitlint | 仓库 | 团队协作规范 |
| hook 不丢失 | `.husky/` + `core.hooksPath` | 仓库 | `.git/hooks/` 不受版本控制 |
| 分支保护 | GitHub ruleset | **平台设置** | 没有对应文件 |
| 依赖升级 | `dependabot.yml` | 仓库 | 升级 PR 需要团队可见 |

> **唯一不进仓库的**是个人偏好和平台侧设置。其余全部进仓库。

## 3. 三个 profile 的差异

| profile | 适用 | 预提交机制 | 缩进 |
|:--|:--|:--|:--|
| `node` | Node / TS / 前端 | husky + lint-staged（eslint / prettier） | 2 空格 |
| `python` | Python | pre-commit（ruff / check-yaml / detect-private-key） | 4 空格 |
| `go` | Go | gofmt + golangci-lint | tab |
| `base` | 其他 / 不确定 | 只跑零依赖的提交信息校验 | 2 空格 |

**不确定就用 `base`**：通用 8 件套在任何语言的项目里都不会有害。

## 4. 边界情况与处理

| 情况 | 处理 |
|:--|:--|
| 目标仓库已有 `.gitignore` | **跳过**，报告差异建议；不擅自合并（合并策略因项目而异） |
| 目标仓库已有 CI workflow | **跳过**，报告"已有 N 个 workflow"；不改动别人正在跑的流水线 |
| 目标仓库用 `master` 主分支 | workflow 的 `branches` 需从 `main` 改成 `master`；报告里提醒 |
| 目标仓库不是 git 仓库 | 拒绝执行，退出码非 0 |
| 目标仓库已有 `core.hooksPath` 指向别的目录 | 报告冲突，**不覆盖**（可能是团队约定），让用户决定 |
| 目标仓库有 `.env` 已在版本控制里 | **报警**：这是密钥泄露风险，应立即 `git rm --cached` + 轮换密钥 |
| 目标仓库有 `package.json` | `standardize.sh` 只提示 lint-staged 片段，不覆盖文件 |
| 目标仓库行尾混乱（`git ls-files --eol` 显示 mixed） | 建议单独一次"行尾归一化"提交，并写入 `.git-blame-ignore-revs` |

## 5. 验收清单（可直接贴进 PR 描述）

```markdown
- [ ] `verify-configs.sh --target .` 通过 0 失败
- [ ] 新增配置全部进版本控制（git status 干净）
- [ ] `core.hooksPath` = `.husky`，`.husky/*` 权限 755
- [ ] 非法提交信息被 commit-msg 钩子拒绝
- [ ] `git check-ignore -v <构建产物>` 有输出
- [ ] diff 里没有业务代码
```

## 6. 为什么不提供一个"一键全量覆盖"

因为**标准化是一次需要人/agent 判断的改造**，不是格式化命令：

- `.gitignore` 的规则集与项目语言强相关，通用模板必然要改
- CI workflow 的 `run` 步骤必须换成项目自己的 lint/test 命令
- `CODEOWNERS` 需要真实的团队与账号
- 已有配置往往承载着历史约定，覆盖它们会丢掉那些约定

所以工具的定位是：**体检给出缺口，脚手架补齐机械部分，占位符与语义部分交给判断**。

## 7. 相关

- 博客原文：https://caishaodong-blog.x-wil.com/dev-tools/git-config-files/
- Agent 入口：[AGENTS.md](../AGENTS.md)
- 机器可读清单：[spec/config-inventory.yaml](../spec/config-inventory.yaml)
