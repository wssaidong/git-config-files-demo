# 文章 ↔ Demo 对照表

原文：**《Git 配置文件全景：.gitignore、.gitattributes、.editorconfig、.gitconfig 与 CI 工作流》**
链接：https://caishaodong-blog.x-wil.com/dev-tools/git-config-files/

本仓库不是把示例抄一遍，而是**把每个配置文件的行为真的跑一遍**，
用 `bash scripts/verify-configs.sh` 输出可验证的结论。

| 文章章节 | 本仓库对应文件 | 自检组 | 验证的"行为" |
|:--|:--|:--:|:--|
| 3.1 `.gitignore` | `.gitignore` + `samples/` | C1 | 目录规则 / 通配规则 / **否定规则** / **已追踪文件失效** |
| 3.2 `.gitattributes` | `.gitattributes` + `samples/` | C2 | `eol=crlf` / `-text` 二进制 / `linguist-generated` / `ls-files --eol` |
| 3.3 `.editorconfig` | `.editorconfig` | C3 | 按 glob 解析出 py=4 / js=2 / Makefile=tab / md 不裁尾空格 |
| 3.4 `~/.gitconfig` | `docs/gitconfig-global.example` | C13 | 10 个配置段齐备 + **`includeIf` 目录必须带结尾斜杠** |
| 3.5 提交管理 | `.gitmessage` / `commitlint.config.js` / `.husky/` / `scripts/check-commit-msg.py` | C4 C5 C6 C15 | 模板骨架 / 规则存在 / **hook 权限 755** / 校验器正反用例 |
| 3.6 `.gitmodules` | `docs/gitmodules.example` | — | 子模块三段式配置样例（不真的初始化子模块） |
| 3.7 平台协作 | `.github/workflows/ci.yml` / `CODEOWNERS` / `PULL_REQUEST_TEMPLATE.md` / `ISSUE_TEMPLATE/` / `dependabot.yml` | C7 C8 C9 C12 | 并发取消 / 最小权限 / 超时 / 矩阵 / 路径→owner 匹配 / 依赖分组 |
| 3.8 其它三个 | `.git-blame-ignore-revs` / `.mailmap` / `.gitkeep` | C10 C11 | SHA 存在于历史 / **多身份合并真的生效** |

## 文章里的三张"选型表"在本仓库的落点

| 文章表格 | 本仓库实现方式 |
|:--|:--|
| "该进仓库吗"决策表 | 每个文件都放在仓库里；`~/.gitconfig` 的部分放在 `docs/gitconfig-global.example` 并由 C13 校验 |
| 常见误区速查 | 误区 1（Wiki 当规范）→ 本仓库把规范变成可执行脚本；误区 2（autocrlf 统一换行）→ C2 用 `.gitattributes`；误区 3（hook 装 .git/hooks）→ C6 验证 `.git/hooks` 不受版本控制；误区 4（.gitignore 挡密钥）→ C1 用已追踪文件实证 |
| 三步落地路线 | `scripts/bootstrap.sh` = 第一步；`.husky/` + `scripts/verify-configs.sh` = 第二步；`.github/` 全套 = 第三步 |
