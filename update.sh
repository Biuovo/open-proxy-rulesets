#!/usr/bin/env bash
set -euo pipefail

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

ARCH=$(uname -m)
case "$ARCH" in
  x86_64|amd64) GOARCH=amd64 ;;
  aarch64|arm64) GOARCH=arm64 ;;
  *) echo "Unsupported arch: $ARCH" >&2; exit 1 ;;
esac

fetch() { curl -fL --retry 5 --retry-delay 5 -o "$1" "$2"; }

install_tools() {
  if [ -x "${MIHOMO_BIN:-}" ]; then
    MH="$MIHOMO_BIN"
  elif command -v mihomo >/dev/null 2>&1; then
    MH=$(command -v mihomo)
  else
    python3 - "$GOARCH" "$WORKDIR/mihomo.gz" <<'PY'
import json, sys, urllib.request
arch, out = sys.argv[1], sys.argv[2]
data=json.load(urllib.request.urlopen('https://api.github.com/repos/MetaCubeX/mihomo/releases/latest'))
assets=[a for a in data['assets'] if a['name'].endswith('.gz')]
prefs=[f'mihomo-linux-{arch}-compatible-', f'mihomo-linux-{arch}-'] if arch=='amd64' else [f'mihomo-linux-{arch}-']
url=None
for pref in prefs:
    m=[a for a in assets if a['name'].startswith(pref)]
    if m:
        url=m[0]['browser_download_url']; break
if not url: raise SystemExit('mihomo asset not found')
urllib.request.urlretrieve(url, out)
PY
    gunzip -f "$WORKDIR/mihomo.gz"
    chmod +x "$WORKDIR/mihomo"
    MH="$WORKDIR/mihomo"
  fi

  if [ -x "${SING_BOX_BIN:-}" ]; then
    SB="$SING_BOX_BIN"
  elif command -v sing-box >/dev/null 2>&1; then
    SB=$(command -v sing-box)
  else
    SB_VER=$(python3 - <<'PY'
import json, urllib.request
print(json.load(urllib.request.urlopen('https://api.github.com/repos/SagerNet/sing-box/releases/latest'))['tag_name'].lstrip('v'))
PY
)
    fetch "$WORKDIR/sing-box.tar.gz" "https://github.com/SagerNet/sing-box/releases/latest/download/sing-box-${SB_VER}-linux-${GOARCH}-musl.tar.gz"
    mkdir -p "$WORKDIR/singbox"
    tar -xzf "$WORKDIR/sing-box.tar.gz" -C "$WORKDIR/singbox"
    SB=$(find "$WORKDIR/singbox" -type f -name sing-box | head -n1)
    chmod +x "$SB"
  fi
}

install_tools

echo "Using mihomo: $($MH -v | head -n1)"
echo "Using sing-box: $($SB version | head -n1)"

# Honk / V2Ray dat sources (MetaCubeX base + merged CN domains + nekolsd CNIP)
fetch "$WORKDIR/meta-geosite.dat" https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/release/geosite.dat
fetch "$WORKDIR/meta-geoip.dat" https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/release/geoip.dat
fetch "$WORKDIR/ww-direct.list" https://raw.githubusercontent.com/wwqgtxx/clash-rules/release/direct.list
fetch "$WORKDIR/cn-additional-list.txt" https://static-file-global.353355.xyz/rules/cn-additional-list.txt
fetch "$WORKDIR/CNIP.raw" https://raw.githubusercontent.com/nekolsd/geoip/release/text/cn.txt
fetch "$WORKDIR/ww-proxy.list" https://raw.githubusercontent.com/wwqgtxx/clash-rules/release/proxy.list
fetch "$WORKDIR/rabbit-apple.yaml" https://raw.githubusercontent.com/Rabbit-Spec/Clash/Master/Rules/Apple.yaml
fetch "$WORKDIR/quixotic-rule-set.tar.gz" "https://codeload.github.com/QuixoticHeart/rule-set/tar.gz/refs/heads/ruleset"
mkdir -p "$WORKDIR/quixotic-rule-set"
tar -xzf "$WORKDIR/quixotic-rule-set.tar.gz" -C "$WORKDIR/quixotic-rule-set" --strip-components=1

