# 网页词典（ciyue-web 分支，App 名 DictBund）

这一组文档（放在 `docs-web/`，不放 `docs/`，免得触发上游的文档网站部署）讲 ciyue-web 在 Ciyue 之上加的“网页词典”：把在线词典网页当成一本词典，和本地 MDict/StarDict 词典一起查。

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [web-dictionaries.md](web-dictionaries.md) | 功能说明：添加、导入、查词、标签页预加载 | M1 已完成 |
| [config-fields.md](config-fields.md) | 每个配置字段的含义、默认值、存在哪里 | M1 已完成 |
| [import-format.md](import-format.md) | Dictionariez JSON 导入导出格式、字段对照 | M2 已更新 |
| [ai-dictionaries.md](ai-dictionaries.md) | AI 对话页词典：填提示词、按发送才发 | M2 已完成 |
| [ad-blocking.md](ad-blocking.md) | 请求级去广告：名单、各平台怎么拦 | M2 已完成 |
| [presets.md](presets.md) | API 词典、同站多条目、预设、设备并发上限 | M3 已完成 |
| [releasing.md](releasing.md) | 打标签自动发 Release | 已配置 |
| [progress.md](progress.md) | 做到哪了、下一步做什么（换会话时从这里接着做） | 随时更新 |
| [testing.md](testing.md) | 自动测试覆盖了什么、手工测试用例、只能真机做的检查 | M1 已完成 |
| [sync.md](sync.md) | 配置手动上传下载（带版本）、备份文件 | M4 已完成 |
| [lemma.md](lemma.md) | 词形还原：服务地址、开关、接口约定 | App 这边已完成 |
| [anki.md](anki.md) | 和 Anki 联动的计划 | M6 计划中 |

## 里程碑

- **M1 静态网页词典**：网址模板 + 注入 CSS + 去广告，标签页可同时加载全部词典。
- **M2 动态网页词典**（AI 对话页）：把提示词填进输入框，只在用户按下按钮后发送一次。
- **M3 API 词典和预设**：API 词典（复用 Ciyue 的 AI 设置）、同一网站多套提示词、按单词/句子和语言自动切换的预设、每台设备的并发上限。
- **M4 配置同步**：词典配置随备份、云同步走；API 密钥不同步。
- **M5** 德语词形还原、iOS。
- **M6** Anki 联动。

## 设计原则

- 新代码放在独立文件里，对上游 Ciyue 只改少量“钩子”，方便以后合并上游更新。
- 配置存在 SharedPreferences 里，不改数据库表结构，避免和上游的数据库迁移冲突。
- 不复制 Dictionariez 的代码（GPL）；只读取它公开的 JSON 配置格式。

## 下载测试包

每次推送到 main，GitHub Actions 的 “Flutter” 工作流都会跑测试并打包：

1. 打开仓库的 Actions 页面，点最新一次成功的 “Flutter” 运行。
2. 页面底部 Artifacts 里：
   - **dictbund-android-run<编号>**：里面是 `app-full-dev-release.apk`，包名带 `.full.dev`，可以和官方 Ciyue 同时装。没有正式签名，用的是调试签名。
   - **dictbund-windows-x64-run<编号>**：解压后运行 `dictbund.exe`，不用安装。
   - **dictbund-linux-x64-run<编号>**：解压后运行 `dictbund`。
   - `<编号>` 是 Actions 页上这次运行的编号（#12 就是 run12）。
3. 下载需要登录 GitHub；包保留 90 天。

## 名字

App 叫 **DictBund**（Dict + 德语 Bund，“词典联盟”），Zack 2026-12-19 定的。改了的地方：窗口标题、Windows 的 `dictbund.exe` 和文件信息、Linux 的程序名 `dictbund`（启动脚本 + `dictbund.bin`）、桌面图标名、安卓 App 名、下载文件名。

没改的：安卓包名 `org.eu.mumulhl.ciyue.full.dev` 和 Linux 的应用 ID（改了会被当成另一个 App，已装的数据和设置跟不过来）；仓库名；代码里的包名 `ciyue`；上游的 deb、rpm、AppImage、Flatpak 打包脚本（本仓库不打这些包）。关于页写着“DictBund 基于 Ciyue（词悦）”，原 MIT 许可（LICENSE）保留。

图标是一摞书加一朵花（`icon-final.png`，原样不翻转），安卓启动时也显示它（白底，不额外停留），桌面没有启动页；关于页顶上是精致版。源图和生成脚本在 `tools/branding/`。

