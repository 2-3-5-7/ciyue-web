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

## 本机德语词表（可选下载）

同一个对话框下面有“本机德语词表”，点“下载（2.5 MB）”。

- 词表是 simplemma 2.0.0 的德语词典，约 85 万个词形，从本仓库的 `data/lemma/de.tsv.xz` 下载（GitHub 的 raw 地址），App 用写死的 SHA-256 校验，对不上就不装。来源和许可见 `data/lemma/README.md`。
- 解压后约 22 MB 存在本机，查词时直接在文件里二分查找，不整个读进内存，手机也吃得消。
- 查原形的顺序：先查本机词表（和 simplemma 一样，先按原样查，再换大小写查一次）；词表里没有的词再问上面的服务；都没有就按原词查。
- 只下了词表、没填服务地址也能用：完全离线。
- 不想要了可以点“删除”。
- 词表只做 simplemma 的“查词典”这一步；它的规则和拆复合词那几步还在服务那边，所以词表查不到的词交给服务。

重新生成词表：`python3 -m pip install simplemma==2.0.0`，再 `python3 -I tools/build_lemma_table.py data/lemma/de.tsv.xz`，然后把输出的 sha256 和文件大小填进 `lib/services/lemma_table.dart`。

代码：`lib/services/lemma_table.dart`（下载、校验、查找），`lib/services/lemma.dart` 里的 `LocalLemmaTable`。测试：`test/services/lemma_table_test.dart`，其中一组直接解压仓库里的真词表，查 Häuser、ging、Kinder、besser。