QX_SRC="$WORKDIR/quixotic-rule-set"
QX="$WORKDIR/quixotic-curated"
GEOSITE_KEEP="adrules category-ads-all ai bilibili cdn cn crypto disney douyin ecommerce forum games games-cn gfw gits google googlefcm hbo httpdns hulu microsoft microsoft-cn netflix onedrive paypal primevideo private proxy socialmedia socialmedia-cn speedtest spotify telegram tiktok tld-proxy twitch youtube category-media category-porn cloudflare"
GEOIP_KEEP="bilibili cn ecommerce games google googlefcm netflix private socialmedia socialmedia-cn spotify telegram twitch youtube"
mkdir -p "$QX/meta/domain" "$QX/meta/ipcidr" "$QX/surge" "$QX/singbox/version5" "$QX/egern"
for n in $GEOSITE_KEEP; do
  for ext in list mrs; do
    if [ -f "$QX_SRC/meta/domain/$n.$ext" ]; then cp "$QX_SRC/meta/domain/$n.$ext" "$QX/meta/domain/"; fi
  done
  if [ -f "$QX_SRC/surge/$n.list" ]; then cp "$QX_SRC/surge/$n.list" "$QX/surge/"; fi
  if [ -f "$QX_SRC/egern/$n.yaml" ]; then cp "$QX_SRC/egern/$n.yaml" "$QX/egern/"; fi
done
for n in $GEOIP_KEEP; do
  for ext in list mrs; do
    if [ -f "$QX_SRC/meta/ipcidr/$n.$ext" ]; then cp "$QX_SRC/meta/ipcidr/$n.$ext" "$QX/meta/ipcidr/"; fi
  done
done
for n in $GEOSITE_KEEP $GEOIP_KEEP; do
  for ext in json srs; do
    if [ -f "$QX_SRC/singbox/version5/$n.$ext" ]; then cp "$QX_SRC/singbox/version5/$n.$ext" "$QX/singbox/version5/"; fi
  done
done

# Apple is reduced to two categories:
#   apple     - Rabbit-Spec Apple rules, used for international Apple and App Store downloads
#   apple-cn  - QuixoticHearts China Apple rules minus download CDN domains, used for direct access
APPLE_BUILD="$WORKDIR/apple-build"
mkdir -p "$APPLE_BUILD"
python3 - "$WORKDIR/rabbit-apple.yaml" "$QX_SRC/surge/apple-cn.list" "$APPLE_BUILD" <<'PY'
import json
import sys
from pathlib import Path

rabbit = Path(sys.argv[1])
apple_cn_file = Path(sys.argv[2])
out = Path(sys.argv[3])

def parse_rabbit(path):
    exact, suffix = set(), set()
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line.startswith("- "):
            continue
        parts = line[2:].split(",")
        if len(parts) < 2:
            continue
        kind, value = parts[0].strip(), parts[1].strip().lower()
        if kind == "DOMAIN":
            exact.add(value)
        elif kind == "DOMAIN-SUFFIX":
            suffix.add(value)
    return exact, suffix

def parse_surge(path):
    exact, suffix = set(), set()
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(",")
        if len(parts) < 2:
            continue
        if parts[0] == "DOMAIN":
            exact.add(parts[1].strip().lower())
        elif parts[0] == "DOMAIN-SUFFIX":
            suffix.add(parts[1].strip().lower())
    return exact, suffix

apple_exact, apple_suffix = parse_rabbit(rabbit)
cn_exact, cn_suffix = parse_surge(apple_cn_file)

# Download/storefront CDN domains belong to apple (proxy), not apple-cn (direct).
exclude_suffixes = ("aaplimg.com", "cdn-apple.com", "mzstatic.com", "itunes.com", "appstore.com")
exclude_exact = {
    "apps.apple.com",
    "itunes.apple.com",
    "amp-api.media.apple.com",
    "appldnld.apple.com",
    "oscdn.apple.com",
    "swcdn.apple.com",
    "adcdownload.apple.com",
    "adcdownload.apple.com.akadns.net",
    "oscdn.origin-apple.com.akadns.net",
    "updates-http.cdn-apple.com.akadns.net",
}

def is_download_domain(value):
    if value in exclude_exact:
        return True
    return any(value == s or value.endswith("." + s) for s in exclude_suffixes)

cn_exact = {v for v in cn_exact if not is_download_domain(v)}
cn_suffix = {v for v in cn_suffix if not is_download_domain(v)}

