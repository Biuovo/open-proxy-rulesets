package main

import (
	"bufio"
	"flag"
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/v2fly/v2ray-core/v5/app/router/routercommon"
	"go4.org/netipx"
	"google.golang.org/protobuf/proto"
)

func readNonEmptyLines(path string) ([]string, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var res []string
	sc := bufio.NewScanner(f)
	buf := make([]byte, 0, 1024*1024)
	sc.Buffer(buf, 16*1024*1024)
	for sc.Scan() {
		s := strings.TrimSpace(sc.Text())
		if s == "" || strings.HasPrefix(s, "#") || strings.HasPrefix(s, "//") || strings.HasPrefix(s, ";") {
			continue
		}
		res = append(res, s)
	}
	return res, sc.Err()
}

func validDomain(v string) bool {
	if v == "" || strings.ContainsAny(v, ":/ ,") || strings.HasPrefix(v, ".") || strings.HasSuffix(v, ".") || strings.Contains(v, "..") {
		return false
	}
	return true
}

func jsonStrs(arr []string) string {
	out := make([]string, len(arr))
	for i, s := range arr {
		s = strings.ReplaceAll(s, `\`, `\\`)
		s = strings.ReplaceAll(s, `"`, `\"`)
		out[i] = `"` + s + `"`
	}
	return strings.Join(out, ",")
}

func readSimpleDomainRules(paths ...string) ([]*routercommon.Domain, error) {
	roots, fulls := map[string]bool{}, map[string]bool{}
	for _, path := range paths {
		lines, err := readNonEmptyLines(path)
		if err != nil {
			return nil, err
		}
		for _, raw := range lines {
			s := strings.TrimSpace(raw)
			if s == "payload:" {
				continue
			}
			s = strings.TrimSpace(strings.TrimPrefix(s, "- "))
			s = strings.Trim(s, "\"'")
			s = strings.ToLower(strings.TrimSuffix(s, "."))
			isRoot := false
			if strings.HasPrefix(s, "+.") {
				s = strings.TrimPrefix(s, "+.")
				isRoot = true
			} else if strings.HasPrefix(s, ".") {
				s = strings.TrimPrefix(s, ".")
				isRoot = true
			}
			if !validDomain(s) {
				continue
			}
			if isRoot {
				roots[s] = true
			} else {
				fulls[s] = true
			}
		}
	}
	for s := range roots {
		delete(fulls, s)
	}
	rootNames := make([]string, 0, len(roots))
	for s := range roots {
		rootNames = append(rootNames, s)
	}
	sort.Strings(rootNames)
	fullNames := make([]string, 0, len(fulls))
	for s := range fulls {
		fullNames = append(fullNames, s)
	}
	sort.Strings(fullNames)
	out := make([]*routercommon.Domain, 0, len(rootNames)+len(fullNames))
	for _, s := range rootNames {
		out = append(out, &routercommon.Domain{Type: routercommon.Domain_RootDomain, Value: s})
	}
	for _, s := range fullNames {
		out = append(out, &routercommon.Domain{Type: routercommon.Domain_Full, Value: s})
	}
	return out, nil
}

func readCIDRRules(path string) ([]*routercommon.CIDR, error) {
	lines, err := readNonEmptyLines(path)
	if err != nil {
		return nil, err
	}
	var bldr netipx.IPSetBuilder
	for _, s := range lines {
		p, err := netip.ParsePrefix(s)
		if err != nil {
			continue
		}
		bldr.AddPrefix(p)
	}
	ipset, err := bldr.IPSet()
	if err != nil {
		return nil, err
	}
	prefixes := ipset.Prefixes()
	out := make([]*routercommon.CIDR, 0, len(prefixes))
	for _, p := range prefixes {
		out = append(out, &routercommon.CIDR{Ip: p.Addr().AsSlice(), Prefix: uint32(p.Bits())})
	}
	return out, nil
}

func mergeGeoSiteEntry(list *routercommon.GeoSiteList, entry *routercommon.GeoSite) {
	for i, existing := range list.Entry {
		if strings.EqualFold(existing.CountryCode, entry.CountryCode) {
			// Preserve attribute-bearing domains from the legacy base so old
			// references such as apple@cn and google@cn continue to work.
			for _, domain := range existing.Domain {
				if len(domain.Attribute) > 0 {
					entry.Domain = append(entry.Domain, domain)
				}
			}
			list.Entry[i] = entry
			return
		}
	}
	list.Entry = append(list.Entry, entry)
}

func mergeGeoIPEntry(list *routercommon.GeoIPList, entry *routercommon.GeoIP) {
	for i, existing := range list.Entry {
		if strings.EqualFold(existing.CountryCode, entry.CountryCode) {
			list.Entry[i] = entry
			return
		}
	}
	list.Entry = append(list.Entry, entry)
}

func buildQuixoticDat(metaDir, baseGS, baseGI, cnDirectPath, addListPath, proxyListPath, cnIPPath, outGS, outGI string) error {
	gsBytes, err := os.ReadFile(baseGS)
	if err != nil {
		return err
	}
	gsList := &routercommon.GeoSiteList{}
	if err := proto.Unmarshal(gsBytes, gsList); err != nil {
		return err
	}
	filteredSites := gsList.Entry[:0]
	for _, entry := range gsList.Entry {
		if commonGeosite[strings.ToLower(entry.CountryCode)] {
			filteredSites = append(filteredSites, entry)
		}
	}
	gsList.Entry = filteredSites
	domainFiles, err := filepath.Glob(filepath.Join(metaDir, "domain", "*.list"))
	if err != nil {
		return err
	}
	for _, path := range domainFiles {
		name := strings.TrimSuffix(filepath.Base(path), ".list")
		var domains []*routercommon.Domain
		switch name {
		case "cn":
			domains, err = readSimpleDomainRules(cnDirectPath, addListPath)
		case "proxy":
			domains, err = readSimpleDomainRules(proxyListPath)
		default:
			domains, err = readSimpleDomainRules(path)
		}
		if err != nil {
			return err
		}
		mergeGeoSiteEntry(gsList, &routercommon.GeoSite{CountryCode: strings.ToUpper(name), Domain: domains})
	}
	gsBytes, err = proto.Marshal(gsList)
	if err != nil {
		return err
	}
	if err := os.WriteFile(outGS, gsBytes, 0644); err != nil {
		return err
	}

	ipFiles, err := filepath.Glob(filepath.Join(metaDir, "ipcidr", "*.list"))
	if err != nil {
		return err
	}
	giBytes, err := os.ReadFile(baseGI)
	if err != nil {
		return err
	}
	giList := &routercommon.GeoIPList{}
	if err := proto.Unmarshal(giBytes, giList); err != nil {
		return err
	}
	filtered := giList.Entry[:0]
	for _, entry := range giList.Entry {
		name := strings.ToLower(entry.CountryCode)
		if name != "proxy" && commonGeoIP[name] {
			filtered = append(filtered, entry)
		}
	}
	giList.Entry = filtered
	for _, path := range ipFiles {
		name := strings.TrimSuffix(filepath.Base(path), ".list")
		if name == "proxy" {
			continue
		}
		cidrs, err := readCIDRRules(path)
		if name == "cn" {
			cidrs, err = readCIDRRules(cnIPPath)
		}
		if err != nil {
			return err
		}
		mergeGeoIPEntry(giList, &routercommon.GeoIP{CountryCode: strings.ToUpper(name), Cidr: cidrs})
	}
	giBytes, err = proto.Marshal(giList)
	if err != nil {
		return err
	}
	if err := os.WriteFile(outGI, giBytes, 0644); err != nil {
		return err
	}
	fmt.Printf("Built DAE-compatible DAT from QuixoticHeart: geosite=%d categories, geoip=%d categories\n", len(gsList.Entry), len(giList.Entry))
	return nil
}

var commonGeosite = map[string]bool{
	"ads": true, "category-ads-all": true, "category-media": true, "category-dev": true, "category-games-cn": true, "category-ai-!cn": true, "category-porn": true, "private": true,
	"alibaba": true, "tencent": true, "bytedance": true, "bilibili-cdn": true, "baidu": true, "jd": true, "huawei": true, "apple": true, "google": true, "youtube": true, "github": true, "onedrive": true, "microsoft": true, "telegram": true, "tiktok": true, "steam": true, "speedtest": true, "netflix": true, "disney": true, "spotify": true, "facebook": true, "instagram": true, "reddit": true, "discord": true, "whatsapp": true, "openai": true, "claude": true, "amazon": true, "cloudflare": true, "cn": true, "geolocation-!cn": true, "proxy": true, "apple@cn": true, "microsoft@cn": true, "steam@cn": true,
}
var commonGeoIP = map[string]bool{"cn": true, "telegram": true, "private": true, "us": true, "jp": true, "hh": true, "tw": true, "sg": true}

func exportGeositeCategory(domains []*routercommon.Domain, exportDir, name string) (bool, bool, bool) {
	if !commonGeosite[name] {
		return false, false, false
	}
	var domainText, surgeText []string
	var exact, suffix, kw, regex []string
	seenExact := map[string]bool{}
	seenSuffix := map[string]bool{}
	seenKw := map[string]bool{}
	seenRegex := map[string]bool{}

	for _, d := range domains {
		v := d.Value
		switch d.Type {
		case routercommon.Domain_RootDomain:
			v = strings.ToLower(v)
			if !seenSuffix[v] {
				seenSuffix[v] = true
				suffix = append(suffix, v)
				domainText = append(domainText, "."+v)
				surgeText = append(surgeText, "DOMAIN-SUFFIX,"+v)
			}
		case routercommon.Domain_Full:
			v = strings.ToLower(v)
			if !seenExact[v] {
				seenExact[v] = true
				exact = append(exact, v)
				domainText = append(domainText, v)
				surgeText = append(surgeText, "DOMAIN,"+v)
			}
		case routercommon.Domain_Plain:
			if !seenKw[v] {
				seenKw[v] = true
				kw = append(kw, v)
				surgeText = append(surgeText, "DOMAIN-KEYWORD,"+v)
			}
		case routercommon.Domain_Regex:
			if !seenRegex[v] {
				seenRegex[v] = true
				regex = append(regex, v)
			}
		}
	}

	sort.Strings(domainText)
	sort.Strings(surgeText)
	sort.Strings(exact)
	sort.Strings(suffix)
	sort.Strings(kw)
	sort.Strings(regex)

	wroteMH := false
	wroteSB := false
	wroteSurge := false

	// Mihomo MRS accepts exact/suffix rules only; regex and keyword remain in sing-box/Surge.
	if len(domainText) > 0 {
		if err := os.WriteFile(filepath.Join(exportDir, "mihomo_txt", "geosite", name+".txt"), []byte(strings.Join(domainText, "\n")+"\n"), 0644); err != nil {
			panic(err)
		}
		wroteMH = true
	}
	if len(surgeText) > 0 {
		if err := os.WriteFile(filepath.Join(exportDir, "surge", "geosite", name+".list"), []byte(strings.Join(surgeText, "\n")+"\n"), 0644); err != nil {
			panic(err)
		}
		wroteSurge = true
	}

	var parts []string
	if len(exact) > 0 {
		parts = append(parts, fmt.Sprintf(`"domain":[%s]`, jsonStrs(exact)))
	}
	if len(suffix) > 0 {
		parts = append(parts, fmt.Sprintf(`"domain_suffix":[%s]`, jsonStrs(suffix)))
	}
	if len(kw) > 0 {
		parts = append(parts, fmt.Sprintf(`"domain_keyword":[%s]`, jsonStrs(kw)))
	}
	if len(regex) > 0 {
		parts = append(parts, fmt.Sprintf(`"domain_regex":[%s]`, jsonStrs(regex)))
	}
	if len(parts) > 0 {
		js := fmt.Sprintf(`{"version":1,"rules":[{%s}]}`, strings.Join(parts, ","))
		if err := os.WriteFile(filepath.Join(exportDir, "singbox_json", "geosite", name+".json"), []byte(js), 0644); err != nil {
			panic(err)
		}
		wroteSB = true
	}
	return wroteMH, wroteSB, wroteSurge
}

func buildGeosite(basePath, directListPath, addListPath, proxyListPath, outPath, exportDir string) error {
	gsBytes, err := os.ReadFile(basePath)
	if err != nil {
		return err
	}
	var gsList routercommon.GeoSiteList
	if err := proto.Unmarshal(gsBytes, &gsList); err != nil {
		return err
	}

	rootSet := map[string]bool{}
	fullSet := map[string]bool{}

	directLines, err := readNonEmptyLines(directListPath)
	if err != nil {
		return err
	}
	for _, s := range directLines {
		s = strings.ToLower(strings.TrimSuffix(s, "."))
		if strings.HasPrefix(s, "+.") {
			v := strings.TrimPrefix(s, "+.")
			if validDomain(v) {
				rootSet[v] = true
			}
		} else if strings.HasPrefix(s, ".") {
			v := strings.TrimPrefix(s, ".")
			if validDomain(v) {
				rootSet[v] = true
			}
		} else {
			if validDomain(s) {
				fullSet[s] = true
			}
		}
	}

	addLines, err := readNonEmptyLines(addListPath)
	if err != nil {
		return err
	}
	for _, s := range addLines {
		if s == "payload:" {
			continue
		}
		if strings.HasPrefix(s, "- ") {
			s = strings.TrimSpace(strings.TrimPrefix(s, "- "))
			s = strings.Trim(s, "'\"")
		}
		s = strings.ToLower(strings.TrimSuffix(s, "."))
		if strings.HasPrefix(s, "+.") {
			s = strings.TrimPrefix(s, "+.")
		} else if strings.HasPrefix(s, ".") {
			s = strings.TrimPrefix(s, ".")
		}
		if validDomain(s) {
			rootSet[s] = true
		}
	}

	for k := range rootSet {
		delete(fullSet, k)
	}

	roots := make([]string, 0, len(rootSet))
	for k := range rootSet {
		roots = append(roots, k)
	}
	sort.Strings(roots)

	fulls := make([]string, 0, len(fullSet))
	for k := range fullSet {
		fulls = append(fulls, k)
	}
	sort.Strings(fulls)

	cnDomains := make([]*routercommon.Domain, 0, len(roots)+len(fulls))
	for _, v := range roots {
		cnDomains = append(cnDomains, &routercommon.Domain{
			Type:  routercommon.Domain_RootDomain,
			Value: v,
		})
	}
	for _, v := range fulls {
		cnDomains = append(cnDomains, &routercommon.Domain{
			Type:  routercommon.Domain_Full,
			Value: v,
		})
	}

	// Keep wwqgtxx proxy as its own geosite category in Honk's full DAT.
	proxyLines, err := readNonEmptyLines(proxyListPath)
	if err != nil {
		return fmt.Errorf("read proxy rule source: %w", err)
	}
	proxyFull, proxySuffix := map[string]bool{}, map[string]bool{}
	for _, line := range proxyLines {
		line = strings.ToLower(strings.TrimSpace(line))
		if strings.HasPrefix(line, "+.") {
			v := strings.TrimPrefix(line, "+.")
			if validDomain(v) {
				proxySuffix[v] = true
			}
		} else if strings.HasPrefix(line, ".") {
			v := strings.TrimPrefix(line, ".")
			if validDomain(v) {
				proxySuffix[v] = true
			}
		} else if validDomain(line) {
			proxyFull[line] = true
		}
	}
	for k := range proxySuffix {
		delete(proxyFull, k)
	}
	proxyRoots, proxyExact := make([]string, 0, len(proxySuffix)), make([]string, 0, len(proxyFull))
	for k := range proxySuffix {
		proxyRoots = append(proxyRoots, k)
	}
	for k := range proxyFull {
		proxyExact = append(proxyExact, k)
	}
	sort.Strings(proxyRoots)
	sort.Strings(proxyExact)
	proxyDomains := make([]*routercommon.Domain, 0, len(proxyRoots)+len(proxyExact))
	for _, v := range proxyRoots {
		proxyDomains = append(proxyDomains, &routercommon.Domain{Type: routercommon.Domain_RootDomain, Value: v})
	}
	for _, v := range proxyExact {
		proxyDomains = append(proxyDomains, &routercommon.Domain{Type: routercommon.Domain_Full, Value: v})
	}
	if len(proxyDomains) == 0 {
		return fmt.Errorf("proxy rule source contains no domains")
	}
	proxyReplaced := false
	for _, entry := range gsList.Entry {
		if strings.EqualFold(entry.CountryCode, "proxy") {
			entry.Domain = proxyDomains
			proxyReplaced = true
			break
		}
	}
	if !proxyReplaced {
		gsList.Entry = append(gsList.Entry, &routercommon.GeoSite{CountryCode: "PROXY", Domain: proxyDomains})
	}
	fmt.Printf("Built geosite:proxy: %d domains\n", len(proxyDomains))

	replaced := false
	for _, e := range gsList.Entry {
		if strings.EqualFold(e.CountryCode, "cn") {
			e.Domain = cnDomains
			replaced = true
			break
		}
	}
	if !replaced {
		gsList.Entry = append(gsList.Entry, &routercommon.GeoSite{
			CountryCode: "CN",
			Domain:      cnDomains,
		})
	}

	outBytes, err := proto.Marshal(&gsList)
	if err != nil {
		return err
	}
	if err := os.WriteFile(outPath, outBytes, 0644); err != nil {
		return err
	}
	fmt.Printf("Built geosite.dat: %d entries, CN=%d domains (root=%d, full=%d)\n", len(gsList.Entry), len(cnDomains), len(roots), len(fulls))

	if exportDir != "" {
		mhCount, sbCount, surgeCount := 0, 0, 0
		for _, e := range gsList.Entry {
			name := strings.ToLower(e.CountryCode)
			m, s, u := exportGeositeCategory(e.Domain, exportDir, name)
			if m {
				mhCount++
			}
			if s {
				sbCount++
			}
			if u {
				surgeCount++
			}
			byAttr := map[string][]*routercommon.Domain{}
			for _, d := range e.Domain {
				for _, a := range d.Attribute {
					k := strings.ToLower(a.Key)
					byAttr[k] = append(byAttr[k], d)
				}
			}
			for k, doms := range byAttr {
				m, s, u := exportGeositeCategory(doms, exportDir, name+"@"+k)
				if m {
					mhCount++
				}
				if s {
					sbCount++
				}
				if u {
					surgeCount++
				}
			}
		}
		fmt.Printf("Exported geosite rules: mihomo_txt=%d, singbox_json=%d, surge=%d\n", mhCount, sbCount, surgeCount)
	}
	return nil
}

func buildGeoip(basePath, cnIPPath, outPath, exportDir string) error {
	giBytes, err := os.ReadFile(basePath)
	if err != nil {
		return err
	}
	var giList routercommon.GeoIPList
	if err := proto.Unmarshal(giBytes, &giList); err != nil {
		return err
	}

	lines, err := readNonEmptyLines(cnIPPath)
	if err != nil {
		return err
	}
	var bldr netipx.IPSetBuilder
	for _, s := range lines {
		p, err := netip.ParsePrefix(s)
		if err != nil {
			continue
		}
		bldr.AddPrefix(p)
	}
	ipset, err := bldr.IPSet()
	if err != nil {
		return err
	}
	prefixes := ipset.Prefixes()
	cnCidrs := make([]*routercommon.CIDR, 0, len(prefixes))
	for _, p := range prefixes {
		cnCidrs = append(cnCidrs, &routercommon.CIDR{
			Ip:     p.Addr().AsSlice(),
			Prefix: uint32(p.Bits()),
		})
	}

	replaced := false
	for _, e := range giList.Entry {
		if strings.EqualFold(e.CountryCode, "cn") {
			e.Cidr = cnCidrs
			replaced = true
			break
		}
	}
	if !replaced {
		giList.Entry = append(giList.Entry, &routercommon.GeoIP{
			CountryCode: "CN",
			Cidr:        cnCidrs,
		})
	}

	outBytes, err := proto.Marshal(&giList)
	if err != nil {
		return err
	}
	if err := os.WriteFile(outPath, outBytes, 0644); err != nil {
		return err
	}
	fmt.Printf("Built geoip.dat: %d entries, CN=%d cidrs\n", len(giList.Entry), len(cnCidrs))

	if exportDir != "" {
		giCount := 0
		for _, e := range giList.Entry {
			name := strings.ToLower(e.CountryCode)
			if !commonGeoIP[name] {
				continue
			}
			var cidrs, surge []string
			for _, c := range e.Cidr {
				addr, ok := netip.AddrFromSlice(c.Ip)
				if !ok {
					continue
				}
				s := netip.PrefixFrom(addr, int(c.Prefix)).String()
				cidrs = append(cidrs, s)
				if addr.Is6() {
					surge = append(surge, "IP-CIDR6,"+s+",no-resolve")
				} else {
					surge = append(surge, "IP-CIDR,"+s+",no-resolve")
				}
			}
			if len(cidrs) == 0 {
				continue
			}
			giCount++
			if err := os.WriteFile(filepath.Join(exportDir, "mihomo_txt", "geoip", name+".txt"), []byte(strings.Join(cidrs, "\n")+"\n"), 0644); err != nil {
				return err
			}
			if err := os.WriteFile(filepath.Join(exportDir, "surge", "geoip", name+".list"), []byte(strings.Join(surge, "\n")+"\n"), 0644); err != nil {
				return err
			}
			js := fmt.Sprintf(`{"version":1,"rules":[{"ip_cidr":[%s]}]}`, jsonStrs(cidrs))
			if err := os.WriteFile(filepath.Join(exportDir, "singbox_json", "geoip", name+".json"), []byte(js), 0644); err != nil {
				return err
			}
		}
		fmt.Printf("Exported geoip rules: %d categories\n", giCount)
	}
	return nil
}

func main() {
	baseGS := flag.String("base-geosite", "", "MetaCubeX geosite.dat")
	baseGI := flag.String("base-geoip", "", "MetaCubeX geoip.dat")
	directList := flag.String("cn-direct", "", "wwqgtxx direct.list")
	proxyList := flag.String("proxy-list", "", "wwqgtxx proxy.list")
	addList := flag.String("cn-additional", "", "cn-additional-list.txt")
	cnIP := flag.String("cn-ip", "", "nekolsd cn.txt")
	quixoticMeta := flag.String("quixotic-meta", "", "QuixoticHeart meta directory")
	outGS := flag.String("out-geosite", "honk/geosite.dat", "output geosite.dat")
	outGI := flag.String("out-geoip", "honk/geoip.dat", "output geoip.dat")
	exportDir := flag.String("export-dir", "", "optional directory to export per-category mihomo/singbox/surge sources")
	flag.Parse()

	if *exportDir != "" {
		for _, sub := range []string{
			"mihomo_txt/geosite", "mihomo_txt/geoip",
			"singbox_json/geosite", "singbox_json/geoip",
			"surge/geosite", "surge/geoip",
		} {
			if err := os.MkdirAll(filepath.Join(*exportDir, sub), 0755); err != nil {
				panic(err)
			}
		}
	}

	if err := buildGeosite(*baseGS, *directList, *addList, *proxyList, *outGS, *exportDir); err != nil {
		panic(err)
	}
	if err := buildGeoip(*baseGI, *cnIP, *outGI, *exportDir); err != nil {
		panic(err)
	}

	if *quixoticMeta != "" {
		if err := buildQuixoticDat(*quixoticMeta, *baseGS, *baseGI, *directList, *addList, *proxyList, *cnIP, *outGS, *outGI); err != nil {
			panic(err)
		}
	}
}
