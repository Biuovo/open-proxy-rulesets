package main

import (
	"bufio"
	"flag"
	"fmt"
	"net/netip"
	"os"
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

func buildGeosite(basePath, directListPath, addListPath, outPath string) error {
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
	return nil
}

func buildGeoip(basePath, cnIPPath, outPath string) error {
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
	return nil
}

func main() {
	baseGS := flag.String("base-geosite", "", "MetaCubeX geosite.dat")
	baseGI := flag.String("base-geoip", "", "MetaCubeX geoip.dat")
	directList := flag.String("cn-direct", "", "wwqgtxx direct.list")
	addList := flag.String("cn-additional", "", "cn-additional-list.txt")
	cnIP := flag.String("cn-ip", "", "nekolsd cn.txt")
	outGS := flag.String("out-geosite", "mihomo/geosite.dat", "output geosite.dat")
	outGI := flag.String("out-geoip", "mihomo/geoip.dat", "output geoip.dat")
	flag.Parse()

	if err := buildGeosite(*baseGS, *directList, *addList, *outGS); err != nil {
		panic(err)
	}
	if err := buildGeoip(*baseGI, *cnIP, *outGI); err != nil {
		panic(err)
	}
}
