package main

import (
	"bytes"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"image"
	"image/jpeg"
	_ "image/png"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"
)

type description struct {
	Title  string `json:"title"`
	Year   string `json:"year"`
	Genre  string `json:"genre"`
	Rating string `json:"rating"`
	Plot   string `json:"plot"`
}

func clip(s string, limit int) string {
	r := []rune(strings.TrimSpace(s))
	return string(r[:min(len(r), limit)])
}
func (d description) clean() description {
	return description{clip(d.Title, 180), clip(d.Year, 12), clip(d.Genre, 180), clip(d.Rating, 12), clip(d.Plot, 3000)}
}
func parseMetadata(b []byte, nfo bool) (description, error) {
	if nfo {
		var m struct {
			Title  string   `xml:"title"`
			Year   string   `xml:"year"`
			Genre  []string `xml:"genre"`
			Rating string   `xml:"rating"`
			Plot   string   `xml:"plot"`
		}
		if err := xml.Unmarshal(b, &m); err != nil {
			return description{}, err
		}
		return description{m.Title, m.Year, strings.Join(m.Genre, " · "), m.Rating, m.Plot}.clean(), nil
	}
	var data map[string]any
	if err := json.Unmarshal(bytes.TrimPrefix(b, []byte{0xef, 0xbb, 0xbf}), &data); err != nil {
		return description{}, err
	}
	field := func(names ...string) string {
		for _, name := range names {
			switch v := data[name].(type) {
			case float64, string:
				return fmt.Sprint(v)
			case []any:
				var parts []string
				for _, one := range v {
					if text, ok := one.(string); ok {
						parts = append(parts, text)
					}
				}
				return strings.Join(parts, " · ")
			}
		}
		return ""
	}
	return description{field("title", "name"), field("year"), field("genre", "genres"), field("rating", "score"), field("plot", "overview", "description")}.clean(), nil
}

func encodePoster(src []byte) ([]byte, error) {
	cfg, _, err := image.DecodeConfig(bytes.NewReader(src))
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 16384 || cfg.Height > 16384 || int64(cfg.Width)*int64(cfg.Height) > 32000000 {
		return nil, fmt.Errorf("不支持的海报尺寸或图片格式")
	}
	img, _, err := image.Decode(bytes.NewReader(src))
	if err != nil {
		return nil, err
	}
	if side := max(cfg.Width, cfg.Height); side > 1200 {
		dst := image.NewRGBA(image.Rect(0, 0, max(1, cfg.Width*1200/side), max(1, cfg.Height*1200/side)))
		draw.BiLinear.Scale(dst, dst.Bounds(), img, img.Bounds(), draw.Src, nil)
		img = dst
	}
	var b bytes.Buffer
	err = jpeg.Encode(&b, img, &jpeg.Options{Quality: 87})
	return b.Bytes(), err
}

const upsertDescription = `INSERT INTO metadata(video,title,year,genre,rating,plot,manual) VALUES(?,?,?,?,?,?,?)
 ON CONFLICT(video) DO UPDATE SET title=excluded.title,year=excluded.year,genre=excluded.genre,rating=excluded.rating,plot=excluded.plot,manual=excluded.manual
 WHERE excluded.manual OR NOT metadata.manual`
const upsertPoster = `INSERT INTO posters(video,image,updated,manual,source) VALUES(?,?,?,?,?)
 ON CONFLICT(video) DO UPDATE SET image=excluded.image,updated=excluded.updated,manual=excluded.manual,source=excluded.source
 WHERE excluded.manual OR NOT posters.manual`

func (s *server) editMetadata(w http.ResponseWriter, r *http.Request) {
	id := idOf(r)
	if _, err := s.source(id); err != nil {
		dbError(w, err)
		return
	}
	if r.Method == "DELETE" {
		if _, err := s.db.Exec("DELETE FROM metadata WHERE video=?", id); err != nil {
			dbError(w, err)
			return
		}
		s.scan.request()
	} else {
		var d description
		if !body(w, r, &d) {
			return
		}
		d = d.clean()
		if d.Title == "" {
			fail(w, 400, "请输入视频名称")
			return
		}
		if _, err := s.db.Exec(upsertDescription, id, d.Title, d.Year, d.Genre, d.Rating, d.Plot, true); err != nil {
			dbError(w, err)
			return
		}
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}
func (s *server) uploadPoster(w http.ResponseWriter, r *http.Request) {
	id := idOf(r)
	if _, err := s.source(id); err != nil {
		dbError(w, err)
		return
	}
	if r.Method == "DELETE" {
		if _, err := s.db.Exec("DELETE FROM posters WHERE video=?", id); err != nil {
			dbError(w, err)
			return
		}
		s.scan.request()
	} else {
		raw, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 12<<20))
		if err != nil {
			fail(w, 413, "海报文件不能超过 12 MB")
			return
		}
		b, err := encodePoster(raw)
		if err != nil {
			fail(w, 400, "请选择有效的 JPG、PNG 或 WebP 图片")
			return
		}
		if _, err = s.db.Exec(upsertPoster, id, b, now(), true, ""); err != nil {
			dbError(w, err)
			return
		}
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}

