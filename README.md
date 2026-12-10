# open-proxy-rulesets

Unified proxy rulesets synced from `honk/geosite.dat` and `honk/geoip.dat` for **Honk**, **Mihomo**, **sing-box**, and **Surge**.

## Sources

- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat): base `geosite.dat` and `geoip.dat` (all categories except `cn`).
- [wwqgtxx/clash-rules](https://github.com/wwqgtxx/clash-rules) (`direct`) + `cn-additional-list`: merged into `geosite:cn`.
- [nekolsd/geoip](https://github.com/nekolsd/geoip): `geoip:cn`.

## Generated outputs

- **Honk (`.dat`)**: `honk/geosite.dat`, `honk/geoip.dat`
- **Mihomo (`.mrs`)**: `mihomo/geosite/<name>.mrs`, `mihomo/geoip/<name>.mrs`
- **sing-box (`.srs`)**: `sing-box/geosite/<name>.srs`, `sing-box/geoip/<name>.srs`
- **Surge (`.list`)**: `surge/geosite/<name>.list`, `surge/geoip/<name>.list`
- **Rule index**: [RULES.md](./RULES.md)

Updated automatically every 24 hours.
