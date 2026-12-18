# 网页词典配置字段

## 存在哪里

- 词典本身（名称、启用、排序、词典组）和本地词典一样存在应用数据库的 `dictionaries` 表里，`type = 5`（web），`path = "web:<id>"`。
- 网页相关的配置存在 SharedPreferences 的 `webDictionaries` 键里，是一个 JSON 对象，键是词典的 id，值是下面的字段。
- “标签页同时加载全部词典”存在 `webDictionaryPreloadAll`（布尔）。

这样不需要改数据库结构，上游 Ciyue 以后加数据库迁移时不会冲突。读到损坏的 JSON 时当作空配置，不会崩。

## 字段

| 字段（存储键） | 表单上的名字 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `url` | 网址 | 必填 | 必须以 http:// 或 https:// 开头，且含 `<word>`。可以出现多次，每处都会替换。 |
| `css` | 注入的 CSS | 空 | 页面开始加载时注入，常用来 `display: none !important` 掉不需要的部分。 |
| `space` | 词组中的空格替换为 | 空 | 查词组时用它连接各个词，例如 `-` 让 `give up` 变成 `give-up`。留空则用 `%20`。 |
| `adBlock` | 屏蔽广告 | 开 | 关掉后不再拦截广告域名（有些网站拦了会坏）。通用的去广告 CSS 也一并关掉。 |
| `autoDarkMode` | 深色模式下自动调暗网页 | 开 | 关掉后深色模式下网页保持原样（网站自带深色主题时有用）。 |

AI 对话页词典多一个 `chat` 对象：

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `input` | 必填 | 输入框的 CSS 选择器 |
| `submit` | 空 | 发送按钮的 CSS 选择器；空则按回车 |
| `prompt` | 空 | 查单词、词组的提示词，`<word>` 换成查的词；空则只填词 |
| `promptWithContext` | 空 | 从 Dictionariez 带过来的，暂不使用 |
| `translationPrompt` | 空 | 查句子时的提示词；空则用 `prompt` |
| `richEditor` | 关 | 输入框是 contenteditable 富文本编辑器 |
| `autoSend` | 关 | 填好后直接发送，每次查词最多一次 |

API 词典多一个 `api` 对象（这时 `url` 为空）：

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `provider` | 空 | AI 设置里的服务商 id；空则跟随 AI 设置当前的服务商 |
| `model` | 空 | 模型 id；空则用 AI 设置里这个服务商的模型 |
| `prompt` | 空 | 查单词的提示词 |
| `translationPrompt` | 空 | 查句子的提示词；空则用 `prompt` |
| `manual` | 关 | 点“提问”才请求 |

`site`（可选）：同一网站各条目共用的键。键相同的条目共享网址、CSS、空格替换、两个开关、选择器（或 API 的服务商和模型）。

名称存在数据库的词典标题里，不在这个 JSON 中。预设规则和本机网页上限见 [presets.md](presets.md)。

## 网址里的词怎么编码

1. 去掉首尾空格。
2. 按空白拆成几个词，每个词做 URL 编码（`Häuser` → `H%C3%A4user`）。
3. 用 `space` 字段把它们连起来（为空时用 `%20`）。
4. 替换网址里所有的 `<word>`。

## 校验

表单保存前检查：名称不能为空；网址必须是 http(s)；网址里必须有 `<word>`。
