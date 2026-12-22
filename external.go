package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
)

const maxExternalURLs = 10

type externalOrigin struct {
	raw      string
	scheme   string
	hostname string
	host     string
	port     string
	hasPort  bool
}

func validHostname(h string) bool {
	if h == "" || len(h) > 253 {
		return false
	}
	if strings.HasPrefix(h, ".") || strings.HasSuffix(h, ".") {
		return false
	}
	for _, label := range strings.Split(h, ".") {
		if len(label) == 0 || len(label) > 63 {
			return false
		}
		if label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for i := 0; i < len(label); i++ {
			c := label[i]
			if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') {
				return false
			}
		}
	}
	return true
}

func formatHostPort(hostname, port string) string {
	if port != "" {
		return net.JoinHostPort(hostname, port)
	}
	if strings.Contains(hostname, ":") {
		return "[" + hostname + "]"
	}
	return hostname
}

func parseExternalURL(raw string) (externalOrigin, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return externalOrigin{}, errors.New("外部网址不能为空")
	}
	if len(raw) > 255 || strings.ContainsAny(raw, " \t\r\n\x00") {
		return externalOrigin{}, fmt.Errorf("外部网址格式不正确：%s", raw)
	}
	u, err := url.Parse(raw)
	if err != nil {
		return externalOrigin{}, fmt.Errorf("外部网址格式不正确：%s", raw)
	}
	scheme := strings.ToLower(u.Scheme)
	if scheme != "http" && scheme != "https" {
		return externalOrigin{}, fmt.Errorf("外部网址需以 http:// 或 https:// 开头：%s", raw)
	}
	if u.User != nil {
		return externalOrigin{}, fmt.Errorf("外部网址不能包含用户名或密码：%s", raw)
	}
	if u.Opaque != "" || u.RawQuery != "" || u.Fragment != "" || (u.Path != "" && u.Path != "/") {
		return externalOrigin{}, fmt.Errorf("外部网址只能填写站点根地址，不能包含路径、参数或锚点：%s", raw)
	}
	if u.Host == "" || strings.HasSuffix(u.Host, ":") {
		return externalOrigin{}, fmt.Errorf("外部网址主机或端口格式不正确：%s", raw)
	}
	hostname := strings.ToLower(u.Hostname())
	if hostname == "" {
		return externalOrigin{}, fmt.Errorf("外部网址缺少主机名：%s", raw)
	}
	if ip, err := netip.ParseAddr(hostname); err == nil {
		ip = ip.Unmap()
		if ip.IsUnspecified() || ip.IsMulticast() {
			return externalOrigin{}, fmt.Errorf("外部网址主机地址无效：%s", raw)
		}
		hostname = ip.String()
	} else if !validHostname(hostname) {
		return externalOrigin{}, fmt.Errorf("外部网址主机名格式不正确：%s", raw)
	}
	defaultPort := "80"
	if scheme == "https" {
		defaultPort = "443"
	}
	port := u.Port()
	hasPort := false
	if port != "" {
		n, err := strconv.Atoi(port)
		if err != nil || n < 1 || n > 65535 || strconv.Itoa(n) != port {
			return externalOrigin{}, fmt.Errorf("外部网址端口无效：%s", raw)
		}
		if port == defaultPort {
			port = defaultPort
		} else {
			hasPort = true
		}
	} else {
		port = defaultPort
	}
	var host string
	if hasPort {
		host = formatHostPort(hostname, port)
	} else {
		host = formatHostPort(hostname, "")
	}
	return externalOrigin{
		raw:      scheme + "://" + host,
		scheme:   scheme,
		hostname: hostname,
		host:     host,
		port:     port,
		hasPort:  hasPort,
	}, nil
}

func parseExternalURLs(inputs []string) ([]externalOrigin, []string, error) {
	parsed := make([]externalOrigin, 0, len(inputs))
	normalized := make([]string, 0, len(inputs))
	seen := make(map[string]bool, len(inputs))
	for _, entry := range inputs {
		entry = strings.TrimSpace(entry)
		if entry == "" {
			continue
		}
		ext, err := parseExternalURL(entry)
		if err != nil {
			return nil, nil, err
		}
		if seen[ext.raw] {
			continue
		}
		if len(parsed) >= maxExternalURLs {
			return nil, nil, fmt.Errorf("最多可配置 %d 个外部访问网址", maxExternalURLs)
		}
		seen[ext.raw] = true
		parsed = append(parsed, ext)
		normalized = append(normalized, ext.raw)
	}
	return parsed, normalized, nil
}

func parseHostHeader(raw string) (hostname, port string, ok bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "", "", false
	}
	if h, p, err := net.SplitHostPort(raw); err == nil {
		if h == "" || p == "" {
			return "", "", false
		}
		hostname, port = strings.ToLower(h), p
	} else if strings.HasPrefix(raw, "[") && strings.HasSuffix(raw, "]") {
		hostname = strings.ToLower(raw[1 : len(raw)-1])
		if hostname == "" {
			return "", "", false
		}
	} else if strings.Contains(raw, ":") {
		return "", "", false
	} else {
		hostname = strings.ToLower(raw)
	}
	if ip, err := netip.ParseAddr(hostname); err == nil {
		hostname = ip.Unmap().String()
	}
	return hostname, port, true
}

func matchExternalHost(rawHost string, exts []externalOrigin, allowStrippedPort bool) []externalOrigin {
	hostname, port, ok := parseHostHeader(rawHost)
	if !ok {
		return nil
	}
	var matched []externalOrigin
	for _, ext := range exts {
		if hostname != ext.hostname {
			continue
		}
		if port == ext.port || (port == "" && (!ext.hasPort || allowStrippedPort)) {
			matched = append(matched, ext)
		}
	}
	return matched
}

