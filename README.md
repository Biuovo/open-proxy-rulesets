# open-proxy-rulesets

整理过的 Mihomo、sing-box、Surge、Egern 和 DAE 规则集。规则以 [QuixoticHeart/rule-set](https://github.com/QuixoticHeart/rule-set) 为主，少量常用的 MetaCubeX 分类作为补充。

## 合并顺序

```text
当前例外：cn / cncidr(cnip) / proxy
        ↓
QuixoticHeart/rule-set
        ↓
MetaCubeX 常用补充分类
```

- `cn`：`wwqgtxx/clash-rules` direct + cn-additional-list
- `cncidr` / cnip：`nekolsd/geoip`
- `proxy`：`wwqgtxx/clash-rules` proxy
- MetaCubeX 仅补充 `category-ads-all`、`category-media`、`category-porn`、`telegram`、`cloudflare`

## 文件格式

```text
Mihomo domain MRS: mihomo/geosite/<name>.mrs
Mihomo IP MRS:     mihomo/geoip/<name>.mrs
sing-box v5:       sing-box/version5/<name>.srs
Surge:             surge/<name>.list
Egern:             egern/<name>.yaml
DAE:               honk/geosite.dat / honk/geoip.dat
```

远程 URL 前缀：

```text
https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/
```

## 常用规则

| 分类 | 用途 | GeoIP |
|---|---|:---:|
| `category-ads-all` | 保守广告屏蔽，推荐使用 |  |
| `adrules` | 更激进的广告屏蔽，规则量大、可能误杀 |  |
| `ai` | OpenAI、Claude、Gemini、Copilot 等 AI 服务 |  |
| `gits` | GitHub、GitLab、Gitee、GitBook |  |
| `google` | Google 服务 | ✅ |
| `youtube` | YouTube | ✅ |
| `telegram` | Telegram 域名 | ✅ |
| `cloudflare` | Cloudflare 常用服务 |  |
| `apple` | Apple 国际服务 | ✅ |
| `apple-cn` | Apple 中国大陆服务 |  |
| `apple-proxy` | 需要代理的 Apple 服务 |  |
| `apple-tv` | Apple TV |  |
| `microsoft` | Microsoft 国际服务 |  |
| `microsoft-cn` | Microsoft 中国大陆服务 |  |
| `onedrive` | OneDrive |  |
| `socialmedia` | Discord、X、Facebook、Instagram、Reddit、WhatsApp 等 | ✅ |
| `socialmedia-cn` | 微博、知乎、小红书等国内社交平台 | ✅ |
| `tiktok` | TikTok |  |
| `netflix` | Netflix | ✅ |
| `disney` | Disney+ |  |
| `hbo` | HBO Max |  |
| `primevideo` | Prime Video |  |
| `hulu` | Hulu |  |
| `spotify` | Spotify | ✅ |
| `twitch` | Twitch | ✅ |
| `games` | Steam 等国际游戏平台 | ✅ |
| `games-cn` | 国内游戏平台与下载 |  |
| `ecommerce` | Amazon、eBay、Shopee、Shopify 等 | ✅ |
| `crypto` | Binance、OKX、Bybit 等 |  |
| `paypal` | PayPal |  |
| `speedtest` | Ookla Speedtest |  |
| `category-media` | 通用流媒体补充分类 |  |
| `category-porn` | 成人内容补充分类 |  |
| `private` | 私有域名与私有 IP | ✅ |
| `cn` | 中国大陆域名 |  |
| `cncidr` | 中国大陆 IP | ✅ |
| `proxy` | 国外需要代理的域名 |  |

## Mihomo 示例

```yaml
rule-providers:
  ads:
    type: http
    behavior: domain
    format: mrs
    url: "https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/mihomo/geosite/category-ads-all.mrs"
    path: ./rule_providers/ads.mrs
    interval: 86400

  ai:
    type: http
    behavior: domain
    format: mrs
    url: "https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/mihomo/geosite/ai.mrs"
    path: ./rule_providers/ai.mrs
    interval: 86400

  google_ip:
    type: http
    behavior: ipcidr
    format: mrs
    url: "https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/mihomo/geoip/google.mrs"
    path: ./rule_providers/google_ip.mrs
    interval: 86400
```

```yaml
rules:
  - RULE-SET,ads,REJECT
  - RULE-SET,ai,AI
  - RULE-SET,google_ip,Google,no-resolve
```

## Egern 示例

```yaml
rules:
  - rule_set:
      match: "https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/egern/ai.yaml"
      policy: AI
      update_interval: 86400

  - rule_set:
      match: "https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/egern/youtube.yaml"
      policy: YouTube
      update_interval: 86400
```

## DAE 示例

```dae
routing {
    domain(geosite:ai) -> AI
    domain(geosite:google) -> Google
    domain(geosite:youtube) -> YouTube
    domain(geosite:telegram) -> Telegram
    domain(geosite:cn) -> direct
    dip(geoip:cn) -> direct
    fallback: Final
}
```

## 说明

- Mihomo 仅发布 MRS；MRS 不支持 `PROCESS-NAME`、`DOMAIN-KEYWORD`、`DOMAIN-WILDCARD`、`DOMAIN-REGEX`，这些规则不会出现在 Mihomo 输出中。
- 已移除大部分冷门 MetaCubeX 分类，避免仓库体积和规则维护成本持续膨胀。
- `GeoIP` 只保留中国大陆、Telegram、私有地址以及常用代理/流媒体分类。
- 新配置建议使用 QuixoticHeart 分类名，例如 `ai`、`gits`、`microsoft-cn`、`apple-cn`、`games-cn`。
