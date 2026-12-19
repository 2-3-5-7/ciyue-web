# 发版本（Release）

平时：每次推送到 main，Actions 的 “Flutter” 工作流打测试包（`dictbund-android-run<编号>`、`dictbund-windows-x64-run<编号>`、`dictbund-linux-x64-run<编号>`），要登录 GitHub 才能下，90 天后删除。用来边改边测。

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

文件名里的版本号是标签去掉 `web-v`，比如标签 `web-v0.1.0-beta.1`：

- `dictbund-android-0.1.0-beta.1.apk`：和测试包一样，包名带 `.full.dev`，可以和官方词悦同时装，用的是调试签名。
- `dictbund-windows-x64-0.1.0-beta.1.zip`：解压后运行 `dictbund.exe`。
- `dictbund-linux-x64-0.1.0-beta.1.tar.gz`：解压后运行 `dictbund`。

（最早的命名是 `ciyue-web-<标签>-windows.zip` 这种，标签里的 web 会重复一次，比如 `ciyue-web-web-v0.1.0-windows.zip`；那时还没发过版本。中间短暂用过 `ciyue-web-<平台>`。）App 名是 DictBund，见 README 的“名字”一节。

上游的 Release 工作流原本对所有标签都触发，而且要正式签名的密钥，本仓库没有；已经让它跳过 `web-v*` 标签。macOS 构建在本仓库排不到机器，不打。

规则：只有 Zack 说“这版可以发”之后才打标签。
