package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestHVC1Stream(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	if s.tools.mask() != 3 {
		t.Skip("media tools unavailable")
	}
	host, guest := registeredClients(t, s)
	root := t.TempDir()
	file := filepath.Join(root, "Main 10.mp4")
	out, err := exec.Command(s.tools.ffmpeg, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=60",
		"-f", "lavfi", "-i", "sine=frequency=440", "-t", "1", "-c:v", "libx265", "-preset", "ultrafast",
		"-x265-params", "pools=1:log-level=error:repeat-headers=1", "-pix_fmt", "yuv420p10le", "-tag:v", "hev1",
		"-c:a", "aac", "-movflags", "+faststart", file).CombinedOutput()
	if err != nil {
		if bytes.Contains(out, []byte("Unknown encoder")) {
			t.Skip("test video needs libx265")
		}
		t.Fatal(err, string(out))
	}
	original, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	host.call(200, "POST", "/api/admin/libraries", library{Name: "HEVC", Kind: "video", Root: root})
	waitScan(t, s)
	const path = "/api/videos/1/hvc1.mp4"
	guest.call(401, "GET", path, nil)
	head := host.call(200, "HEAD", path, nil)
	if head.Header().Get("Content-Type") != "video/mp4" || head.Header().Get("Content-Length") != fmt.Sprint(len(original)) || head.Body.Len() != 0 {
		t.Fatal(head.Header())
	}
	body := host.call(200, "GET", path, nil).Body.Bytes()
	entry, config, media := bytes.Index(original, []byte("hev1")), bytes.Index(original, []byte("hvcC")), bytes.Index(original, []byte("mdat"))
	if entry < 0 || config <= entry || media <= config || len(body) != len(original) || string(body[entry:entry+4]) != "hvc1" ||
		!bytes.Equal(original[media:], body[media:]) {
		t.Fatal("expected a patched sample description and byte-identical media")
	}
	probe := exec.Command(s.tools.probe, "-v", "error", "-i", "pipe:0", "-count_frames",
		"-show_entries", "stream=codec_name,codec_tag_string,pix_fmt,nb_read_frames", "-of", "csv=p=0")
	probe.Stdin = bytes.NewReader(body)
	out, err = probe.CombinedOutput()
	if err != nil || !strings.Contains(string(out), "hevc,hvc1,yuv420p10le,60") || !strings.Contains(string(out), "aac,mp4a") {
		t.Fatalf("invalid HEVC view: %v %s", err, out)
	}
	for _, span := range [][2]int{{0, 1}, {entry - 1, entry + 1}, {entry + 2, entry + 3}, {config + 27, config + 27}, {media + 40, media + 120}, {len(body) - 12, len(body) - 1}} {
		from, to := span[0], span[1]
		res := host.call(206, "GET", path, nil, "Range", fmt.Sprintf("bytes=%d-%d", from, to))
		if res.Header().Get("Content-Range") != fmt.Sprintf("bytes %d-%d/%d", from, to, len(body)) || !bytes.Equal(res.Body.Bytes(), body[from:to+1]) {
			t.Fatalf("range %v inconsistent with full GET", span)
		}
	}
	if !bytes.Equal(host.call(200, "GET", "/api/videos/1/stream", nil).Body.Bytes(), original) {
		t.Fatal("raw source changed")
	}
	host.call(200, "PUT", "/api/admin/config", map[string]bool{"enabled": false})
	host.call(403, "GET", path, nil)
}

func TestHVC1Boxes(t *testing.T) {
	box := func(name string, content []byte) []byte {
		b := binary.BigEndian.AppendUint32(nil, uint32(8+len(content)))
		return append(append(b, name...), content...)
	}
	config := make([]byte, 23)
	config[0], config[22] = 1, 3
	for _, kind := range []byte{32, 33, 34} {
		config = append(config, kind, 0, 1, 0, 3, kind<<1, 1, 128)
	}
	makeMP4 := func(config []byte) []byte {
		entry := box("hev1", append(make([]byte, 78), box("hvcC", config)...))
		b := box("stsd", append([]byte{0, 0, 0, 0, 0, 0, 0, 1}, entry...))
		for _, name := range []string{"stbl", "minf", "mdia", "trak", "moov"} {
			b = box(name, b)
		}
		// A misleading string in an extended-size media box before moov.
		mdat := binary.BigEndian.AppendUint64([]byte{0, 0, 0, 1, 'm', 'd', 'a', 't'}, 20)
		return append(append(mdat, "hev1"...), b...)
	}
	source := makeMP4(config)
	view, ok := hevcView(bytes.NewReader(source), int64(len(source)))
	if !ok || view.tag != int64(bytes.LastIndex(source, []byte("hev1"))) || view.data[23] != 0xa0 || view.data[31] != 0xa1 || view.data[39] != 0xa2 {
		t.Fatal("unexpected HEVC configuration")
	}
	for _, bad := range [][]byte{source[:len(source)-1], makeMP4(config[:len(config)-1]), box("mdat", []byte("hev1hvcC")), box("moov", []byte("bad size"))} {
		if _, ok := hevcView(bytes.NewReader(bad), int64(len(bad))); ok {
			t.Fatal("accepted an invalid sample description")
		}
	}
}
