// samples/app.js —— 演示 .gitattributes 的 eol=lf 与 text=auto
// 这个文件会被提交进索引，用 `git ls-files --eol samples/app.js` 验证行尾状态。
const greeting  = 'hello';

function demo(name) {
  return `${greeting}, ${name}`;
}

module.exports = { demo };
