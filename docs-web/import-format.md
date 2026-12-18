# Dictionariez JSON 导入导出

## 能粘贴什么

下面三种都能直接粘贴到“从 Dictionariez 导入”：

1. 单个词典对象，就是 pnl.dev 帖子里贴的那段 `{ "dictName": …, "windowUrl": … }`。
2. 词典对象的数组。
3. 外面包一层的对象，词典放在 `dicts` 或 `allDicts` 里。

不是 JSON、或 JSON 里没有词典对象时，提示“这不是 Dictionariez 词典的 JSON”。

## 字段对照

| Dictionariez 字段 | 网页词典字段 | 说明 |
| --- | --- | --- |
| `dictName` | 名称 | 必须有 |
| `windowUrl` | `url` | 必须是 http(s)；普通网页词典必须含 `<word>`，AI 词典不需要 |
| `css` | `css` | 原样保留，包括换行和引号 |
| `fixSpaceInWords` | `space` | |
| `noAdBlocker: true` | `adBlock: false` | |
| `noAutoDarkMode: true` | `autoDarkMode: false` | |
| `inputSelector` | `chat.input` | 有它（或有提示词）就是 AI 对话页词典 |
| `submitButtonSelector` | `chat.submit` | 可选 |
| `prompt`（旧名 `chatgptPrompt`） | `chat.prompt` | |
| `promptWithContext` | `chat.promptWithContext` | 保存下来，导出时原样写回；现在还不用 |
| `translationPrompt` | `chat.translationPrompt` | 查句子时用 |
| `isRichEditor: true` | `chat.richEditor: true` | |
| `autoSend: true` | `chat.autoSend: true` | 我们自己加的字段，Dictionariez 会忽略 |

## 会被跳过的条目

- **无效条目**：没有名称；网址不是 http(s)；普通网页词典网址里没有 `<word>`；AI 词典没有输入框选择器。导入结果里会说跳过了几个。

AI 词典（有 `inputSelector`、`prompt` 或 `chatgptPrompt` 的条目）从 M2 起正常导入，导入结果里会说其中有几个 AI 词典。

## 导出

“全部复制为 Dictionariez JSON”和卡片上的“复制为 Dictionariez JSON”导出的格式就是上表左列，可以再粘回 Dictionariez 或 Puffins；开关为默认值时不写出对应字段。导出再导入，配置完全一样（有自动测试）。
