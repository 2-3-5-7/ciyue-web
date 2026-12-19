# 配置同步（M4）

网页词典的配置（网页词典、AI 对话页、API 词典、预设、原形服务地址、学习语言、自动切换预设）**不自动同步**，Zack 2026-12-19 定的：手动传，整份覆盖，不合并。词悦自己的单词本、标签、闪卡照常由它的云同步自动合并，这里不动。

## 手动上传、下载（云同步页）

在“云同步”里连上 WebDAV / SFTP / S3 之后，页面下面有“网页词典配置（手动）”：

- **上传：用本机覆盖云端**。确认后，把本机这一整份存成云端的最新版本。
- **下载：用云端覆盖本机**。先选版本（显示上传时间和设备名，最上面是最新的），再看一眼会新增或更新几项、删掉哪些，确认后本机变得和那个版本一模一样。
- **版本**：每次上传是一个新文件，在云端文件夹的 `sync/web-config/` 里，文件名是上传时间和设备名。云端保留最新一份和 3 份旧的，更早的自动删掉。传错了可以下载上一个版本再上传回去。
- **本机名称**：只用来显示在版本旁边，不用来区分设备。默认是手机型号（Android）或电脑名（Windows、Linux），在同一个卡片里可以改，存在本机设置里，不跟配置一起上传。
- 正在用的那个预设不会被下载删掉，留到你换走它以后。
- 每台设备各自的“同时加载几页”“预加载全部”不在里面。API 密钥本来就不在词典配置里。

## 本机备份文件

设置 → 备份里“导出”的 JSON 文件也带上这些配置（放在 `ciyueWeb` 一节）。“导入”时：

- 备份里没有、本机有的项，会先列出来，让你选：
  1. **完全恢复成备份**（默认）：本机变回备份时的样子，这些项删掉。
  2. **合并**：备份里的加进来、同名的更新，什么都不删。
  3. 取消：整个导入都不做。
- 没有要删的项就不问，直接恢复。
- 单词本、历史这些还是词悦原来的导入方式（只加不删）。
- 旧的备份文件照样能导入。

## 代码在哪

- `lib/services/cloud_sync/web_settings.dart`：把配置读成一份（按名字），写回去；“完全恢复”要删哪些。
- `lib/services/cloud_sync/web_config_cloud.dart`：云端版本的上传、列出、下载、只留 4 份。
- `lib/services/cloud_sync/web_config_device.dart`：本机名称。
- `lib/ui/pages/settings/web_config_cloud.dart`：云同步页上的卡片；`lib/ui/pages/settings/backup/web_restore_dialog.dart`：导入时的选择框。
- 对上游的钩子：`session_service.dart` 加了 `withConfiguredStore`（用已连上的云端文件夹），`cloud_sync.dart` 放卡片，`backup.dart` 和 `models/backup/backup.dart` 带上 `ciyueWeb`。
- 测试：`test/services/cloud_sync/web_config_cloud_test.dart`（上传再下载、只留 4 份、旧版本能恢复、中文设备名）、`test/services/backup_web_settings_test.dart`（导出导入、完全恢复删掉多的、合并保留、取消不动、旧备份能读）。
