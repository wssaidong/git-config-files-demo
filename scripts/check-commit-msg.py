#!/usr/bin/env python3
"""
check-commit-msg.py —— 零依赖的提交信息校验器

对应 commitlint 的核心规则（type-enum / header-max-length / subject-case /
禁止句末句号），与 commitlint.config.js 保持一致。

用法：
    python3 scripts/check-commit-msg.py <msg-file>      # 校验单个文件
    python3 scripts/check-commit-msg.py --range A..B    # 校验一段提交区间

退出码：0 = 通过，1 = 不通过。
"""

from __future__ import annotations

import re
import subprocess
import sys

TYPES = [
    "feat", "fix", "docs", "style", "refactor", "perf",
    "test", "build", "ci", "chore", "revert",
]

MAX_HEADER = 72
HEADER_RE = re.compile(r"^(?P<type>[a-z]+)(?:\((?P<scope>[^()]+)\))?(?P<bang>!)?: (?P<subject>.+)$")


def validate(msg: str) -> tuple[list[str], list[str]]:
    """返回 (问题列表, 警告列表)；问题非空即判定为不通过"""
    problems: list[str] = []
    warnings: list[str] = []

    lines = msg.strip().splitlines()
    if not lines:
        return ["提交信息为空"], warnings
    header = lines[0].strip()

    if len(header) > MAX_HEADER:
        problems.append(f"主题行 {len(header)} 字符 > {MAX_HEADER}")

    m = HEADER_RE.match(header)
    if not m:
        problems.append(
            "主题行不符合 Conventional Commits："
            f"应为 <type>(<scope>): <subject>，实际为「{header}」"
        )
        return problems, warnings

    if m.group("type") not in TYPES:
        problems.append(
            f"type 必须是 {'/'.join(TYPES)} 之一，实际为「{m.group('type')}」"
        )

    subject = m.group("subject")
    if subject.endswith("."):
        problems.append("主题行句末不要加句号")
    if subject.lower() in {"update", "fix", "changes", "wip", "test"}:
        problems.append(f"主题行「{subject}」信息量不足，写清改了什么")

    # ⚠️ 首字母大写只做**警告**，不判失败：
    #    commitlint 的 conventional 预设本身**不含** subject-case；
    #    强制小写开头会误伤 "Python 矩阵…" / "CI 矩阵…" 这类专有名词开头的正常主题。
    if subject[:1].isupper():
        warnings.append(
            "主题行首字母是大写（部分团队要求小写祈使句；本项目按 conventional 预设只提示不拦截）"
        )

    if len(lines) > 1 and lines[1].strip():
        problems.append("主题行与正文之间应空一行")

    return problems, warnings


def _emit_warnings(warnings: list[str]) -> None:
    for w in warnings:
        print(f"   ⚠️  {w}")


def check_file(path: str) -> int:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            msg = fh.read()
    except OSError as exc:
        print(f"❌ 读取失败：{exc}", file=sys.stderr)
        return 1

    # git 在文件里注入的注释行直接去掉
    msg = "\n".join(line for line in msg.splitlines() if not line.startswith("#"))
    problems, warnings = validate(msg)
    _emit_warnings(warnings)
    if problems:
        print(f"❌ 提交信息不符合规范（{path}）：")
        for p in problems:
            print(f"   - {p}")
        print("\n   正确示例：feat(regime): 弱市环境改为不开仓")
        return 1
    print(f"✅ 提交信息符合规范（{path}）")
    return 0


def check_range(spec: str) -> int:
    try:
        # 用 ASCII 记录分隔符（\x1e）与字段分隔符（\x1f）切分，
        # 避免 %B 正文里出现空行时把记录切错。
        out = subprocess.run(
            ["git", "log", "--format=%H%x1f%B%x1e", spec],
            capture_output=True, text=True, check=True,
        ).stdout
    except subprocess.CalledProcessError as exc:
        print(f"❌ 读取提交区间失败：{exc.stderr.strip()}", file=sys.stderr)
        return 1

    bad = 0
    checked = 0
    for rec in out.split("\x1e"):
        rec = rec.strip("\n")
        if not rec.strip():
            continue
        sha, _, body = rec.partition("\x1f")
        checked += 1
        problems, warnings = validate(body)
        _emit_warnings(warnings)
        if problems:
            bad += 1
            print(f"❌ {sha[:12]}")
            for p in problems:
                print(f"   - {p}")
    if bad:
        print(f"\n{bad}/{checked} 个提交不符合 Conventional Commits")
        return 1
    print(f"✅ 该区间内 {checked} 个提交信息均符合规范")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__)
        return 1
    if argv[1] == "--range":
        if len(argv) < 3:
            print("用法：--range A..B")
            return 1
        return check_range(argv[2])
    return check_file(argv[1])


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
