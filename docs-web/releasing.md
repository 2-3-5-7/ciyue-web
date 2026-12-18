# 发版本（Release）

平时：每次推送到 main，Actions 的 “Flutter” 工作流打测试包（Apk、Windows、Linux），要登录 GitHub 才能下，90 天后删除。用来边改边测。

测好了要发版本时：推一个 `web-v` 开头的标签，工作流 “Web release”（`.github/workflows/web-release.yml`）会重新打三个平台的包，发到仓库的 Releases 页。不用登录就能下，不会过期。

| 标签 | 结果 |
| --- | --- |
| `web-v0.1.0` | 正式版本 |
| `web-v0.1.0-beta.1`、`web-v0.1.0-rc.1` | 预发布（版本号里带 `-` 就算） |

```bash
git tag web-v0.1.0-beta.1
git push fork web-v0.1.0-beta.1
```

发布的文件：

- `ciyue-web-<标签>-android.apk`：和测试包一样，包名带 `.full.dev`，可以和官方词悦同时装，用的是调试签名。
- `ciyue-web-<标签>-windows.zip`：解压后运行 `ciyue.exe`。
- `ciyue-web-<标签>-linux.tar.gz`：解压后运行 `ciyue`。

上游的 Release 工作流原本对所有标签都触发，而且要正式签名的密钥，本仓库没有；已经让它跳过 `web-v*` 标签。macOS 构建在本仓库排不到机器，不打。

规则：只有 Zack 说“这版可以发”之后才打标签。