def emit(name, exact, suffix):
    exact, suffix = sorted(exact), sorted(suffix)
    (out / (name + ".list")).write_text("\n".join(["+." + v for v in suffix] + exact) + "\n")
    (out / (name + ".mihomo.txt")).write_text("\n".join(["." + v for v in suffix] + exact) + "\n")
    (out / (name + ".surge.list")).write_text("\n".join(["DOMAIN-SUFFIX," + v for v in suffix] + ["DOMAIN," + v for v in exact]) + "\n")
    sb_rules = {}
    if exact:
        sb_rules["domain"] = exact
    if suffix:
        sb_rules["domain_suffix"] = suffix
    (out / (name + ".json")).write_text(json.dumps({"version": 1, "rules": [sb_rules]}, separators=(",", ":")))
    lines = []
    if exact:
        lines.append("domain_set:")
        lines.extend("- " + json.dumps(v) for v in exact)
    if suffix:
        lines.append("domain_suffix_set:")
        lines.extend("- " + json.dumps(v) for v in suffix)
    (out / (name + ".yaml")).write_text("\n".join(lines) + "\n")

emit("apple", apple_exact, apple_suffix)
emit("apple-cn", cn_exact, cn_suffix)
PY
for name in apple apple-cn; do
  cp "$APPLE_BUILD/$name.list" "$QX/meta/domain/$name.list"
  "$MH" convert-ruleset domain text "$APPLE_BUILD/$name.mihomo.txt" "$QX/meta/domain/$name.mrs"
  cp "$APPLE_BUILD/$name.surge.list" "$QX/surge/$name.list"
  "$SB" rule-set compile -o "$QX/singbox/version5/$name.srs" "$APPLE_BUILD/$name.json"
  cp "$APPLE_BUILD/$name.yaml" "$QX/egern/$name.yaml"
done

rm -rf egern honk mihomo sing-box surge
mkdir -p honk \
  egern \
  mihomo/geosite mihomo/geoip \
  sing-box/geosite sing-box/geoip \
  surge/geosite surge/geoip

EXPORT_DIR="$WORKDIR/export"
GOTOOLCHAIN=auto go -C tools/datbuilder run . \
  -base-geosite "$WORKDIR/meta-geosite.dat" \
  -base-geoip "$WORKDIR/meta-geoip.dat" \
  -cn-direct "$WORKDIR/ww-direct.list" \
  -cn-additional "$WORKDIR/cn-additional-list.txt" \
  -proxy-list "$WORKDIR/ww-proxy.list" \
  -cn-ip "$WORKDIR/CNIP.raw" \
  -quixotic-meta "$QX/meta" \
  -out-geosite "$PWD/honk/geosite.dat" \
  -out-geoip "$PWD/honk/geoip.dat" \
  -export-dir "$EXPORT_DIR"

export MH SB PWD
JOBS=$(nproc 2>/dev/null || echo 4)


# Surge (.list) synced directly from exported honk geosite & geoip
cp -a "$EXPORT_DIR/surge/geosite/." surge/geosite/
cp -a "$EXPORT_DIR/surge/geoip/." surge/geoip/

# Mihomo (.mrs) compiled in parallel
find "$EXPORT_DIR/mihomo_txt/geosite" -name '*.txt' -print0 | xargs -0 -P "$JOBS" -I{} sh -c '
  f="{}"
  name=$(basename "$f" .txt)
  "$MH" convert-ruleset domain text "$f" "$PWD/mihomo/geosite/${name}.mrs"
'
find "$EXPORT_DIR/mihomo_txt/geoip" -name '*.txt' -print0 | xargs -0 -P "$JOBS" -I{} sh -c '
  f="{}"
  name=$(basename "$f" .txt)
  "$MH" convert-ruleset ipcidr text "$f" "$PWD/mihomo/geoip/${name}.mrs"
'

# sing-box (.srs) compiled in parallel
find "$EXPORT_DIR/singbox_json/geosite" -name '*.json' -print0 | xargs -0 -P "$JOBS" -I{} sh -c '
  f="{}"
  name=$(basename "$f" .json)
  "$SB" rule-set compile -o "$PWD/sing-box/geosite/${name}.srs" "$f"
'
find "$EXPORT_DIR/singbox_json/geoip" -name '*.json' -print0 | xargs -0 -P "$JOBS" -I{} sh -c '
  f="{}"
  name=$(basename "$f" .json)
  "$SB" rule-set compile -o "$PWD/sing-box/geoip/${name}.srs" "$f"
