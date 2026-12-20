package main

import (
	"bytes"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"golang.org/x/text/encoding/simplifiedchinese"
	"golang.org/x/text/encoding/unicode"
)

// Negative IDs address same-name sidecars; non-negative IDs are FFmpeg stream indices.
func externalTracks(f sourceFile) []track {
	dir, base := filepath.Split(f.path)
	stem := strings.TrimSuffix(base, filepath.Ext(base))
	files, _ := os.ReadDir(dir)
	list := []track{}
	for _, file := range files {
		if !file.Type().IsRegular() {
			continue
		}
		ext := filepath.Ext(file.Name())
		format := strings.ToLower(strings.TrimPrefix(ext, "."))
		switch format {
		case "srt", "vtt", "ass", "ssa":
		default:
			continue
		}
		name := strings.TrimSuffix(file.Name(), ext)
		if len(name) < len(stem) || !strings.EqualFold(name[:len(stem)], stem) {
			continue
		}
		suffix := name[len(stem):]
		if suffix != "" && !strings.ContainsAny(suffix[:1], ".-_ ") {
			continue
		}
		title := strings.Trim(suffix, ".-_ ")
		if title == "" {
			title = "同名字幕"
		}
		list = append(list, track{ID: -1 - len(list), Title: title, Codec: format, External: true, Supported: true, file: filepath.Join(dir, file.Name())})
	}
	return list
}

const subLimit = 12 << 20

func readSidecar(f sourceFile, t track) ([]byte, error) {
	rel, err := filepath.Rel(f.root, t.file)
	if err != nil {
		return nil, err
	}
	file, err := os.OpenInRoot(f.root, rel)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	b, err := io.ReadAll(io.LimitReader(file, subLimit+1))
	if err != nil || len(b) > subLimit {
		return nil, fmt.Errorf("字幕过大或不可读取")
	}
	if bytes.HasPrefix(b, []byte{0xff, 0xfe}) || bytes.HasPrefix(b, []byte{0xfe, 0xff}) {
		return unicode.UTF16(unicode.LittleEndian, unicode.ExpectBOM).NewDecoder().Bytes(b)
	}
	if !utf8.Valid(b) {
		return simplifiedchinese.GB18030.NewDecoder().Bytes(b)
	}
	return bytes.TrimPrefix(b, []byte{0xef, 0xbb, 0xbf}), nil
}

var timeLine = regexp.MustCompile(`(?m)^((?:\d+:)?\d{2}:\d{2}\.\d{3}) --> ((?:\d+:)?\d{2}:\d{2}\.\d{3})`)

func cueTime(stamp string, ms int) string {
	parts := strings.Split(strings.Replace(stamp, ".", ":", 1), ":")
	seconds := 0
	for _, part := range parts[:len(parts)-1] {
		n, _ := strconv.Atoi(part)
		seconds = seconds*60 + n
	}
	n, _ := strconv.Atoi(parts[len(parts)-1])
	total := max(0, seconds*1000+n+ms)
	return fmt.Sprintf("%02d:%02d:%02d.%03d", total/3600000, total/60000%60, total/1000%60, total%1000)
}

func shiftVTT(b []byte, ms int) []byte {
	if ms == 0 {
		return b
	}
	return timeLine.ReplaceAllFunc(b, func(line []byte) []byte {
		from, to, _ := strings.Cut(string(line), " --> ")
		return []byte(cueTime(from, ms) + " --> " + cueTime(to, ms))
	})
}

func (s *server) subtitles(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.Atoi(r.PathValue("track"))
	if err != nil {
		fail(w, 400, "字幕轨道无效")
		return
	}
	var offset float64
	if r.URL.Query().Has("offset") {
		offset, err = strconv.ParseFloat(r.URL.Query().Get("offset"), 64)
		if err != nil || math.IsNaN(offset) || math.Abs(offset) > 120 {
			fail(w, 400, "字幕时间偏移超出范围")
			return
		}
	}
	f, err := s.source(idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	p := s.playback
	var input []byte
	var args = []string{"-nostdin", "-v", "error"}
	if id < 0 {
		subs := externalTracks(f)
		if id < -len(subs) {
			fail(w, 404, "外挂字幕已移除")
			return
		}
		t := subs[-id-1]
		input, err = readSidecar(f, t)
		if err != nil {
			fail(w, 422, "无法读取外挂字幕")
			return
		}
		format := map[string]string{"vtt": "webvtt", "ass": "ass", "ssa": "ass", "srt": "srt"}[t.Codec]
		args = append(args, "-protocol_whitelist", "pipe", "-f", format, "-i", "pipe:0", "-map", "0:s:0")
	} else {
		ok := false
		for _, t := range p.tracks(r.Context(), f).Subtitles {
			if t.ID == id && t.Supported {
				ok = true
				break
			}
		}
		if !ok {
			fail(w, 404, "该字幕轨道不可用")
			return
		}
		args = append(args, inputArgs(f.path)...)
		args = append(args, "-map", "0:"+strconv.Itoa(id))
	}
	args = append(args, "-c:s", "webvtt", "-f", "webvtt", "pipe:1")
	b, err := p.command(r.Context(), p.aux, 60*time.Second, s.tools.ffmpeg, input, subLimit, args...)
	if err != nil || !bytes.HasPrefix(b, []byte("WEBVTT")) {
		fail(w, 422, "字幕转换失败")
		return
	}
	w.Header().Set("Content-Type", "text/vtt; charset=utf-8")
	_, _ = w.Write(shiftVTT(b, int(math.Round(offset*1000))))
}
