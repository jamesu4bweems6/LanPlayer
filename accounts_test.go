package main

import (
	"bytes"
	"database/sql"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestV02Upgrade(t *testing.T) {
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
	raw := strings.Repeat("a", 43)
	st, _ := os.Stat(filepath.Join(root, "family.mp4"))
	if _, err = db.Exec("INSERT INTO libraries(name,kind,root) VALUES('家庭录像','video',?)", root); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec("INSERT INTO videos(library,file,title,folder,size,modified,added) VALUES(1,'family.mp4','家庭','',8,?,?)", st.ModTime().UnixNano(), now()); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec("INSERT INTO history VALUES(1,50,200,12345,0)"); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec("INSERT INTO devices(name,token,expires) VALUES('旧设备',?,?)", tokenHash(raw), now()+60000); err != nil {
		t.Fatal(err)
	}
	db.Close()
	for i := 0; i < 2; i++ {
		s := openTestServer(t, data)
		waitScan(t, s)
		_, guest := clients(t, s)
		guest.cookie = &http.Cookie{Name: cookieName, Value: raw}
		h := decode[struct{ Continue []video }](t, guest.call(200, "GET", "/api/home", nil))
		if len(h.Continue) != 1 || h.Continue[0].Position != 50 {
			t.Fatal(h)
		}
		s.close()
	}
}

func pairDevice(t *testing.T, owner, c client, user int64) client {
	t.Helper()
	code := decode[struct{ Code string }](t, owner.call(200, "POST", "/api/admin/code", map[string]int64{"user": user}))
	c.cookie = c.call(204, "POST", "/api/pair", map[string]string{"name": "测试设备", "code": code.Code}).Result().Cookies()[0]
	return c
}
func TestUserIsolationAndLocks(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	owner, device := clients(t, s)
	pin := "548216"
	for i := 1; i <= 2; i++ {
		root := t.TempDir()
		if err := os.WriteFile(filepath.Join(root, fmt.Sprintf("片名%d.mp4", i)), []byte("fixture"), 0600); err != nil {
			t.Fatal(err)
		}
		l := library{Name: fmt.Sprintf("媒体库%d", i), Kind: "video", Root: root}
		if i == 1 {
			l.PIN = &pin
		}
		owner.call(200, "POST", "/api/admin/libraries", l)
		waitScan(t, s)
	}
	a := account{Name: "访客", Enabled: true, Libraries: []int64{1}}
	user := decode[account](t, owner.call(200, "POST", "/api/admin/users", a))
	visitor := pairDevice(t, owner, device, user.ID)
	second := pairDevice(t, owner, device, user.ID)
	list := decode[struct{ Libraries []library }](t, visitor.call(200, "GET", "/api/libraries", nil))
	if len(list.Libraries) != 1 || !list.Libraries[0].Locked || list.Libraries[0].Count != 0 || list.Libraries[0].Root != "" {
		t.Fatal(list)
	}
	for _, path := range []string{"", "/stream", "/cover", "/playback", "/subtitles/-1", "/preview?at=1", "/hls/index.m3u8?quality=copy"} {
		visitor.call(404, "GET", "/api/videos/1"+path, nil)
		visitor.call(404, "GET", "/api/videos/2"+path, nil)
	}
	visitor.call(404, "GET", "/api/videos/%32/stream", nil)
	visitor.call(404, "PUT", "/api/videos/1/favorite", nil)
	visitor.call(404, "POST", "/api/videos/2/progress", map[string]int{"position": 5, "duration": 30})
	visitor.call(403, "GET", "/api/videos?lib=1&folder=", nil)
	visitor.call(404, "GET", "/api/videos?lib=2&folder=", nil)
	visitor.call(403, "POST", "/api/libraries/1/unlock", map[string]string{"pin": "0000"})
	visitor.call(204, "POST", "/api/libraries/1/unlock", map[string]string{"pin": pin})
	visitor.call(200, "GET", "/api/videos/1/stream", nil)
	second.call(404, "GET", "/api/videos/1/stream", nil)
	visitor.call(403, "GET", "/api/videos/1/hls/index.m3u8?quality=360", nil)
	for _, path := range []string{"/api/home", "/api/videos?q=片名", "/api/videos?queue=tree", "/api/videos?filter=unwatched"} {
		b := visitor.call(200, "GET", path, nil).Body.String()
		if !strings.Contains(b, "片名1") || strings.Contains(b, "片名2") {
			t.Fatal(b)
		}
	}
	visitor.call(204, "PUT", "/api/videos/1/favorite", nil)
	visitor.call(204, "POST", "/api/videos/1/progress", map[string]int{"position": 5, "duration": 30})
	second.call(204, "POST", "/api/libraries/1/unlock", map[string]string{"pin": pin})
	for _, filter := range []string{"history", "favorites"} {
		for i, c := range []client{owner, visitor, second} {
			data := decode[struct{ Items []video }](t, c.call(200, "GET", "/api/videos?filter="+filter, nil))
			if (i == 0 && len(data.Items) != 0) || (i > 0 && (len(data.Items) != 1 || !data.Items[0].Favorite || data.Items[0].Position != 5)) {
				t.Fatal(i, filter, data)
			}
		}
	}
	visitor.call(204, "POST", "/api/videos/1/activity", map[string]any{"position": 7, "duration": 30, "mode": "原画"})
	d := s.live.snapshot(1)
	if !d.Online || d.Position != 7 || d.Title != "片名1" {
		t.Fatal(d)
	}
	visitor.call(204, "DELETE", "/api/libraries/1/unlock", nil)
	visitor.call(404, "GET", "/api/videos/1/stream", nil)
	second.call(204, "DELETE", "/api/videos/1/favorite", nil)
	a.Libraries = []int64{2}
	owner.call(200, "PUT", "/api/admin/users/2", a)
	second.call(404, "GET", "/api/videos/1/stream", nil)
	second.call(200, "GET", "/api/videos/2/stream", nil)
	a.Enabled = false
	owner.call(200, "PUT", "/api/admin/users/2", a)
	visitor.call(401, "GET", "/api/home", nil)
	owner.call(204, "DELETE", "/api/admin/users/2", nil)
	owner.call(400, "DELETE", "/api/admin/users/1", nil)
}

func TestPosterAndEdit(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	host, phone := clients(t, s)
	root := t.TempDir()
	img := image.NewRGBA(image.Rect(0, 0, 30, 40))
	img.Set(1, 2, color.White)
	var cover bytes.Buffer
	if err := png.Encode(&cover, img); err != nil {
		t.Fatal(err)
	}
	for file, data := range map[string][]byte{
		"a.mp4": []byte("fixture"), "a.nfo": []byte("<movie><title>本地名称</title><plot>介绍</plot><genre>旅行</genre><year>2025</year></movie>"), "a-poster.png": cover.Bytes(),
		"b.mp4": []byte("next"), "b.json": []byte(`{"title":"山海","genres":["纪录片","家庭"],"year":2022,"rating":9.1}`),
	} {
		if err := os.WriteFile(filepath.Join(root, file), data, 0600); err != nil {
			t.Fatal(err)
		}
	}
	host.call(200, "POST", "/api/admin/libraries", library{Name: "电影", Root: root, Kind: "movie"})
	waitScan(t, s)
	read := func() video { return decode[struct{ Item video }](t, host.call(200, "GET", "/api/videos/1", nil)).Item }
	v := read()
	if v.Title != "本地名称" || v.Year != "2025" || v.Genre != "旅行" || !v.HasPoster {
		t.Fatal(v)
	}
	if !bytes.HasPrefix(host.call(200, "GET", "/api/videos/1/cover", nil).Body.Bytes(), []byte{255, 216}) {
		t.Fatal("invalid poster")
	}
	search := decode[struct{ Items []video }](t, host.call(200, "GET", "/api/videos?q=纪录片", nil))
	if len(search.Items) != 1 || search.Items[0].Rating != "9.1" {
		t.Fatal(search)
	}
	phone.call(403, "PUT", "/api/admin/videos/1/metadata", description{Title: "不允许"})
	host.call(204, "PUT", "/api/admin/videos/1/metadata", description{Title: "手动名称"})
	host.call(204, "POST", "/api/admin/scan", nil)
	waitScan(t, s)
	if v = read(); !v.Manual || v.Title != "手动名称" {
		t.Fatal(v)
	}
	host.call(204, "DELETE", "/api/admin/videos/1/metadata", nil)
	waitScan(t, s)
	if v = read(); v.Manual || v.Title != "本地名称" {
		t.Fatal(v)
	}
	original, err := os.ReadFile(filepath.Join(root, "a-poster.png"))
	if err != nil || !bytes.Equal(original, cover.Bytes()) {
		t.Fatal("modified poster")
	}
}

func TestSettingsAndPINLimits(t *testing.T) {
	data := t.TempDir()
	s := openTestServer(t, data)
	host, _ := clients(t, s)
	host.call(400, "PUT", "/api/admin/config", preferences{Port: 8098, Enabled: true, Encoder: "auto", Parallel: 7})
	host.call(200, "PUT", "/api/admin/config", preferences{Port: 8098, Enabled: false, Encoder: "auto", Parallel: 3})
	s.close()
	s = openTestServer(t, data)
	defer s.close()
	if s.config.get().Parallel != 3 || s.config.get().Enabled {
		t.Fatal(s.config.get())
	}
	for i := 0; i < 6; i++ {
		if !s.live.pinAttempt(1, 1, false) {
			t.Fatal(i)
		}
	}
	if s.live.pinAttempt(1, 1, false) {
		t.Fatal("rate limiting")
	}
	s.live.seen(1, "127.0.0.1:2134")
	s.live.devices[1].Seen = time.Now().Add(-time.Minute).UnixMilli()
	if s.live.snapshot(1).Online {
		t.Fatal("stale device marked online")
	}
}