'

BASE="$WORKDIR/meta-supplement"
export BASE
mkdir -p "$BASE/mihomo/geosite" "$BASE/mihomo/geoip" \
  "$BASE/singbox-split/geosite" "$BASE/singbox-split/geoip" \
  "$BASE/singbox-json" "$BASE/sing-box/version5" \
  "$BASE/surge/geosite" "$BASE/surge/geoip" "$BASE/egern"

# Preserve the curated MetaCubeX output as the supplement layer.
cp -a "$PWD/mihomo/geosite/." "$BASE/mihomo/geosite/"
cp -a "$PWD/mihomo/geoip/." "$BASE/mihomo/geoip/"
cp -a "$PWD/sing-box/geosite/." "$BASE/singbox-split/geosite/"
cp -a "$PWD/sing-box/geoip/." "$BASE/singbox-split/geoip/"
cp -a "$PWD/surge/geosite/." "$BASE/surge/geosite/"
cp -a "$PWD/surge/geoip/." "$BASE/surge/geoip/"

python3 - "$EXPORT_DIR/singbox_json" "$BASE" <<'PY'
import json
import sys
from pathlib import Path

source = Path(sys.argv[1])
base = Path(sys.argv[2])
json_out = base / "singbox-json"
egern_out = base / "egern"
json_out.mkdir(parents=True, exist_ok=True)
egern_out.mkdir(parents=True, exist_ok=True)

rules_by_name = {}
for kind in ("geosite", "geoip"):
    for path in sorted((source / kind).glob("*.json")):
        data = json.loads(path.read_text())
        rules_by_name.setdefault(path.stem, []).extend(data.get("rules", []))

order = ["domain_set", "domain_suffix_set", "domain_keyword_set", "domain_regex_set", "ip_cidr_set", "ip_cidr6_set"]
mapping = {
    "domain": "domain_set",
    "domain_suffix": "domain_suffix_set",
    "domain_keyword": "domain_keyword_set",
    "domain_regex": "domain_regex_set",
}

for name, rules in rules_by_name.items():
    (json_out / f"{name}.json").write_text(json.dumps({"version": 1, "rules": rules}, ensure_ascii=False, separators=(",", ":")))
    sections = {}
    ip_values = []
    for rule in rules:
        for key, section in mapping.items():
            sections.setdefault(section, set()).update(rule.get(key, []))
        ip_values.extend(rule.get("ip_cidr", []))
    ip4, ip6 = set(), set()
    for cidr in ip_values:
        (ip6 if ":" in cidr else ip4).add(cidr)
    if ip4:
        sections["ip_cidr_set"] = ip4
    if ip6:
        sections["ip_cidr6_set"] = ip6
    lines = ["no_resolve: true"] if ip_values else []
    for section in order:
        values = sorted(sections.get(section, []))
        if not values:
            continue
        lines.append(section + ":")
        lines.extend("- " + json.dumps(value, ensure_ascii=False) for value in values)
    (egern_out / f"{name}.yaml").write_text("\n".join(lines) + "\n")

# Complete Surge lists are the union of the MetaCubeX domain and IP parts.
surge = base / "surge"
surge_names = set()
for kind in ("geosite", "geoip"):
    surge_names.update(p.stem for p in (surge / kind).glob("*.list"))
for name in sorted(surge_names):
    parts = []
    for kind in ("geosite", "geoip"):
        path = surge / kind / f"{name}.list"
        if path.exists():
            parts.append(path.read_text().rstrip("\n"))
    (surge / f"{name}.list").write_text("\n".join(part for part in parts if part) + "\n")
PY

find "$BASE/singbox-json" -name '*.json' -print0 | xargs -0 -P "$JOBS" -I{} sh -c '
  f="{}"
  name=$(basename "$f" .json)
  "$SB" rule-set compile -o "$BASE/sing-box/version5/${name}.srs" "$f"
'

CURRENT="$WORKDIR/current-exceptions"
mkdir -p "$CURRENT/mihomo/geosite" "$CURRENT/mihomo/geoip" \
  "$CURRENT/sing-box/geosite" "$CURRENT/sing-box/geoip" \
  "$CURRENT/surge" "$CURRENT/egern"

