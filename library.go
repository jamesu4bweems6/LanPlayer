package main

import (
	"database/sql"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

type library struct {
	Protected bool    `json:"protected"`
	Locked    bool    `json:"locked"`
	PIN       *string `json:"pin,omitempty"`
	ID        int64   `json:"id"`
	Name      string  `json:"name"`
	Kind      string  `json:"kind"`
	Count     int     `json:"count"`
	Root      string  `json:"root,omitempty"`
	Scanned   int64   `json:"scanned,omitempty"`
	Issue     string  `json:"issue,omitempty"`
}

func (s *server) listLibraries(admin bool) ([]library, error) {
	return s.visibleLibraries(admin, 0)
}
func (s *server) visibleLibraries(admin bool, device int64) ([]library, error) {
	rows, err := s.db.Query(`SELECT l.id,l.name,l.kind,l.root,l.scanned,l.issue,
	 (SELECT count(*) FROM videos WHERE library=l.id),p.library IS NOT NULL,coalesce(a.locked,0)
	 FROM libraries l LEFT JOIN pins p ON p.library=l.id LEFT JOIN device_access a ON a.library=l.id AND a.device=?1
	 WHERE ?2 OR a.library IS NOT NULL ORDER BY l.id`, device, admin)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []library{}
	for rows.Next() {
		var l library
		if err = rows.Scan(&l.ID, &l.Name, &l.Kind, &l.Root, &l.Scanned, &l.Issue, &l.Count, &l.Protected, &l.Locked); err != nil {
			return nil, err
		}
		if l.Locked {
			l.Count = 0
		}
		if !admin {
			l.Root = ""
			l.Issue = ""
		}
		out = append(out, l)
	}
	return out, rows.Err()
}

func (s *server) libraries(w http.ResponseWriter, r *http.Request) {
	v := current(r)
	libs, err := s.visibleLibraries(false, v.Device)
	if err != nil {
		dbError(w, err)
		return
	}
	reply(w, map[string]any{"libraries": libs, "user": v, "loginRequired": s.config.get().LoginRequired,
		"scan": s.visibleScan(v), "historyRevision": s.historyRevision.Load()})
}

func (s *server) status(w http.ResponseWriter, r *http.Request) {
	libs, err := s.listLibraries(true)
	if err != nil {
		dbError(w, err)
		return
	}
	reply(w, map[string]any{"libraries": libs, "scan": s.scan.state(), "ffmpeg": s.tools.ffmpeg != "", "ffprobe": s.tools.probe != "", "data": s.data, "playback": s.playback.capabilities()})
}

func validDir(path string) bool {
	if !filepath.IsAbs(path) {
		return false
	}
	if runtime.GOOS == "windows" {
		return len(filepath.VolumeName(path)) == 2
	}
	return true
}

func (s *server) folders(w http.ResponseWriter, r *http.Request) {
	path := r.URL.Query().Get("path")
	if path == "" {
		reply(w, map[string]any{"path": "", "parent": "", "directories": drives()})
		return
	}
	if !validDir(path) {
		fail(w, 400, "请选择主机上的文件夹")
		return
	}
	path = filepath.Clean(path)
	entries, err := os.ReadDir(path)
	if err != nil {
		fail(w, 400, "无法打开此目录，请检查路径和访问权限")
		return
	}
	parent := filepath.Dir(path)
	if parent == path {
		parent = ""
	}
	dirs := []string{}
	for _, e := range entries {
		if e.IsDir() && e.Type()&os.ModeSymlink == 0 && !strings.HasPrefix(e.Name(), ".") && !strings.HasPrefix(e.Name(), "$") {
			dirs = append(dirs, filepath.Join(path, e.Name()))
		}
	}
	reply(w, map[string]any{"path": path, "parent": parent, "directories": dirs})
}

func inside(root, path string) bool {
	rel, err := filepath.Rel(root, path)
	return err == nil && filepath.IsLocal(rel)
}

func (s *server) addLibrary(w http.ResponseWriter, r *http.Request) {
	var l library
	if !body(w, r, &l) {
		return
	}
	l.Name = strings.TrimSpace(l.Name)
	l.Root = strings.Trim(strings.TrimSpace(l.Root), `"`)
	if l.Name == "" || len([]rune(l.Name)) > 60 || (l.Kind != "video" && l.Kind != "movie" && l.Kind != "tv") {
		fail(w, 400, "请填写媒体库名称和类型")
		return
	}
	if !validDir(l.Root) {
		fail(w, 400, "请输入本机文件夹的完整路径")
		return
	}
	root, err := filepath.EvalSymlinks(filepath.Clean(l.Root))
	if err != nil || !validDir(root) || inside(s.data, root) {
		fail(w, 400, "请选择存在的视频目录，避开程序数据目录")
		return
	}
	f, err := os.OpenRoot(root)
	if err != nil {
		fail(w, 400, "无法访问该文件夹")
		return
	}
	f.Close()
	if l.PIN != nil && *l.PIN != "" && !pinFormat.MatchString(*l.PIN) {
		fail(w, 400, "PIN 需要 4 到 8 位数字")
		return
	}
	tx, err := s.db.Begin()
	if err != nil {
		dbError(w, err)
		return
	}
	defer tx.Rollback()
	result, err := tx.Exec(`INSERT INTO libraries(name,root,kind) VALUES(?,?,?) ON CONFLICT(root) DO NOTHING`, l.Name, root, l.Kind)
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := result.RowsAffected(); n == 0 {
		fail(w, 409, "此目录已经添加")
		return
	}
	id, _ := result.LastInsertId()
	if l.PIN != nil {
		if err = setPIN(tx, id, *l.PIN); err != nil {
			dbError(w, err)
			return
		}
	}
	if err = tx.Commit(); err != nil {
		dbError(w, err)
		return
	}
	s.scan.request()
	reply(w, map[string]any{"id": id})
}

func (s *server) removeLibrary(w http.ResponseWriter, r *http.Request) {
	res, err := s.db.Exec("DELETE FROM libraries WHERE id=?", idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		dbError(w, sql.ErrNoRows)
		return
	}
	s.live.interrupt(0, 0, idOf(r))
	s.scan.request()
	w.WriteHeader(204)
}

func (s *server) rescan(w http.ResponseWriter, r *http.Request) {
	s.scan.request()
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) visibleScan(v viewer) scanState {
	state := s.scan.state()
	if !v.Admin {
		state.Library = ""
		state.Done = 0
		state.Total = 0
	}
	return state
}

func (s *server) editLibrary(w http.ResponseWriter, r *http.Request) {
	var l library
	if !body(w, r, &l) {
		return
	}
	l.Name = strings.TrimSpace(l.Name)
	if l.Name == "" || len([]rune(l.Name)) > 60 || (l.Kind != "video" && l.Kind != "movie" && l.Kind != "tv") {
		fail(w, 400, "请填写媒体库名称和类型")
		return
	}
	if l.PIN != nil && *l.PIN != "" && !pinFormat.MatchString(*l.PIN) {
		fail(w, 400, "PIN 需要 4 到 8 位数字")
		return
	}
	tx, err := s.db.Begin()
	if err != nil {
		dbError(w, err)
		return
	}
	defer tx.Rollback()
	id := idOf(r)
	res, err := tx.Exec("UPDATE libraries SET name=?,kind=? WHERE id=?", l.Name, l.Kind, id)
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		dbError(w, sql.ErrNoRows)
		return
	}
	if l.PIN != nil {
		if err = setPIN(tx, id, *l.PIN); err != nil {
			dbError(w, err)
			return
		}
	}
	if err = tx.Commit(); err != nil {
		dbError(w, err)
		return
	}
	if l.PIN != nil {
		s.live.interrupt(0, 0, id)
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}