type sidecars map[string]string

func (files sidecars) match(bases, exts []string) string {
	for _, base := range bases {
		for _, ext := range exts {
			if path := files[strings.ToLower(base+ext)]; path != "" {
				return path
			}
		}
	}
	return ""
}
func readCompanion(root, rel string, limit int64) ([]byte, error) {
	file, err := os.OpenInRoot(root, filepath.FromSlash(rel))
	if err != nil {
		return nil, err
	}
	defer file.Close()
	b, err := io.ReadAll(io.LimitReader(file, limit+1))
	if int64(len(b)) > limit {
		return nil, fmt.Errorf("附加文件过大")
	}
	return b, err
}

func (a *scanner) importMetadata(l library, files []entry, extras sidecars) error {
	// Images are normalized once and cached in SQLite. Never modify files in a library.
	rows, err := a.db.Query(`SELECT v.id,m.video IS NOT NULL,coalesce(p.source,''),coalesce(m.manual,0),coalesce(p.manual,0)
  FROM videos v LEFT JOIN metadata m ON m.video=v.id LEFT JOIN posters p ON p.video=v.id WHERE v.library=?`, l.ID)
	if err != nil {
		return err
	}
	type existing struct {
		described        bool
		poster           string
		edited, uploaded bool
	}
	old := map[int64]existing{}
	for rows.Next() {
		var id int64
		var e existing
		if err = rows.Scan(&id, &e.described, &e.poster, &e.edited, &e.uploaded); err != nil {
			rows.Close()
			return err
		}
		old[id] = e
	}
	if err = rows.Err(); err != nil {
		return err
	}
	for _, f := range files {
		if a.ctx.Err() != nil {
			return a.ctx.Err()
		}
		prev := old[f.id]
		base := strings.TrimSuffix(f.file, filepath.Ext(f.file))
		dir := f.file[:strings.LastIndex(f.file, "/")+1]
		names := []string{base}
		if l.Kind == "movie" {
			names = append(names, dir+"movie")
		}
		if !prev.edited {
			rel := extras.match(names, []string{".nfo", ".json"})
			if rel != "" {
				raw, e := readCompanion(l.Root, rel, 1<<20)
				if e == nil {
					d, e := parseMetadata(raw, strings.EqualFold(filepath.Ext(rel), ".nfo"))
					if e == nil {
						_, err = a.db.Exec(upsertDescription, f.id, d.Title, d.Year, d.Genre, d.Rating, d.Plot, false)
						if err != nil {
							return err
						}
					}
				}
			} else if prev.described {
				if _, err = a.db.Exec("DELETE FROM metadata WHERE video=? AND NOT manual", f.id); err != nil {
					return err
				}
			}
		}
		if prev.uploaded {
			continue
		}
		posters := []string{base + "-poster", base + ".poster", base}
		if l.Kind != "video" {
			posters = append(posters, dir+"poster", dir+"folder")
		}
		rel := extras.match(posters, []string{".jpg", ".jpeg", ".png", ".webp"})
		if rel == "" {
			if prev.poster != "" {
				if _, err = a.db.Exec("DELETE FROM posters WHERE video=? AND NOT manual", f.id); err != nil {
					return err
				}
			}
			continue
		}
		st, err := os.Stat(filepath.Join(l.Root, filepath.FromSlash(rel)))
		if err != nil {
			continue
		}
		key := fmt.Sprintf("%s/%d/%d", rel, st.ModTime().UnixNano(), st.Size())
		if prev.poster == key {
			continue
		}
		b, err := readCompanion(l.Root, rel, 12<<20)
		if err != nil {
			continue
		}
		img, err := encodePoster(b)
		if err != nil {
			continue
		}
		if _, err = a.db.Exec(upsertPoster, f.id, img, now(), false, key); err != nil {
			return err
		}
	}
	return nil
}
