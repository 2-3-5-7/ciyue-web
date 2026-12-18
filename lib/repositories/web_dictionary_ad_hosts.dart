// ciyue-web: the built-in list of ad networks whose requests web
// dictionaries block before anything is downloaded.
//
// This list is global and has nothing to do with a dictionary's own CSS:
// the CSS only restyles the page, this list decides which requests never
// leave the device. A dictionary turns it on or off with its ad blocking
// switch.

/// Ad and ad-tracking networks. A request to one of these hosts, or to any
/// of their subdomains, is blocked while ad blocking is on. Only networks
/// that serve ads: page assets, fonts and analytics that pages may need to
/// work are left alone.
const webDictionaryAdHosts = [
  "doubleclick.net",
  "googlesyndication.com",
  "googleadservices.com",
  "adservice.google.com",
  "googletagservices.com",
  "amazon-adsystem.com",
  "adnxs.com",
  "taboola.com",
  "outbrain.com",
  "criteo.com",
  "criteo.net",
  "pubmatic.com",
  "rubiconproject.com",
  "openx.net",
  "media.net",
  "moatads.com",
  "adsafeprotected.com",
  "smartadserver.com",
  "teads.tv",
  "yieldmo.com",
  "adsrvr.org",
  "casalemedia.com",
  "indexww.com",
  "3lift.com",
  "sharethrough.com",
  "sovrn.com",
  "lijit.com",
  "bidswitch.net",
  "gumgum.com",
  "adform.net",
  "pos.baidu.com",
  "cpro.baidu.com",
  "mobads.baidu.com",
  "gdt.qq.com",
];

/// Whether [url] goes to one of the [webDictionaryAdHosts].
bool isWebDictionaryAdUrl(String url) {
  final Uri uri;
  try {
    uri = Uri.parse(url);
  } on FormatException {
    return false;
  }
  if (uri.scheme != "http" && uri.scheme != "https") return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;
  for (final adHost in webDictionaryAdHosts) {
    if (host == adHost || host.endsWith(".$adHost")) return true;
  }
  return false;
}
