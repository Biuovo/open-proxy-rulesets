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

# Egern (.yaml): mirror QuixoticHeart/rule-set's native Egern rule sets.
# Keep this repository's own CN domain and CN IP outputs instead of upstream's.
mkdir -p "$WORKDIR/quixotic-rule-set"
tar -xzf "$WORKDIR/quixotic-rule-set.tar.gz" -C "$WORKDIR/quixotic-rule-set" --strip-components=1
cp -a "$WORKDIR/quixotic-rule-set/egern/." egern/
rm -f egern/cn.yaml egern/cncidr.yaml egern/cncidr-resolve.yaml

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

# Generate manifest of all synced rules & SHA256SUMS
python3 - <<'PY'
from pathlib import Path

root = Path('.')
geosite_names = sorted(p.stem for p in (root / 'sing-box' / 'geosite').glob('*.srs'))
geoip_names = sorted(p.stem for p in (root / 'sing-box' / 'geoip').glob('*.srs'))
egern_names = sorted(p.stem for p in (root / 'egern').glob('*.yaml'))

lines = [
    '# RULES',
    '',
    f'Synced from `honk/geosite.dat` ({len(geosite_names)} geosite rules), `honk/geoip.dat` ({len(geoip_names)} geoip rules), and {len(egern_names)} native Egern rules.',
    '',
    '- Honk: `honk/geosite.dat`, `honk/geoip.dat`',
    '- `geosite:proxy`: wwqgtxx/clash-rules `proxy.list`, also embedded in Honk `geosite.dat`.',
    '- Mihomo: `mihomo/geosite/<name>.mrs`, `mihomo/geoip/<name>.mrs`',
    '- sing-box: `sing-box/geosite/<name>.srs`, `sing-box/geoip/<name>.srs`',
    '- Surge: `surge/geosite/<name>.list`, `surge/geoip/<name>.list`',
    '- Egern: `egern/<name>.yaml` (QuixoticHeart native YAML; excludes `cn`, `cncidr`, and `cncidr-resolve`)',
    '',
    '## Geosite',
    '',
]
lines.extend(f'- `{n}`' for n in geosite_names)
lines.extend(['', '## GeoIP', ''])
lines.extend(f'- `{n}`' for n in geoip_names)
lines.extend(['', '## Egern', ''])
lines.extend(f'- `{n}`' for n in egern_names)
(root / 'RULES.md').write_text('\n'.join(lines) + '\n')
PY

LC_ALL=C find egern honk mihomo sing-box surge -type f | sort | xargs sha256sum > SHA256SUMS
