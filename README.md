# open-proxy-rulesets

Mihomo、sing-box、Surge、Egern 和 DAE 的常用代理规则集，每天自动更新。

## 规则来源

- **QuixoticHeart/rule-set**：主要规则来源。
- **MetaCubeX/meta-rules-dat**：仅补充 `category-ads-all`、`category-media`、`category-porn`、`telegram`、`cloudflare`。
- **wwqgtxx/clash-rules**：`cn` 使用 `direct.list` + `cn-additional-list`；`proxy` 使用 `proxy.list`。
- **nekolsd/geoip**：`cncidr` / cnip。

优先级：

```text
cn / cncidr / proxy
    > QuixoticHeart
    > MetaCubeX 常用补充分类
```

## 规则列表

| 用途 | 分类 |
|---|---|
| 广告 | `category-ads-all`（推荐）、`adrules`（激进） |
| 广告与 HTTPDNS | `httpdns` |
| AI、代码托管 | `ai`、`gits` |
| Google | `google`、`googlefcm`、`youtube` |
| Apple | `apple`、`apple-cn`、`apple-proxy`、`apple-tv`、`apns` |
| App Store 下载 | `appstore`（下载慢时走代理） |
| Microsoft | `microsoft`、`microsoft-cn`、`onedrive` |
| 社交 | `telegram`、`tiktok`、`socialmedia`、`socialmedia-cn`、`forum` |
| 流媒体 | `category-media`、`category-porn`、`netflix`、`disney`、`hbo`、`primevideo`、`hulu`、`spotify`、`twitch` |
| 游戏 | `games`、`games-cn` |
| 电商与支付 | `ecommerce`、`paypal`、`crypto` |
| 国内服务 | `cn`、`bilibili`、`douyin` |
| 代理与网络 | `proxy`、`tld-proxy`、`gfw`、`cloudflare`、`cdn`、`speedtest` |
| 私有网络 | `private` |

### GeoIP

```text
apple, bilibili, cn, ecommerce, games, google, googlefcm, netflix,
private, socialmedia, socialmedia-cn, spotify, telegram, twitch, youtube
```

## 文件格式

- Mihomo：`mihomo/geosite/<name>.mrs`、`mihomo/geoip/<name>.mrs`
- sing-box：`sing-box/version5/<name>.srs`
- Surge：`surge/<name>.list`
- Egern：`egern/<name>.yaml`
- DAE：`honk/geosite.dat`、`honk/geoip.dat`

所有规则均为远程可引用文件：

```text
https://raw.githubusercontent.com/Biuovo/open-proxy-rulesets/main/
```
