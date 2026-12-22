package main

import (
	"database/sql"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestParseExternalURLs(t *testing.T) {
	parsed, normalized, err := parseExternalURLs([]string{
		" https://Video.Example.COM/ ",
		"https://video.example.com:443",
		"http://home.ddns.net:80",
		"http://home.ddns.net:18098/",
		"http://[2001:db8::1]:8098",
		"https://[2001:db8::1]:443/",
		"http://my-pc:8098",
		"",
	})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{
		"https://video.example.com",
		"http://home.ddns.net",
		"http://home.ddns.net:18098",
		"http://[2001:db8::1]:8098",
		"https://[2001:db8::1]",
		"http://my-pc:8098",
	}
	if len(normalized) != len(want) || len(parsed) != len(want) {
		t.Fatalf("got %v, want %v", normalized, want)
	}
	for i := range want {
		if normalized[i] != want[i] {
			t.Fatalf("index %d: got %q, want %q", i, normalized[i], want[i])
		}
	}

	invalid := []string{
		"video.example.com",
		"ftp://video.example.com",
		"https://video.example.com/sub",
		"https://video.example.com/?a=1",
		"https://video.example.com/#home",
		"https://user:pass@video.example.com",
		"https://*.example.com",
		"https://example.com:",
		"https://example.com:0",
		"https://example.com:70000",
		"https://0.0.0.0:8098",
		"https://[::]:8098",
		"https://bad host.example.com",
	}
	for _, raw := range invalid {
		if _, err := parseExternalURL(raw); err == nil {
			t.Fatalf("expected error for %q", raw)
		}
	}

	tooMany := make([]string, maxExternalURLs+1)
	for i := range tooMany {
		tooMany[i] = fmt.Sprintf("https://host%d.example.com", i)
	}
	if _, _, err := parseExternalURLs(tooMany); err == nil {
		t.Fatal("expected error when exceeding maxExternalURLs")
	}
}

func TestExternalAccessConfigAndGuard(t *testing.T) {
	data := t.TempDir()
	s := openTestServer(t, data)
	defer func() { s.close() }()
	admin, _ := registeredClients(t, s)

	// Cannot enable without at least one URL, and invalid URLs are rejected.
	admin.call(400, "PUT", "/api/admin/config", map[string]any{
		"externalEnabled": true,
		"externalUrls":    []string{},
	})
	admin.call(400, "PUT", "/api/admin/config", map[string]any{
		"externalEnabled": true,
		"externalUrls":    []string{"https://video.example.com/path"},
	})

	// Saving URLs while disabled keeps them normalized, but still rejects external access.
	saved := decode[preferences](t, admin.call(200, "PUT", "/api/admin/config", map[string]any{
		"externalEnabled": false,
		"externalUrls": []string{
			"https://Video.Example.COM/",
			"https://proxy.example.com:8443/",
			"http://home.ddns.net:18098",
			"http://[2001:db8::1]:8098",
		},
	}))
	if saved.ExternalEnabled || len(saved.ExternalURLs) != 4 || saved.ExternalURLs[0] != "https://video.example.com" {
		t.Fatalf("unexpected saved config: %+v", saved)
	}
	extHTTPS := client{t: t, handler: admin.handler, host: "video.example.com", addr: "127.0.0.1:51000"}
	extHTTPS.call(403, "GET", "/api/session", nil)
	links := decode[[]map[string]string](t, admin.call(200, "GET", "/api/admin/links", nil))
	for _, item := range links {
		if item["kind"] == "external" {
			t.Fatalf("external links should not be returned when disabled: %+v", links)
		}
	}

	// Enable external access — takes effect immediately without restart.
	saved = decode[preferences](t, admin.call(200, "PUT", "/api/admin/config", map[string]any{
		"externalEnabled": true,
	}))
	if !saved.ExternalEnabled || len(saved.ExternalURLs) != 4 {
		t.Fatalf("expected enabled config with preserved URLs: %+v", saved)
	}

	// Partial updates to other settings preserve external configuration.
	saved = decode[preferences](t, admin.call(200, "PUT", "/api/admin/config", map[string]any{
		"loginRequired": false,
	}))
	if !saved.ExternalEnabled || len(saved.ExternalURLs) != 4 || saved.LoginRequired {
		t.Fatalf("partial config update clobbered external config: %+v", saved)
	}
	admin.call(200, "PUT", "/api/admin/config", map[string]any{"loginRequired": true})

	// /api/admin/links now includes LAN links first and external links with kind=external.
	links = decode[[]map[string]string](t, admin.call(200, "GET", "/api/admin/links", nil))
	if len(links) != 5 || links[0]["kind"] != "lan" || links[1]["kind"] != "external" || links[1]["url"] != "https://video.example.com" {
		t.Fatalf("unexpected links: %+v", links)
	}

	// HTTPS reverse proxy request: allowed with matching https Origin, Secure cookie, and rightmost public XFF IP.
	extHTTPS.call(200, "GET", "/", nil)
	extHTTPS.call(403, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "http://video.example.com")
	extHTTPS.call(403, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "https://evil.example")
	loginRes := extHTTPS.call(204, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "https://video.example.com",
		"X-Forwarded-Proto", "https",
		"X-Forwarded-For", "1.1.1.1, 203.0.113.42")
	cookies := loginRes.Result().Cookies()
	if len(cookies) != 1 || !cookies[0].Secure || !cookies[0].HttpOnly {
		t.Fatalf("expected Secure HttpOnly cookie over HTTPS external URL: %+v", cookies)
	}
	extHTTPS.cookie = cookies[0]
	sessInfo := decode[struct {
		Host          bool
		Authenticated bool
	}](t, extHTTPS.call(200, "GET", "/api/session", nil, "X-Forwarded-For", "1.1.1.1, 203.0.113.42"))
	if sessInfo.Host || !sessInfo.Authenticated {
		t.Fatalf("unexpected external session info: %+v", sessInfo)
	}
	sessions := decode[[]device](t, extHTTPS.call(200, "GET", "/api/admin/sessions", nil, "X-Forwarded-For", "1.1.1.1, 203.0.113.42"))
	if sessions[0].Presence.IP != "203.0.113.42" {
		t.Fatalf("expected real client IP 203.0.113.42, got %+v", sessions[0].Presence)
	}
	logoutRes := extHTTPS.call(204, "POST", "/api/logout", nil, "Origin", "https://video.example.com", "X-Forwarded-Proto", "https")
	if outCookies := logoutRes.Result().Cookies(); len(outCookies) != 1 || !outCookies[0].Secure {
		t.Fatalf("expected Secure flag on logout cookie over HTTPS: %+v", outCookies)
	}

	// Unconfigured external Host is still rejected.
	otherHost := client{t: t, handler: admin.handler, host: "other.example.com", addr: "127.0.0.1:51001"}
	otherHost.call(403, "GET", "/api/session", nil)

	// Nginx $host stripping port on non-standard port: allowed via local proxy, rejected from public peer.
	strippedLocal := client{t: t, handler: admin.handler, host: "proxy.example.com", addr: "127.0.0.1:51002"}
	strippedLocal.call(200, "GET", "/api/session", nil, "Origin", "https://proxy.example.com:8443", "X-Forwarded-Proto", "https")
	strippedPublic := client{t: t, handler: admin.handler, host: "proxy.example.com", addr: "198.51.100.12:51002"}
	strippedPublic.call(403, "GET", "/api/session", nil)

	// X-Forwarded-Host: trusted from local proxy, ignored from public peer.
	xfhLocal := client{t: t, handler: admin.handler, host: "lanplayer.internal:8098", addr: "127.0.0.1:51003"}
	xfhLocal.call(200, "GET", "/api/session", nil, "X-Forwarded-Host", "video.example.com", "Origin", "https://video.example.com")
	xfhPublic := client{t: t, handler: admin.handler, host: "lanplayer.internal:8098", addr: "198.51.100.12:51003"}
	xfhPublic.call(403, "GET", "/api/session", nil, "X-Forwarded-Host", "video.example.com")

	// Default Nginx proxy without rewriting Host (Host stays 127.0.0.1:8098, Origin is configured external HTTPS URL).
	defaultNginx := client{t: t, handler: admin.handler, host: "127.0.0.1:8098", addr: "127.0.0.1:51004"}
	nginxLogin := defaultNginx.call(204, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "https://video.example.com")
	if c := nginxLogin.Result().Cookies(); len(c) != 1 || !c[0].Secure {
		t.Fatalf("expected Secure cookie when Origin is configured HTTPS URL: %+v", c)
	}
	defaultNginx.call(403, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "https://unrelated.example")

	// Direct DDNS / port-forwarding over HTTP from a public client IP: allowed, non-Secure cookie, ignores spoofed XFF.
	ddns := client{t: t, handler: admin.handler, host: "home.ddns.net:18098", addr: "198.51.100.20:43210"}
	ddnsLogin := ddns.call(204, "POST", "/api/login", credentials{Username: "owner", Password: testPassword},
		"Origin", "http://home.ddns.net:18098",
		"X-Forwarded-For", "8.8.8.8")
	ddnsCookies := ddnsLogin.Result().Cookies()
	if len(ddnsCookies) != 1 || ddnsCookies[0].Secure {
		t.Fatalf("expected non-Secure cookie over HTTP DDNS: %+v", ddnsCookies)
	}
	ddns.cookie = ddnsCookies[0]
	ddnsSessions := decode[[]device](t, ddns.call(200, "GET", "/api/admin/sessions", nil, "X-Forwarded-For", "8.8.8.8"))
	if ddnsSessions[0].Presence.IP != "198.51.100.20" {
		t.Fatalf("public peer must not spoof X-Forwarded-For, got %+v", ddnsSessions[0].Presence)
	}

	// IPv6 literal external URL from public IPv6 client.
	ipv6Req := httptest.NewRequest("GET", "http://[2001:db8::1]:8098/api/session", nil)
	ipv6Req.RemoteAddr = "[2001:db8::99]:54321"
	ipv6Req.Header.Set("Origin", "http://[2001:db8::1]:8098")
	ipv6Out := httptest.NewRecorder()
	admin.handler.ServeHTTP(ipv6Out, ipv6Req)
	if ipv6Out.Code != 200 {
		t.Fatalf("expected 200 for IPv6 external URL, got %d %s", ipv6Out.Code, ipv6Out.Body.String())
	}

	// Persistence across server restart.
	s.close()
	s = openTestServer(t, data)
	reloaded := s.config.get()
	if !reloaded.ExternalEnabled || len(reloaded.ExternalURLs) != 4 || reloaded.ExternalURLs[0] != "https://video.example.com" {
		t.Fatalf("external config did not persist: %+v", reloaded)
	}
	extHTTPS.handler = s.handler()
	extHTTPS.cookie = nil
	extHTTPS.call(200, "GET", "/api/session", nil)
}

func TestExternalProxyCannotClaimLocalSetup(t *testing.T) {
	root := t.TempDir()
	data := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "family.mp4"), []byte("original"), 0600); err != nil {
		t.Fatal(err)
	}
	db, err := sql.Open("sqlite", filepath.Join(data, "lanplayer.db"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(schema); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec("INSERT INTO libraries(name,kind,root) VALUES('家庭录像','video',?)", root); err != nil {
		t.Fatal(err)
	}
	db.Close()

	s := openTestServer(t, data)
	defer s.close()
	host, _ := clients(t, s)

	// A request arriving on 127.0.0.1 with proxy headers must not be treated as direct local host.
	sess := decode[struct {
		Host       bool
		LocalSetup bool
	}](t, host.call(200, "GET", "/api/session", nil, "X-Forwarded-For", "203.0.113.5"))
	if sess.Host || !sess.LocalSetup {
		t.Fatalf("proxied loopback request must not have host=true: %+v", sess)
	}
	host.call(403, "POST", "/api/register", credentials{Username: "owner", Password: testPassword},
		"X-Forwarded-For", "203.0.113.5")

	// Direct local host without proxy headers can still claim the upgraded profile.
	host.signIn("register", "owner", testPassword)
}

func TestExternalRateLimitIgnoresSpoofedXFF(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	admin, _ := registeredClients(t, s)
	admin.call(200, "PUT", "/api/admin/config", map[string]any{
		"externalEnabled": true,
		"externalUrls":    []string{"https://video.example.com"},
	})
	ext := client{t: t, handler: admin.handler, host: "video.example.com", addr: "127.0.0.1:52000"}
	for i := 0; i < 15; i++ {
		spoofed := fmt.Sprintf("198.51.100.%d, 203.0.113.77", i+1)
		ext.call(401, "POST", "/api/login", credentials{Username: "owner", Password: "wrong-password-123"},
			"Origin", "https://video.example.com",
			"X-Forwarded-For", spoofed)
	}
	ext.call(429, "POST", "/api/login", credentials{Username: "owner", Password: "wrong-password-123"},
		"Origin", "https://video.example.com",
		"X-Forwarded-For", "198.51.100.99, 203.0.113.77")

	// Different real client IP behind the same reverse proxy is not blocked.
	ext.call(401, "POST", "/api/login", credentials{Username: "owner", Password: "wrong-password-123"},
		"Origin", "https://video.example.com",
		"X-Forwarded-For", "203.0.113.88")
}

func TestLoopbackIPv6Access(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	r := httptest.NewRequest(http.MethodGet, "http://[::1]:8098/api/session", nil)
	r.RemoteAddr = "[::1]:54321"
	out := httptest.NewRecorder()
	s.handler().ServeHTTP(out, r)
	if out.Code != 200 {
		t.Fatalf("expected 200 for IPv6 loopback, got %d %s", out.Code, out.Body.String())
	}
}
