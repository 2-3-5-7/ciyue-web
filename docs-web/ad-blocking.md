# 请求级去广告

## 两件事分开

- **词典自己的 CSS**：只管样式（隐藏页头、调 padding 等），原样来自 Dictionariez 配置，我们一个字不改，也不从里面分析出要拦的网址。
- **请求拦截**：一份内置的全局广告网络名单（`lib/repositories/web_dictionary_ad_hosts.dart`，34 个域名，含子域名），在请求发出前就拦掉，广告根本不下载，省流量。每个词典只有一个开关“屏蔽广告”（Dictionariez 的 `noAdBlocker: true` 就是关）。

名单里只有专门投广告的网络（doubleclick、googlesyndication、amazon-adsystem、taboola、百度联盟 pos/cpro/mobads、腾讯广点通 gdt.qq.com 等），不拦字体、页面资源和普通统计，免得把词典页面拦坏。

另外还有一段通用的“隐藏广告位”样式（`ins.adsbygoogle` 之类），只隐藏明确是广告的元素，和词典自己的 CSS 互不相干。

## 各平台怎么拦

| 平台 | 方式 | 广告是否下载 |
| --- | --- | --- |
| Android | WebView 内容拦截器（在 `shouldInterceptRequest` 里返回空响应） | 不下载 |
| iOS / macOS | WKContentRuleList 内容规则 | 不下载 |
| Windows | WebView2 的请求拦截（`WebResourceRequested`），对名单里的网址直接回一个空的 204 | 不下载 |
| Linux | 用的是上游的 WPE WebView，没有接入，只有隐藏样式 | 会下载，只是不显示 |

Windows 上每个请求都要经过一次应用代码判断，页面资源很多时会稍慢一点，所以只在开了“屏蔽广告”的词典上启用。