func firstHeaderValue(v string) string {
	if i := strings.IndexByte(v, ','); i >= 0 {
		v = v[:i]
	}
	return strings.TrimSpace(v)
}

func hasProxyHeaders(r *http.Request) bool {
	for _, name := range []string{"X-Forwarded-For", "X-Forwarded-Host", "X-Forwarded-Proto", "X-Real-IP", "CF-Connecting-IP", "Forwarded"} {
		if r.Header.Get(name) != "" {
			return true
		}
	}
	return false
}

func parseForwardedAddr(raw string) (netip.Addr, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return netip.Addr{}, false
	}
	if ip, err := netip.ParseAddr(raw); err == nil {
		return ip.Unmap(), true
	}
	if ap, err := netip.ParseAddrPort(raw); err == nil {
		return ap.Addr().Unmap(), true
	}
	return netip.Addr{}, false
}

// Parse the rightmost non-private address in X-Forwarded-For so clients cannot
// spoof earlier hops to evade rate limiting behind a reverse proxy.
func extractForwardedIP(r *http.Request) string {
	if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
		parts := strings.Split(xff, ",")
		var fallback netip.Addr
		for i := len(parts) - 1; i >= 0; i-- {
			ip, ok := parseForwardedAddr(parts[i])
			if !ok {
				continue
			}
			if !fallback.IsValid() {
				fallback = ip
			}
			if !ip.IsLoopback() && !ip.IsPrivate() {
				return ip.String()
			}
		}
		if fallback.IsValid() {
			return fallback.String()
		}
	}
	for _, header := range []string{"X-Real-IP", "CF-Connecting-IP"} {
		if ip, ok := parseForwardedAddr(r.Header.Get(header)); ok {
			return ip.String()
		}
	}
	return ""
}

type requestAccess struct {
	allowed     bool
	host        bool
	external    bool
	https       bool
	localProxy  bool
	extEnabled  bool
	clientIP    string
	exts        []externalOrigin
	matchedExts []externalOrigin
}

type accessKey struct{}

func reqAccess(r *http.Request) requestAccess {
	if a, ok := r.Context().Value(accessKey{}).(requestAccess); ok {
		return a
	}
	return requestAccess{}
}

func (s *server) inspectRequest(r *http.Request) requestAccess {
	remote, err := netip.ParseAddrPort(r.RemoteAddr)
	if err != nil {
		return requestAccess{}
	}
	ip := remote.Addr().Unmap()
	localProxy := ip.IsLoopback() || ip.IsPrivate()
	proxied := hasProxyHeaders(r)
	lanHost, lanAllowed := s.network.access(r)
	if proxied {
		lanHost = false
	}
	extEnabled, exts := s.config.externalSnapshot()
	var matched []externalOrigin
	if extEnabled && len(exts) > 0 {
		matched = matchExternalHost(r.Host, exts, localProxy)
		if len(matched) == 0 && localProxy {
			if xfh := firstHeaderValue(r.Header.Get("X-Forwarded-Host")); xfh != "" {
				matched = matchExternalHost(xfh, exts, true)
			}
		}
	}
	acc := requestAccess{
		localProxy:  localProxy,
		extEnabled:  extEnabled,
		clientIP:    ip.String(),
		exts:        exts,
		matchedExts: matched,
	}
	if len(matched) > 0 {
		acc.allowed = true
		acc.external = true
	} else if lanAllowed {
		acc.allowed = true
		acc.host = lanHost
	} else {
		return acc
	}
	if extEnabled && localProxy && (acc.external || proxied) {
		if forwarded := extractForwardedIP(r); forwarded != "" {
			acc.clientIP = forwarded
		}
	}
	acc.https = r.TLS != nil
	if !acc.https && extEnabled {
		if localProxy && strings.EqualFold(firstHeaderValue(r.Header.Get("X-Forwarded-Proto")), "https") {
			acc.https = true
		} else if len(matched) > 0 {
			allHTTPS := true
			for _, ext := range matched {
				if ext.scheme != "https" {
					allHTTPS = false
					break
				}
			}
			acc.https = allHTTPS
		}
	}
	return acc
}

func (s *server) allowOrigin(r *http.Request, acc *requestAccess, origin string) bool {
	if acc.external {
		for _, ext := range acc.matchedExts {
			if strings.EqualFold(origin, ext.raw) {
				if ext.scheme == "https" {
					acc.https = true
				}
				return true
			}
		}
		return false
	}
	if strings.EqualFold(origin, "http://"+r.Host) {
		return true
	}
	// Support a local/LAN reverse proxy that forwards to the local Host without rewriting Host.
	if acc.extEnabled && acc.localProxy {
		for _, ext := range acc.exts {
			if strings.EqualFold(origin, ext.raw) {
				acc.host = false
				if ext.scheme == "https" {
					acc.https = true
				}
				return true
			}
		}
	}
	return false
}

func withAccess(r *http.Request, acc requestAccess) *http.Request {
	return r.WithContext(context.WithValue(r.Context(), accessKey{}, acc))
}

func listenTCP(port int, localOnly bool) (net.Listener, error) {
	p := strconv.Itoa(port)
	if localOnly {
		return net.Listen("tcp4", net.JoinHostPort("127.0.0.1", p))
	}
	if ln, err := net.Listen("tcp", ":"+p); err == nil {
		return ln, nil
	}
	return net.Listen("tcp4", net.JoinHostPort("0.0.0.0", p))
}
