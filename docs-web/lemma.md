# 词形还原（原形）

查 Häuser 时，德语词典页按原形 Haus 打开；需要时一键换回原词。

## 怎么用

1. 设置 → 管理词典 → 网页词典 → 菜单里的“词形还原服务”，填服务地址，或点“用建议的地址”：
   `https://dict.308611.xyz/?w=<word>&d=raw`
   留空就是关掉，所有词典都按原词查。
2. 每本网页词典的编辑页有“按原形查”开关，默认开。英语、英德方向的词典（内置的 EN-DE 那几本）默认关。AI 对话页和 API 词典不受影响，始终用原词。
3. 查到的原形和原词不同时，词典页上方有一行“Häuser → Haus”，旁边的按钮临时换回原词查一次；换一个词就恢复按原形。

## 服务接口（App 和 Worker 之间的约定）

```
GET https://dict.308611.xyz/?w=<词>&d=raw
200 text/plain; charset=utf-8   正文就是原形，比如 Haus
Access-Control-Allow-Origin: *
```

- App 只把符合 Worker 规则的词发过去：`^[a-zA-ZäöüÄÖÜß0-9-]+$`，最长 80 个字符。词组、带标点的文字直接按原词查。
- 除了 200 加一个干净的单词，其他回答（400、HTML、超时、网络错误）都当作“没有原形”，按原词查，不会卡住页面。所以 Worker 还没加 `d=raw` 时（会回 400 Unsupported Dictionary），App 照常能用，只是不还原。
- 同一个词只问一次，结果记在内存里，同时开着的几本词典共用一次请求。
- Zack 2026-12-19 已经在自己的 Worker 上部署了 `d=raw`（App 这边不改他的 Worker）。

## 代码在哪

- `lib/services/lemma.dart`：地址校验、哪些词能发、解析回答、请求和缓存。
- `lib/ui/core/word_display/web_dictionary_view.dart`：先拿原形再填网址，原形提示条和“换回原词”按钮。
- 测试：`test/services/lemma_test.dart`。

## 以后：App 内置词表（做好了，先撤下）

把 simplemma 的德语词典（约 85 万词形，压缩后 2.5 MB，可选下载，不放进安装包）做成本机词表：本机先查，查不到再问服务。2026-12-19 做完并推送过（提交 c7b28b3a，测试也写了），Zack 决定先测服务这条路，所以紧接着撤掉了（提交 727c41cd）。要恢复：`git revert 727c41cd`。