# Snapshot only the three categories that keep the existing data source.
cp "$PWD/mihomo/geosite/cn.mrs" "$CURRENT/mihomo/geosite/cn.mrs"
cp "$PWD/mihomo/geosite/proxy.mrs" "$CURRENT/mihomo/geosite/proxy.mrs"
cp "$PWD/mihomo/geoip/cn.mrs" "$CURRENT/mihomo/geoip/cn.mrs"
cp "$EXPORT_DIR/mihomo_txt/geosite/cn.txt" "$CURRENT/mihomo/geosite/cn.list"
cp "$EXPORT_DIR/mihomo_txt/geosite/proxy.txt" "$CURRENT/mihomo/geosite/proxy.list"
cp "$EXPORT_DIR/mihomo_txt/geoip/cn.txt" "$CURRENT/mihomo/geoip/cn.list"

cp "$PWD/sing-box/geosite/cn.srs" "$CURRENT/sing-box/geosite/cn.srs"
cp "$PWD/sing-box/geosite/proxy.srs" "$CURRENT/sing-box/geosite/proxy.srs"
cp "$PWD/sing-box/geoip/cn.srs" "$CURRENT/sing-box/geoip/cn.srs"
cp "$EXPORT_DIR/singbox_json/geosite/cn.json" "$CURRENT/sing-box/geosite/cn.json"
cp "$EXPORT_DIR/singbox_json/geosite/proxy.json" "$CURRENT/sing-box/geosite/proxy.json"
cp "$EXPORT_DIR/singbox_json/geoip/cn.json" "$CURRENT/sing-box/geoip/cn.json"

cp "$PWD/surge/geosite/cn.list" "$CURRENT/surge/cn.list"
cp "$PWD/surge/geosite/proxy.list" "$CURRENT/surge/proxy.list"
cp "$PWD/surge/geoip/cn.list" "$CURRENT/surge/cncidr.list"
sed 's/,no-resolve$//' "$CURRENT/surge/cncidr.list" > "$CURRENT/surge/cncidr-resolve.list"

# Convert the preserved Sing-box JSON rules to Egern native YAML.
python3 - "$CURRENT" <<'PY'
import json
import sys
from pathlib import Path

current = Path(sys.argv[1])
outdir = current / "egern"
outdir.mkdir(parents=True, exist_ok=True)

def as_egern(source, destination, no_resolve=False):
    data = json.loads((current / "sing-box" / source).read_text())
    sections = {}
    for rule in data.get("rules", []):
        mapping = {
            "domain": "domain_set",
            "domain_suffix": "domain_suffix_set",
            "domain_keyword": "domain_keyword_set",
            "domain_regex": "domain_regex_set",
            "ip_cidr": "ip_cidr_set",
        }
        for key, section in mapping.items():
            sections.setdefault(section, set()).update(rule.get(key, []))
    ip4, ip6 = set(), set()
    for cidr in sections.pop("ip_cidr_set", set()):
        (ip6 if ":" in cidr else ip4).add(cidr)
    if ip4:
        sections["ip_cidr_set"] = ip4
    if ip6:
        sections["ip_cidr6_set"] = ip6
    lines = ["no_resolve: true"] if no_resolve else []
    order = ["domain_set", "domain_suffix_set", "domain_keyword_set", "domain_regex_set", "ip_cidr_set", "ip_cidr6_set"]
    for section in order:
        values = sorted(sections.get(section, []))
        if not values:
            continue
        lines.append(section + ":")
        lines.extend("- " + json.dumps(value, ensure_ascii=False) for value in values)
    (outdir / destination).write_text("\n".join(lines) + "\n")

as_egern("geosite/cn.json", "cn.yaml")
as_egern("geosite/proxy.json", "proxy.yaml")
as_egern("geoip/cn.json", "cncidr.yaml", no_resolve=True)
as_egern("geoip/cn.json", "cncidr-resolve.yaml", no_resolve=False)
PY

# Merge rule sets: QuixoticHeart primary, curated MetaCubeX supplement, current exceptions.
rm -rf "$PWD/egern" "$PWD/mihomo" "$PWD/sing-box" "$PWD/surge"
mkdir -p "$PWD/mihomo/geosite" "$PWD/mihomo/geoip" \
  "$PWD/sing-box/version5" "$PWD/sing-box/geosite" "$PWD/sing-box/geoip" \
  "$PWD/surge/geosite" "$PWD/surge/geoip" "$PWD/egern"

