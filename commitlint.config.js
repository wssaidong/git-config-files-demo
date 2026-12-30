// commitlint.config.js —— 校验提交信息格式（Conventional Commits）
//
// ⚠️ 本 demo **零依赖**也能跑：scripts/check-commit-msg.py 实现了同样的核心规则，
//    供 CI 与 pre-commit 使用。下面的配置是"真实项目"里配 npm 时的写法，
//    两者规则保持一致。
//
// 官方：https://github.com/conventional-changelog/commitlint
module.exports = {
  extends: ['@commitlint/config-conventional'],
  rules: {
    'type-enum': [
      2,
      'always',
      [
        'feat',
        'fix',
        'docs',
        'style',
        'refactor',
        'perf',
        'test',
        'build',
        'ci',
        'chore',
        'revert',
      ],
    ],
    // ⚠️ subject-case 设为**警告级(1)**而不是错误级(2)：
    //    commitlint 的 conventional 预设本身**不含**这条规则；
    //    强制小写开头会误伤 "Python 矩阵…" / "CI 矩阵…" 这类专有名词开头的正常主题。
    // 想让团队强制小写祈使句，把下面的 1 改成 2 即可。
    'subject-case': [1, 'never', ['sentence-case', 'start-case', 'pascal-case', 'upper-case']],
    'header-max-length': [2, 'always', 72],
    'body-max-line-length': [2, 'always', 100],
  },
};
