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
    'subject-case': [2, 'never', ['sentence-case', 'start-case', 'pascal-case', 'upper-case']],
    'header-max-length': [2, 'always', 72],
    'body-max-line-length': [2, 'always', 100],
  },
};