cp -a "$BASE/mihomo/geosite/." "$PWD/mihomo/geosite/"
cp -a "$BASE/mihomo/geoip/." "$PWD/mihomo/geoip/"
cp -a "$BASE/sing-box/version5/." "$PWD/sing-box/version5/"
cp -a "$BASE/singbox-split/geosite/." "$PWD/sing-box/geosite/"
cp -a "$BASE/singbox-split/geoip/." "$PWD/sing-box/geoip/"
cp -a "$BASE/surge/." "$PWD/surge/"
cp -a "$BASE/egern/." "$PWD/egern/"

QX="$WORKDIR/quixotic-curated"
# QuixoticHeart wins for every overlapping category.
for f in "$QX/meta/domain/"*.list; do
  n=$(basename "$f" .list)
  rm -f "$PWD/mihomo/geosite/$n."* "$PWD/mihomo/geoip/$n."*
done
for f in "$QX/meta/ipcidr/"*.list; do
  n=$(basename "$f" .list)
  rm -f "$PWD/mihomo/geosite/$n."* "$PWD/mihomo/geoip/$n."*
done
cp -a "$QX/meta/domain/." "$PWD/mihomo/geosite/"
cp -a "$QX/meta/ipcidr/." "$PWD/mihomo/geoip/"

for f in "$QX/surge/"*.list; do
  n=$(basename "$f" .list)
  rm -f "$PWD/surge/$n.list" "$PWD/surge/geosite/$n.list" "$PWD/surge/geoip/$n.list"
done
cp -a "$QX/surge/." "$PWD/surge/"

for f in "$QX/singbox/version5/"*.srs; do
  n=$(basename "$f" .srs)
  rm -f "$PWD/sing-box/version5/$n.json" "$PWD/sing-box/version5/$n.srs"
done
cp -a "$QX/singbox/version5/." "$PWD/sing-box/version5/"

for f in "$QX/egern/"*.yaml; do
  n=$(basename "$f" .yaml)
  rm -f "$PWD/egern/$n.yaml"
done
cp -a "$QX/egern/." "$PWD/egern/"

# The three preserved categories always come from the existing pipeline.
for n in cn cncidr cncidr-resolve proxy; do
  rm -f "$PWD/mihomo/geosite/$n."* "$PWD/mihomo/geoip/$n."* \
    "$PWD/sing-box/version5/$n.json" "$PWD/sing-box/version5/$n.srs" \
    "$PWD/sing-box/geosite/$n.json" "$PWD/sing-box/geosite/$n.srs" \
    "$PWD/sing-box/geoip/$n.json" "$PWD/sing-box/geoip/$n.srs" \
    "$PWD/surge/$n.list" "$PWD/surge/geosite/$n.list" "$PWD/surge/geoip/$n.list" \
    "$PWD/egern/$n.yaml"
done

cp "$CURRENT/mihomo/geosite/cn.mrs" "$PWD/mihomo/geosite/cn.mrs"
cp "$CURRENT/mihomo/geosite/proxy.mrs" "$PWD/mihomo/geosite/proxy.mrs"
cp "$CURRENT/mihomo/geoip/cn.mrs" "$PWD/mihomo/geoip/cn.mrs"

cp "$CURRENT/sing-box/geosite/cn.json" "$PWD/sing-box/version5/cn.json"
cp "$CURRENT/sing-box/geosite/cn.srs" "$PWD/sing-box/version5/cn.srs"
cp "$CURRENT/sing-box/geosite/proxy.json" "$PWD/sing-box/version5/proxy.json"
cp "$CURRENT/sing-box/geosite/proxy.srs" "$PWD/sing-box/version5/proxy.srs"
cp "$CURRENT/sing-box/geoip/cn.json" "$PWD/sing-box/version5/cncidr.json"
cp "$CURRENT/sing-box/geoip/cn.srs" "$PWD/sing-box/version5/cncidr.srs"
cp "$CURRENT/sing-box/geosite/cn.json" "$PWD/sing-box/geosite/cn.json"
cp "$CURRENT/sing-box/geosite/cn.srs" "$PWD/sing-box/geosite/cn.srs"
cp "$CURRENT/sing-box/geosite/proxy.json" "$PWD/sing-box/geosite/proxy.json"
cp "$CURRENT/sing-box/geosite/proxy.srs" "$PWD/sing-box/geosite/proxy.srs"
cp "$CURRENT/sing-box/geoip/cn.json" "$PWD/sing-box/geoip/cn.json"
cp "$CURRENT/sing-box/geoip/cn.srs" "$PWD/sing-box/geoip/cn.srs"

