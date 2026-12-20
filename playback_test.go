package main

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"

	"golang.org/x/text/encoding/simplifiedchinese"
)

func TestSubtitleShift(t *testing.T) {
	s := []byte("WEBVTT\n\n00:00.200 --> 01:00:01.000 align:start\ntext\n")
	if !strings.Contains(string(shiftVTT(s, -500)), "00:00:00.000 --> 01:00:00.500 align:start") {
		t.Fatal("invalid cue shift")
	}
}

func TestPlayback(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	if s.tools.mask() != 3 {
		t.Skip("media tools unavailable")
	}
	host, guest := clients(t, s)
	root := t.TempDir()
	text := "1\n00:00:01,000 --> 00:00:07,400\n中文字幕\n\n"
	gbk, _ := simplifiedchinese.GBK.NewEncoder().Bytes([]byte(text))
	for name, contents := range map[string][]byte{"双轨.国语.srt": gbk, "other.srt": []byte(text),
		"双轨.English.vtt": []byte("WEBVTT\n\n00:01.000 --> 00:03.000\nEnglish\n\n"),
		"双轨.ass":         []byte("[Script Info]\nScriptType: v4.00+\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:06.00,Default,,0,0,0,,字幕测试\n")} {
		if err := os.WriteFile(filepath.Join(root, name), contents, 0600); err != nil {
			t.Fatal(err)
		}
	}
	args := []string{"-v", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=25",
		"-f", "lavfi", "-i", "sine=frequency=220", "-f", "lavfi", "-i", "sine=frequency=440",
		"-i", filepath.Join(root, "other.srt"), "-t", "13", "-map", "0:v", "-map", "1:a", "-map", "2:a", "-map", "3:s",
		"-c:v", "libx264", "-g", "100", "-sc_threshold", "0", "-c:a:0", "aac", "-c:a:1", "ac3", "-c:s", "srt",
		"-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=zho", filepath.Join(root, "双轨.mkv")}
	if b, err := exec.Command(s.tools.ffmpeg, args...).CombinedOutput(); err != nil {
		t.Fatal(err, string(b))
	}
	host.call(200, "POST", "/api/admin/libraries", library{Name: "影片", Kind: "video", Root: root})
	waitScan(t, s)
	<-s.playback.ready
	const path = "/api/videos/1/"
	for _, suffix := range []string{"playback", "preview?at=3", "subtitles/-1", "hls/index.m3u8?quality=720", "hls/0.ts?quality=720"} {
		guest.call(401, "GET", path+suffix, nil)
	}
	res := decode[struct {
		Info         mediaInfo
		Capabilities capabilities
	}](t, host.call(200, "GET", path+"playback", nil))
	if len(res.Info.Audio) != 2 || len(res.Info.Subtitles) != 4 || res.Info.Audio[1].Language != "zho" || res.Capabilities.Encoder == "" {
		t.Fatal(res)
	}
	for _, sub := range res.Info.Subtitles {
		b := host.call(200, "GET", path+"subtitles/"+strconv.Itoa(sub.ID)+"?offset=0.5", nil).Body.String()
		if !strings.Contains(b, "00:00:01.5") || (!strings.Contains(b, "中文") && !strings.Contains(b, "字幕测试") && !strings.Contains(b, "English")) {
			t.Fatal(sub, b)
		}
	}
	host.call(404, "GET", path+"subtitles/-5", nil)
	host.call(400, "GET", path+"subtitles/3?offset=NaN", nil)
	image := host.call(200, "GET", path+"preview?at=5", nil)
	if !bytes.HasPrefix(image.Body.Bytes(), []byte{0xff, 0xd8}) {
		t.Fatal("invalid preview")
	}
	for _, q := range []string{"copy", "1080", "720", "480", "360"} {
		t.Run(q, func(t *testing.T) {
			host, _ := clients(t, s)
			url := path + "hls/"
			params := "?quality=" + q + "&audio=2"
			list := host.call(200, "GET", url+"index.m3u8"+params, nil).Body.String()
			if !strings.Contains(list, "#EXT-X-ENDLIST") || !strings.Contains(list, "1.ts"+params) {
				t.Fatal(list)
			}
			for _, i := range []int{0, 1, 3} {
				if i != 1 && q != "copy" && q != "360" {
					continue
				}
				b := host.call(200, "GET", url+strconv.Itoa(i)+".ts"+params, nil).Body.Bytes()
				probe := exec.Command(s.tools.probe, "-v", "error", "-f", "mpegts", "-i", "pipe:0", "-count_packets", "-show_entries", "stream=codec_name,nb_read_packets,start_time,width,height", "-of", "json")
				probe.Stdin = bytes.NewReader(b)
				out, err := probe.Output()
				if err != nil {
					t.Fatal(err)
				}
				var data struct {
					Streams []struct {
						Codec         string `json:"codec_name"`
						Start         string `json:"start_time"`
						Count         string `json:"nb_read_packets"`
						Width, Height int
					}
				}
				if json.Unmarshal(out, &data) != nil || len(data.Streams) != 2 || data.Streams[0].Codec != "h264" || data.Streams[1].Codec != "aac" {
					t.Fatal(string(out))
				}
				v := data.Streams[0]
				at, _ := strconv.ParseFloat(v.Start, 64)
				t.Logf("%s segment %d at %.3f, %s video packets", q, i, at, v.Count)
				if at < float64(1+4*i)-0.12 || at > float64(1+4*i)+0.12 || v.Height > 360 {
					t.Fatal(string(out))
				}
				if q == "copy" && i < 3 && v.Count != "100" {
					t.Fatal("missing keyframe", string(out))
				}
			}
		})
	}
	if slices.Contains(res.Capabilities.Available, "libx264") {
		// Simulate a hardware encoder that passed the startup probe but cannot
		// handle this particular input. The same request must succeed via x264.
		s.playback.mu.Lock()
		s.playback.selected = "unavailable_test_encoder"
		s.playback.mu.Unlock()
		host.call(200, "GET", path+"hls/0.ts?quality=480", nil)
		if s.playback.capabilities().Encoder != "libx264" {
			t.Fatal("software fallback did not activate")
		}
	}
	for _, bad := range []struct {
		status int
		path   string
	}{{400, "index.m3u8?quality=240"}, {400, "index.m3u8?quality=720&audio=500"}, {404, "77.ts?quality=480"}} {
		host.call(bad.status, "GET", path+"hls/"+bad.path, nil)
	}
}

func TestQueueScopes(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	waitScan(t, s)
	host, _ := clients(t, s)
	if _, err := s.db.Exec("INSERT INTO libraries(name,root,kind) VALUES('series',?,'tv')", t.TempDir()); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 65; i++ {
		dir := "series"
		if i == 63 {
			dir = "series/bonus"
		}
		if i == 64 {
			dir = "series-other"
		}
		title := "ep" + strconv.Itoa(i)
		_, err := s.db.Exec("INSERT INTO videos(library,file,title,folder,size,modified,added) VALUES(1,?,?,?,1,1,1)", dir+"/"+title+".mp4", title, dir)
		if err != nil {
			t.Fatal(err)
		}
	}
	host.call(204, "POST", "/api/videos/1/progress", map[string]int{"position": 35, "duration": 60})
	for query, want := range map[string]int{"queue=folder": 63, "queue=tree": 64, "queue=tree&filter=watching": 1, "queue=tree&q=ep63": 1, "queue=tree&filter=unwatched": 63} {
		items := decode[[]video](t, host.call(200, "GET", "/api/videos?lib=1&folder=series&"+query, nil))
		if len(items) != want {
			t.Fatalf("%s expected %d, got %d", query, want, len(items))
		}
	}
}
