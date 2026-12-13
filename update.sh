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
fetch "$WORKDIR/quixotic-rule-set.tar.gz" "https://codeload.github.com/QuixoticHeart/rule-set/tar.gz/refs/heads/ruleset"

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
  -out-geosite "$PWD/honk/geosite.dat" \
  -out-geoip "$PWD/honk/geoip.dat" \
  -export-dir "$EXPORT_DIR"

export MH SB PWD
JOBS=$(nproc 2>/dev/null || echo 4)

# Extract the upstream published rule sets. cn, cncidr/cnip, and proxy
# are generated from this repository's existing pipeline below.
mkdir -p "$WORKDIR/quixotic-rule-set"
tar -xzf "$WORKDIR/quixotic-rule-set.tar.gz" -C "$WORKDIR/quixotic-rule-set" --strip-components=1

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

# Rebuild every format in the upstream rule-set layout.
rm -rf "$PWD/egern" "$PWD/mihomo" "$PWD/sing-box" "$PWD/surge"
mkdir -p "$PWD/mihomo/geosite" "$PWD/mihomo/geoip" "$PWD/mihomo/classical" \
  "$PWD/sing-box/version5" "$PWD/sing-box/geosite" "$PWD/sing-box/geoip" \
  "$PWD/surge/geosite" "$PWD/surge/geoip" "$PWD/egern"

QX="$WORKDIR/quixotic-rule-set"
cp -a "$QX/meta/domain/." "$PWD/mihomo/geosite/"
cp -a "$QX/meta/ipcidr/." "$PWD/mihomo/geoip/"
cp -a "$QX/meta/classical/." "$PWD/mihomo/classical/"
cp -a "$QX/meta/"*.list "$PWD/mihomo/"
rm -f "$PWD/mihomo/geosite/cn."* "$PWD/mihomo/geosite/proxy."* \
  "$PWD/mihomo/geoip/cn."* "$PWD/mihomo/geoip/proxy."* \
  "$PWD/mihomo/cn.list" "$PWD/mihomo/cncidr.list" \
  "$PWD/mihomo/cncidr-resolve.list" "$PWD/mihomo/proxy.list"
cp "$CURRENT/mihomo/geosite/cn.mrs" "$PWD/mihomo/geosite/cn.mrs"
cp "$CURRENT/mihomo/geosite/cn.list" "$PWD/mihomo/geosite/cn.list"
cp "$CURRENT/mihomo/geosite/proxy.mrs" "$PWD/mihomo/geosite/proxy.mrs"
cp "$CURRENT/mihomo/geosite/proxy.list" "$PWD/mihomo/geosite/proxy.list"
cp "$CURRENT/mihomo/geoip/cn.mrs" "$PWD/mihomo/geoip/cn.mrs"
cp "$CURRENT/mihomo/geoip/cn.list" "$PWD/mihomo/geoip/cn.list"
cp "$CURRENT/surge/cn.list" "$PWD/mihomo/cn.list"
cp "$CURRENT/surge/cncidr.list" "$PWD/mihomo/cncidr.list"
cp "$CURRENT/surge/cncidr-resolve.list" "$PWD/mihomo/cncidr-resolve.list"
cp "$CURRENT/surge/proxy.list" "$PWD/mihomo/proxy.list"

cp -a "$QX/surge/." "$PWD/surge/"
rm -f "$PWD/surge/cn.list" "$PWD/surge/cncidr.list" \
  "$PWD/surge/cncidr-resolve.list" "$PWD/surge/proxy.list"
cp "$CURRENT/surge/cn.list" "$PWD/surge/cn.list"
cp "$CURRENT/surge/cncidr.list" "$PWD/surge/cncidr.list"
cp "$CURRENT/surge/cncidr-resolve.list" "$PWD/surge/cncidr-resolve.list"
cp "$CURRENT/surge/proxy.list" "$PWD/surge/proxy.list"
# Preserve the previous split-path URLs for the three current exception categories.
cp "$CURRENT/surge/cn.list" "$PWD/surge/geosite/cn.list"
cp "$CURRENT/surge/proxy.list" "$PWD/surge/geosite/proxy.list"
cp "$CURRENT/surge/cncidr.list" "$PWD/surge/geoip/cn.list"

