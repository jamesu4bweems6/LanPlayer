package main

import (
	"database/sql"
	"net/http"
	"strconv"
	"strings"
)

type video struct {
	Favorite  bool    `json:"favorite"`
	Plot      string  `json:"plot,omitempty"`
	Year      string  `json:"year,omitempty"`
	Genre     string  `json:"genre,omitempty"`
	Rating    string  `json:"rating,omitempty"`
	Manual    bool    `json:"manual,omitempty"`
	HasPoster bool    `json:"hasPoster,omitempty"`
	ID        int64   `json:"id"`
	Library   int64   `json:"library"`
	Kind      string  `json:"kind"`
	Title     string  `json:"title"`
	File      string  `json:"file"`
	Folder    string  `json:"folder"`
	Size      int64   `json:"size"`
	Added     int64   `json:"added"`
	Duration  float64 `json:"duration"`
	Width     int     `json:"width"`
	Height    int     `json:"height"`
	Codec     string  `json:"codec"`
	Audio     string  `json:"audio"`
	Cover     int64   `json:"cover"`
	Position  float64 `json:"position"`
	Updated   int64   `json:"updated"`
	Ended     bool    `json:"ended"`
}

const joins = ` FROM videos v JOIN libraries l ON v.library=l.id
 LEFT JOIN history h ON h.video=v.id AND h.user=?1
 LEFT JOIN favorites f ON f.video=v.id AND f.user=?1
 LEFT JOIN metadata m ON m.video=v.id LEFT JOIN posters p ON p.video=v.id `
const selection = `SELECT v.id,v.library,l.kind,coalesce(nullif(m.title,''),v.title),v.file,v.folder,v.size,v.added,
 coalesce(nullif(h.duration,0),v.duration),v.width,v.height,v.codec,v.audio,coalesce(p.updated,v.cover),
 coalesce(h.position,0),coalesce(h.updated,0),coalesce(h.ended,0),f.video IS NOT NULL,
 coalesce(m.plot,''),coalesce(m.year,''),coalesce(m.genre,''),coalesce(m.rating,''),coalesce(m.manual,0),p.video IS NOT NULL` + joins

