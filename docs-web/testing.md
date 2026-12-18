# 网页词典测试

## 自动测试（CI 每次推送都会跑）

`test/repositories/web_dictionary_test.dart`

- 网址生成：URL 编码、德语变音、词组空格替换、多处 `<word>`、首尾空格。
- 网址校验：非 http(s)、缺 `<word>`。
- Dictionariez JSON 解析：列表、单个对象、`dicts`/`allDicts` 包装；跳过 AI 词典和无效条目并计数；不是 JSON 时报错；导出再导入一致。
- **pnl.dev 真实配置样本**（`test/fixtures/web_dictionaries/pnl_trove_sample.json`）：Reverso (DE-EN)、Eudic German [Lemma]、Cambridge [Lemma] 三个静态词典原样导入，CSS 一字不差（包括多行、引号、`:has()` 和 `@media`）；DeepSeek 形状的 AI 词典被跳过；`Häuser`、`ging`、`zu Hause` 的网址正确；单帖粘贴可导入；导出再导入一致。
- 配置存储：读写删、损坏 JSON 当空。
- 服务和词典对象（内存数据库）：创建、修改、删除（连同词典组）、列出；查词总是返回一条带网址的结果；工厂方法能认出网页词典；不会被当成“文件丢失”。
- SharedPreferences 白名单里有两个新键。

`test/ui/pages/settings/web_dictionary_form_test.dart`

- 表单：空名称、缺 `<word>` 的错误提示；保存后创建并启用。（编辑已有词典靠手工用例 T5。）
- 导入对话框：粘贴后导入，提示数量；非 JSON 时提示错误。

## 云端浏览器检查（2026-12-18）

- 德语词形还原跳转服务正常：`Häuser` 跳到 Cambridge 的 `Haus`，`ging` 跳到 Eudic 的 `gehen`。
- 目标词典网站拦截了云端的无头浏览器（“Your request was blocked.”），所以 CSS 的实际效果只能在真机上看。

## 只能在真机上做的检查

在 Android 和 Windows 各做一遍：

1. **渲染**：添加 Reverso (DE-EN)，查 `Haus`，网页能打开，页头和推荐区被 CSS 藏掉。
2. **跳转**：导入 Eudic German [Lemma]，查 `ging`，最后显示的是 `gehen` 词条。
3. **去广告**：打开、关闭“屏蔽广告”各查一次，对比广告是否消失、页面是否完好。
4. **深色模式**：系统切深色，开关“自动调暗”各看一次。
5. **展开模式高度**：显示方式改成展开，长词条不会把页面撑得太高，内容被截断时能在网页里上下拖。
6. **预加载**：打开“标签页同时加载全部词典”，查一个词后马上切到最后一个标签，应该已经加载好；关掉后恢复切到才加载。
7. **登录**：需要登录的词典（比如有会员的站）在 WebView 里登录一次，重启应用后仍保持登录。
8. **Windows**：WebView2 正常启动，和本地词典的 WebView 共用同一个数据目录，不报错。
9. **导入导出**：从 pnl.dev 复制一个帖子的 JSON 导入；全部导出后清空再导入，列表一致。

## 手工测试用例（界面）

| 编号 | 操作 | 预期 |
| --- | --- | --- |
| T1 | 添加：名称留空，保存 | 提示“请输入名称” |
| T2 | 添加：网址 `ftp://x/<word>` | 提示要 http(s) |
| T3 | 添加：网址里没有 `<word>` | 提示网址里要有 `<word>` |
| T4 | 添加合法词典 | 出现在列表并已勾选；查词有它的标签 |
| T5 | 编辑网址后查词 | 用新网址 |
| T6 | 删除 | 列表和词典组里都没有了 |
| T7 | 导入含 2 个静态 + 1 个 AI 的列表 | 导入 2 个，提示跳过 1 个 AI 词典 |
| T8 | 导入一段普通文字 | 提示不是 Dictionariez JSON |
| T9 | 停用网页词典后查一个不存在的词 | 本地词典的相似词建议恢复出现 |
