# open-proxy-rulesets

Unified proxy rulesets for **Mihomo**, **sing-box**, **Surge**, **Honk**.

## Sources

- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat): categories not provided by DustinWin, plus `PrivateIP` and `TelegramIP`, and the base `geosite.dat` / `geoip.dat` for `honk/`.
- [wwqgtxx/clash-rules](https://github.com/wwqgtxx/clash-rules) (`direct`) + `cn-additional-list`: merged into `geosite:cn` in `honk/geosite.dat`.
- [nekolsd/geoip](https://github.com/nekolsd/geoip): `CNIP` and `geoip:cn` in `honk/geoip.dat`.

## Generated outputs

- `mihomo/*.mrs`
- `sing-box/*.srs`
- `surge/*.list`
- `honk/geosite.dat`
- `honk/geoip.dat`

Updated automatically every 24 hours.