func (s *server) selectVideos(q string, args ...any) ([]video, error) {
	return s.userVideos(viewer{ID: 1}, q, args...)
}
func (s *server) userVideos(user viewer, q string, args ...any) ([]video, error) {
	rows, err := s.db.Query(selection+q, append([]any{user.ID}, args...)...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []video{}
	for rows.Next() {
		var v video
		if err = rows.Scan(&v.ID, &v.Library, &v.Kind, &v.Title, &v.File, &v.Folder, &v.Size, &v.Added, &v.Duration,
			&v.Width, &v.Height, &v.Codec, &v.Audio, &v.Cover, &v.Position, &v.Updated, &v.Ended, &v.Favorite, &v.Plot, &v.Year, &v.Genre, &v.Rating, &v.Manual, &v.HasPoster); err != nil {
			return nil, err
		}
		list = append(list, v)
	}
	return list, rows.Err()
}

func (s *server) home(w http.ResponseWriter, r *http.Request) {
	user := current(r)
	libs, err := s.visibleLibraries(false, user.Device)
	if err != nil {
		dbError(w, err)
		return
	}
	resume, err := s.userVideos(user, "WHERE "+user.scope()+` AND h.ended=0 AND h.position>=1 ORDER BY h.updated DESC LIMIT 16`)
	if err != nil {
		dbError(w, err)
		return
	}
	latest := map[int64][]video{}
	for _, l := range libs {
		if l.Locked {
			continue
		}
		items, err := s.userVideos(user, `WHERE v.library=? ORDER BY v.added DESC,v.id DESC LIMIT 16`, l.ID)
		if err != nil {
			dbError(w, err)
			return
		}
		latest[l.ID] = items
	}
	favorites, err := s.userVideos(user, "WHERE "+user.scope()+" AND f.video IS NOT NULL ORDER BY f.added DESC LIMIT 16")
	if err != nil {
		dbError(w, err)
		return
	}
	reply(w, map[string]any{"libraries": libs, "continue": resume, "latest": latest, "favorites": favorites, "scan": s.visibleScan(user)})
}

type folder struct {
	Name  string `json:"name"`
	Count int    `json:"count"`
}

// Folder names are virtual, derived from indexed relative paths only.
func (s *server) subfolders(library int64, path string) ([]folder, error) {
	prefix := ""
	if path != "" {
		prefix = path + "/"
	}
	rows, err := s.db.Query(`WITH children AS (
	 SELECT substr(folder,length(?1)+1) AS rel FROM videos
	 WHERE library=?2 AND substr(folder,1,length(?1))=?1 AND length(folder)>length(?1)
	) SELECT substr(rel,1,instr(rel||'/','/')-1) AS name,count(*) FROM children
	GROUP BY name ORDER BY name COLLATE NOCASE`, prefix, library)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []folder{}
	for rows.Next() {
		var d folder
		if err = rows.Scan(&d.Name, &d.Count); err != nil {
			return nil, err
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

func (s *server) videos(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	lib, _ := strconv.ParseInt(q.Get("lib"), 10, 64)
	offset, _ := strconv.Atoi(q.Get("offset"))
	user := current(r)
	where := " WHERE " + user.scope()
	var args []any
	dirs := []folder{}
	if lib > 0 {
		if !user.Admin {
			var locked bool
			err := s.db.QueryRow("SELECT locked FROM device_access WHERE device=? AND library=?", user.Device, lib).Scan(&locked)
			if err != nil {
				dbError(w, err)
				return
			}
			if locked {
				fail(w, 403, "请先解锁媒体库")
				return
			}
		}
		where += " AND v.library=?"
		args = append(args, lib)
		if q.Has("folder") {
			path := q.Get("folder")
			if q.Get("queue") == "tree" {
				if path != "" {
					where += " AND (v.folder=? OR substr(v.folder,1,length(?))=?)"
					args = append(args, path, path+"/", path+"/")
				}
			} else {
				where += " AND v.folder=?"
				args = append(args, path)
			}
			if offset == 0 && !q.Has("queue") {
				var err error
				dirs, err = s.subfolders(lib, path)
				if err != nil {
					dbError(w, err)
					return
				}
			}
		}
	}
	if term := strings.TrimSpace(q.Get("q")); term != "" {
		where += " AND instr(lower(v.file||' '||coalesce(m.title,'')||' '||coalesce(m.genre,'')),lower(?))>0"
		args = append(args, term)
	}
	order := "v.added DESC,v.id DESC"
	switch q.Get("sort") {
	case "title":
		order = "coalesce(nullif(m.title,''),v.title) COLLATE NOCASE,v.id"
	case "duration":
		order = "v.duration DESC,v.id"
	case "size":
		order = "v.size DESC,v.id"
	}
	switch q.Get("filter") {
	case "unwatched":
		where += " AND h.video IS NULL"
	case "watching":
		where += " AND h.ended=0"
	case "watched":
		where += " AND h.ended=1"
	case "favorites":
		where += " AND f.video IS NOT NULL"
		order = "f.added DESC,v.id DESC"
	case "history":
		where += " AND h.video IS NOT NULL"
		order = "h.updated DESC"
	}
	if q.Has("queue") {
		// Select lightweight queue entries across all pages of the active filter.
		rows, err := s.db.Query("SELECT v.id,coalesce(nullif(m.title,''),v.title)"+joins+where+" ORDER BY "+order, append([]any{user.ID}, args...)...)
		if err != nil {
			dbError(w, err)
			return
		}
		defer rows.Close()
		type entry struct {
			ID    int64  `json:"id"`
			Title string `json:"title"`
		}
		items := []entry{}
		for rows.Next() {
			var item entry
			if err = rows.Scan(&item.ID, &item.Title); err != nil {
				dbError(w, err)
				return
			}
			items = append(items, item)
		}
		if err = rows.Err(); err != nil {
			dbError(w, err)
			return
		}
		reply(w, items)
		return
	}
	const pageSize = 48
	list, err := s.userVideos(user, where+" ORDER BY "+order+" LIMIT ? OFFSET ?", append(args, pageSize+1, max(offset, 0))...)
	if err != nil {
		dbError(w, err)
		return
	}
	more := len(list) > pageSize
	if more {
		list = list[:pageSize]
	}
	reply(w, map[string]any{"items": list, "more": more, "folders": dirs, "scan": s.visibleScan(user)})
}

func (s *server) detail(w http.ResponseWriter, r *http.Request) {
	items, err := s.userVideos(current(r), "WHERE v.id=?", idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	if len(items) == 0 {
		dbError(w, sql.ErrNoRows)
		return
	}
	v := items[0]
	related, err := s.userVideos(current(r), `WHERE v.library=? AND v.folder=? AND v.id<>? ORDER BY v.title COLLATE NOCASE,v.id LIMIT 16`, v.Library, v.Folder, v.ID)
	if err != nil {
		dbError(w, err)
		return
	}
	reply(w, map[string]any{"item": v, "related": related})
}

func (s *server) progress(w http.ResponseWriter, r *http.Request) {
	var data struct {
		Position, Duration float64
		Ended              bool
	}
	if !body(w, r, &data) {
		return
	}
	if data.Duration <= 0 || data.Position < 0 || data.Position > data.Duration+1 {
		fail(w, 400, "无效的播放位置")
		return
	}
	// An explicit ended event marks a video as watched, including very short clips.
	if data.Ended {
		data.Position = data.Duration
	}
	if current(r).ID == 0 {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	res, err := s.db.Exec(`INSERT INTO history(user,video,position,duration,updated,ended)
	 SELECT ?,id,?,?,?,? FROM videos WHERE id=?
	 ON CONFLICT(user,video) DO UPDATE SET position=excluded.position,duration=excluded.duration,
	 updated=excluded.updated,ended=excluded.ended`, current(r).ID, min(data.Position, data.Duration), data.Duration, now(), data.Ended, idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		dbError(w, sql.ErrNoRows)
		return
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}

func (s *server) forget(w http.ResponseWriter, r *http.Request) {
	if _, err := s.db.Exec("DELETE FROM history WHERE video=? AND user=?", idOf(r), current(r).ID); err != nil {
		dbError(w, err)
		return
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}
