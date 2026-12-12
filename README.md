# open-proxy-rulesets

Honk keeps the complete `geosite.dat` and `geoip.dat` databases. Mihomo, sing-box, and Surge publish a curated set of commonly used categories generated from those same Honk databases. The `proxy` category from wwqgtxx/clash-rules and MetaCubeX `geolocation-!cn` are separate geosite categories, both included in Honk DAT and client rule formats.

## Sources

- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat): full geosite/geoip base databases.
- [wwqgtxx/clash-rules](https://github.com/wwqgtxx/clash-rules) `direct` + `cn-additional-list`: merged into `geosite:cn`.
- [nekolsd/geoip](https://github.com/nekolsd/geoip): `geoip:cn`.

## Outputs

- Honk: complete `honk/geosite.dat`, `honk/geoip.dat`.
- Mihomo: curated `mihomo/geosite/*.mrs`, `mihomo/geoip/*.mrs`.
- sing-box: curated `sing-box/geosite/*.srs`, `sing-box/geoip/*.srs`.
- Surge: curated `surge/geosite/*.list`, `surge/geoip/*.list`.
- [RULES.md](RULES.md): exact published category list.

Updated daily by GitHub Actions.