cp -a "$QX/singbox/version5/." "$PWD/sing-box/version5/"
rm -f "$PWD/sing-box/version5/cn.json" "$PWD/sing-box/version5/cn.srs" \
  "$PWD/sing-box/version5/cncidr.json" "$PWD/sing-box/version5/cncidr.srs" \
  "$PWD/sing-box/version5/proxy.json" "$PWD/sing-box/version5/proxy.srs"
cp "$CURRENT/sing-box/geosite/cn.json" "$PWD/sing-box/version5/cn.json"
cp "$CURRENT/sing-box/geosite/cn.srs" "$PWD/sing-box/version5/cn.srs"
cp "$CURRENT/sing-box/geosite/proxy.json" "$PWD/sing-box/version5/proxy.json"
cp "$CURRENT/sing-box/geosite/proxy.srs" "$PWD/sing-box/version5/proxy.srs"
cp "$CURRENT/sing-box/geoip/cn.json" "$PWD/sing-box/version5/cncidr.json"
cp "$CURRENT/sing-box/geoip/cn.srs" "$PWD/sing-box/version5/cncidr.srs"
# Preserve the previous split-path URLs for the current exceptions.
cp "$CURRENT/sing-box/geosite/cn.json" "$PWD/sing-box/geosite/cn.json"
cp "$CURRENT/sing-box/geosite/cn.srs" "$PWD/sing-box/geosite/cn.srs"
cp "$CURRENT/sing-box/geosite/proxy.json" "$PWD/sing-box/geosite/proxy.json"
cp "$CURRENT/sing-box/geosite/proxy.srs" "$PWD/sing-box/geosite/proxy.srs"
cp "$CURRENT/sing-box/geoip/cn.json" "$PWD/sing-box/geoip/cn.json"
cp "$CURRENT/sing-box/geoip/cn.srs" "$PWD/sing-box/geoip/cn.srs"

cp -a "$QX/egern/." "$PWD/egern/"
rm -f "$PWD/egern/cn.yaml" "$PWD/egern/cncidr.yaml" \
  "$PWD/egern/cncidr-resolve.yaml" "$PWD/egern/proxy.yaml"
cp "$CURRENT/egern/cn.yaml" "$PWD/egern/cn.yaml"
cp "$CURRENT/egern/cncidr.yaml" "$PWD/egern/cncidr.yaml"
cp "$CURRENT/egern/cncidr-resolve.yaml" "$PWD/egern/cncidr-resolve.yaml"
cp "$CURRENT/egern/proxy.yaml" "$PWD/egern/proxy.yaml"

# Mihomo output is MRS-only. MRS cannot encode PROCESS-NAME, DOMAIN-KEYWORD,
# DOMAIN-WILDCARD, or DOMAIN-REGEX, so only domain/ipcidr rule portions are kept.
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
    'All client rule sets use QuixoticHeart/rule-set as the source of truth, except `cn`, `cncidr`/`cnip`, and `proxy`, which retain the existing generated sources.',
    '',
    '- Honk: complete `honk/geosite.dat`, `honk/geoip.dat` (existing local aggregate)',
    '- Mihomo: MRS only at `mihomo/geosite/<name>.mrs` and `mihomo/geoip/<name>.mrs`',
    '- Mihomo MRS supports domain/ipcidr rules only; DOMAIN-KEYWORD, DOMAIN-WILDCARD, DOMAIN-REGEX, and PROCESS-NAME portions are not published in the MRS-only tree.',
    '- sing-box: `sing-box/version5/<name>.json`, `sing-box/version5/<name>.srs`',
    '- Surge: `surge/<name>.list`',
    '- Egern: `egern/<name>.yaml`',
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
