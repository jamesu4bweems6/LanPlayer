package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

func mediaType(path string) string {
	switch strings.ToLower(filepath.Ext(path)) {
	case ".mp4", ".m4v":
		return "video/mp4"
	case ".webm":
		return "video/webm"
	case ".mov":
		return "video/quicktime"
	case ".mkv":
		return "video/x-matroska"
	case ".avi":
		return "video/x-msvideo"
	case ".mpg", ".mpeg", ".vob":
		return "video/mpeg"
	case ".ts", ".m2ts", ".mts":
		return "video/mp2t"
	case ".wmv":
		return "video/x-ms-wmv"
	case ".flv":
		return "video/x-flv"
	case ".ogv":
		return "video/ogg"
	case ".3gp":
		return "video/3gpp"
	}
	return ""
}

type mediaTools struct{ probe, ffmpeg string }

func findTools(base string) mediaTools {
	find := func(name string) string {
		if runtime.GOOS == "windows" {
			name += ".exe"
		}
		if file, err := exec.LookPath(filepath.Join(base, "bin", name)); err == nil {
			return file
		}
		if file, err := exec.LookPath(name); err == nil {
			return file
		}
		return ""
	}
	return mediaTools{find("ffprobe"), find("ffmpeg")}
}

func (t mediaTools) mask() int {
	m := 0
	if t.probe != "" {
		m |= 1
	}
	if t.ffmpeg != "" {
		m |= 2
	}
	return m
}

type metadata struct {
	duration      float64
	width, height int
	codec, audio  string
	image         []byte
}

func runTool(ctx context.Context, exe string, args ...string) []byte {
	ctx, done := context.WithTimeout(ctx, 25*time.Second)
	defer done()
	cmd := exec.CommandContext(ctx, exe, args...)
	quiet(cmd)
	out, err := cmd.Output()
	if err != nil {
		return nil
	}
	return out
}

// Do not let a playlist disguised as a video fetch other files or network URLs.
const formats = "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,mpeg,mpegts,asf,flv,ogg"

func (t mediaTools) inspect(ctx context.Context, path string) metadata {
	var m metadata
	if t.probe != "" {
		b := runTool(ctx, t.probe, "-v", "error", "-protocol_whitelist", "file", "-format_whitelist", formats,
			"-show_entries", "format=duration:stream=codec_type,codec_name,width,height:stream_disposition=attached_pic", "-of", "json", path)
		var data struct {
			Format  struct{ Duration string }
			Streams []struct {
				Kind          string `json:"codec_type"`
				Name          string `json:"codec_name"`
				Width, Height int
				Disposition   struct {
					Picture int `json:"attached_pic"`
				}
			}
		}
		if json.Unmarshal(b, &data) == nil {
			m.duration, _ = strconv.ParseFloat(data.Format.Duration, 64)
			if m.duration < 0 || math.IsNaN(m.duration) || math.IsInf(m.duration, 0) {
				m.duration = 0
			}
			for _, st := range data.Streams {
				if st.Kind == "video" && m.codec == "" && st.Disposition.Picture == 0 {
					m.width = st.Width
					m.height = st.Height
					m.codec = st.Name
				}
				if st.Kind == "audio" && m.audio == "" {
					m.audio = st.Name
				}
			}
		}
	}
	if t.ffmpeg != "" && ctx.Err() == nil {
		shot := func(at float64) []byte {
			return runTool(ctx, t.ffmpeg, "-nostdin", "-v", "error", "-threads", "2", "-filter_threads", "1",
				"-ss", fmt.Sprintf("%.3f", at), "-protocol_whitelist", "file", "-format_whitelist", formats, "-i", path,
				"-map", "0:V:0", "-an", "-sn", "-frames:v", "1", "-vf", "scale=640:480:force_original_aspect_ratio=decrease",
				"-q:v", "4", "-c:v", "mjpeg", "-f", "image2pipe", "pipe:1")
		}
		offset := min(m.duration*0.15, 120)
		m.image = shot(offset)
		if len(m.image) == 0 && offset > 0 && ctx.Err() == nil {
			m.image = shot(0)
		}
		if !bytes.HasPrefix(m.image, []byte{0xff, 0xd8}) {
			m.image = nil
		}
	}
	return m
}

func (s *server) stream(w http.ResponseWriter, r *http.Request) {
	s.serveVideo(w, r, false)
}

func (s *server) hvc1Stream(w http.ResponseWriter, r *http.Request) {
	if !current(r).Transcode || !s.config.get().Enabled {
		fail(w, 403, "主机未授权转封装")
		return
	}
	s.serveVideo(w, r, true)
}

func (s *server) serveVideo(w http.ResponseWriter, r *http.Request, hvc1 bool) {
	var root, rel string
	err := s.db.QueryRow("SELECT l.root,v.file FROM videos v JOIN libraries l ON l.id=v.library WHERE v.id=?", idOf(r)).Scan(&root, &rel)
	if err != nil {
		dbError(w, err)
		return
	}
	file, err := os.OpenInRoot(root, filepath.FromSlash(rel))
	if err != nil {
		fail(w, 404, "视频已移动或暂时无法读取，请重新扫描")
		return
	}
	defer file.Close()
	st, err := file.Stat()
	if err != nil || !st.Mode().IsRegular() {
		fail(w, 404, "视频不可用")
		return
	}
	var content io.ReadSeeker = file
	mime := mediaType(rel)
	if hvc1 {
		if mime != "video/mp4" && mime != "video/quicktime" {
			fail(w, 422, "仅支持 MP4、M4V 和 MOV")
			return
		}
		view, ok := hevcView(file, st.Size())
		if !ok {
			fail(w, 422, "源文件没有可用于 hvc1 播放的 HEVC 配置")
			return
		}
		content = io.NewSectionReader(view, 0, st.Size())
		mime = "video/mp4"
	}
	w.Header().Set("Content-Type", mime)
	w.Header().Set("Content-Disposition", "inline")
	http.ServeContent(w, r, st.Name(), st.ModTime(), content)
}

func (s *server) cover(w http.ResponseWriter, r *http.Request) {
	id := idOf(r)
	var poster []byte
	if s.db.QueryRow("SELECT image FROM posters WHERE video=?", id).Scan(&poster) == nil {
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write(poster)
		return
	}
	var stamp int64
	if err := s.db.QueryRow("SELECT cover FROM videos WHERE id=?", id).Scan(&stamp); err != nil || stamp == 0 {
		fail(w, 404, "封面暂不可用")
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	http.ServeFile(w, r, s.coverPath(id, stamp))
}