cp "$CURRENT/surge/cn.list" "$PWD/surge/cn.list"
cp "$CURRENT/surge/cncidr.list" "$PWD/surge/cncidr.list"
cp "$CURRENT/surge/cncidr-resolve.list" "$PWD/surge/cncidr-resolve.list"
cp "$CURRENT/surge/proxy.list" "$PWD/surge/proxy.list"
cp "$CURRENT/surge/cn.list" "$PWD/surge/geosite/cn.list"
cp "$CURRENT/surge/proxy.list" "$PWD/surge/geosite/proxy.list"
cp "$CURRENT/surge/cncidr.list" "$PWD/surge/geoip/cn.list"

cp "$CURRENT/egern/cn.yaml" "$PWD/egern/cn.yaml"
cp "$CURRENT/egern/cncidr.yaml" "$PWD/egern/cncidr.yaml"
cp "$CURRENT/egern/cncidr-resolve.yaml" "$PWD/egern/cncidr-resolve.yaml"
cp "$CURRENT/egern/proxy.yaml" "$PWD/egern/proxy.yaml"

# Mihomo output remains MRS-only.
find "$PWD/mihomo" -type f ! -name '*.mrs' -delete
find "$PWD/mihomo" -type d -empty -delete


# Generate manifest of all synced rules & SHA256SUMS
python3 - <<'PY'
from pathlib import Path

root = Path('.')
mihomo_names = sorted({p.stem for p in (root / 'mihomo' / 'geosite').glob('*.mrs')} | {p.stem for p in (root / 'mihomo' / 'geoip').glob('*.mrs')})
egern_names = sorted(p.stem for p in (root / 'egern').glob('*.yaml'))
surge_names = sorted(p.stem for p in (root / 'surge').glob('*.list'))
singbox_names = sorted(p.stem for p in (root / 'sing-box' / 'version5').glob('*.srs'))

lines = [
    '# RULES',
    '',
    'The published set is intentionally curated. QuixoticHeart/rule-set is primary; a small MetaCubeX set supplies category-ads-all, category-media, category-porn, telegram, and cloudflare. `apple` comes from Rabbit-Spec Apple rules and `apple-cn` is the China Apple subset; `cn`, `cncidr`/`cnip`, and `proxy` retain the existing generated sources.',
    '- Merge order: current exceptions > QuixoticHeart > curated MetaCubeX supplement.',
    '- GeoIP is limited to CN, Telegram, private, and common proxied/media categories.',
    '',
    '- Honk/DAE: `honk/geosite.dat` and `honk/geoip.dat`, using the QuixoticHeart-primary and MetaCubeX-supplement merge.',
    '- Mihomo: MRS only at `mihomo/geosite/<name>.mrs` and `mihomo/geoip/<name>.mrs`; merged categories',
    '- Mihomo MRS supports domain/ipcidr rules only; DOMAIN-KEYWORD, DOMAIN-WILDCARD, DOMAIN-REGEX, and PROCESS-NAME portions are not published in the MRS-only tree.',
    '- sing-box: merged `sing-box/version5/<name>.json`, `sing-box/version5/<name>.srs`',
    '- Surge: merged `surge/<name>.list` plus split compatibility paths',
    '- Egern: merged native YAML `egern/<name>.yaml`',
    '- Preserved current exceptions: `cn`, `cncidr`/`cnip`, `proxy`',
    '- Legacy exception paths remain at `mihomo/geosite`, `mihomo/geoip`, `sing-box/geosite`, `sing-box/geoip`, `surge/geosite`, and `surge/geoip`',
    '',
    '## Mihomo',
    '',
]
lines.extend(f'- `{n}`' for n in mihomo_names)
lines.extend(['', '## sing-box', ''])
lines.extend(f'- `{n}`' for n in singbox_names)
lines.extend(['', '## Surge', ''])
lines.extend(f'- `{n}`' for n in surge_names)
lines.extend(['', '## Egern', ''])
lines.extend(f'- `{n}`' for n in egern_names)
(root / 'RULES.md').write_text('\n'.join(lines) + '\n')
PY

LC_ALL=C find egern honk mihomo sing-box surge -type f | sort | xargs sha256sum > SHA256SUMS
