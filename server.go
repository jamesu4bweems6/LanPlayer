package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io/fs"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"sync/atomic"
	"time"

	_ "modernc.org/sqlite"
)

type server struct {
	db              *sql.DB
	data            string
	ui              fs.FS
	network         lan
	tools           mediaTools
	playback        *playbackEngine
	live            liveState
	config          serviceConfig
	desktop         *desktopService
	started         int64
	scan            *scanner
	historyRevision atomic.Uint64
}

const schema = `
PRAGMA journal_mode=WAL;
PRAGMA busy_timeout=5000;
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS libraries (
 id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
 root TEXT UNIQUE NOT NULL COLLATE NOCASE, kind TEXT NOT NULL,
 scanned INTEGER NOT NULL DEFAULT 0, issue TEXT NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS videos (
 id INTEGER PRIMARY KEY AUTOINCREMENT, library INTEGER NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
 file TEXT NOT NULL, title TEXT NOT NULL, folder TEXT NOT NULL, size INTEGER NOT NULL,
 modified INTEGER NOT NULL, added INTEGER NOT NULL, width INTEGER DEFAULT 0 NOT NULL,
 height INTEGER DEFAULT 0 NOT NULL, duration REAL DEFAULT 0 NOT NULL,
 codec TEXT NOT NULL DEFAULT '', audio TEXT NOT NULL DEFAULT '',
 cover INTEGER DEFAULT 0 NOT NULL, inspected INTEGER DEFAULT 0 NOT NULL,
 UNIQUE(library,file)
);
CREATE INDEX IF NOT EXISTS videos_folder ON videos(library,folder);
CREATE INDEX IF NOT EXISTS videos_added ON videos(added DESC,id DESC);
CREATE TABLE IF NOT EXISTS history (
 video INTEGER PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
 position REAL NOT NULL, duration REAL NOT NULL, updated INTEGER NOT NULL, ended INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS devices (
 id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, token TEXT UNIQUE NOT NULL, expires INTEGER NOT NULL
);`

func newServer(ctx context.Context, data, base string, port int, local bool, ui fs.FS) (*server, error) {
	data, err := filepath.Abs(data)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(filepath.Join(data, "covers"), 0700); err != nil {
		return nil, err
	}
	data, err = filepath.EvalSymlinks(data)
	if err != nil {
		return nil, err
	}
	db, err := sql.Open("sqlite", filepath.Join(data, "lanplayer.db"))
	if err != nil {
		return nil, err
	}
	// All statements are short. One connection keeps the PRAGMA settings consistent.
	db.SetMaxOpenConns(1)
	if _, err = db.Exec(schema); err != nil {
		db.Close()
		return nil, err
	}
	if err = migrate(db); err != nil {
		db.Close()
		return nil, err
	}
	s := &server{started: now(), db: db, data: data, ui: ui, network: localNetwork(port, local), tools: findTools(base)}
	s.playback = newPlaybackEngine(ctx, s.tools)
	s.config.load(s)
	s.scan = newScanner(ctx, s)
	return s, nil
}

func (s *server) close() {
	s.playback.close()
	s.scan.stop()
	s.db.Close()
}

func (s *server) handler() http.Handler {
	m := http.NewServeMux()
	m.HandleFunc("GET /api/session", s.session)
	m.HandleFunc("POST /api/register", s.register)
	m.HandleFunc("POST /api/login", s.login)
	m.HandleFunc("POST /api/logout", s.logout)
	m.HandleFunc("GET /api/home", s.home)
	m.HandleFunc("POST /api/libraries/{id}/unlock", s.unlock)
	m.HandleFunc("DELETE /api/libraries/{id}/unlock", s.unlock)
	m.HandleFunc("PUT /api/videos/{id}/favorite", s.videoRoute(s.favorite))
	m.HandleFunc("DELETE /api/videos/{id}/favorite", s.videoRoute(s.favorite))
	m.HandleFunc("POST /api/videos/{id}/activity", s.videoRoute(s.activity))
	m.HandleFunc("POST /api/idle", s.idle)
	m.HandleFunc("GET /api/admin/users", s.users)
	m.HandleFunc("POST /api/admin/users", s.saveUser)
	m.HandleFunc("PUT /api/admin/users/{id}", s.saveUser)
	m.HandleFunc("DELETE /api/admin/users/{id}", s.deleteUser)
	m.HandleFunc("PUT /api/admin/libraries/{id}", s.editLibrary)
	m.HandleFunc("PUT /api/admin/videos/{id}/metadata", s.editMetadata)
	m.HandleFunc("DELETE /api/admin/videos/{id}/metadata", s.editMetadata)
	m.HandleFunc("PUT /api/admin/videos/{id}/poster", s.uploadPoster)
	m.HandleFunc("DELETE /api/admin/videos/{id}/poster", s.uploadPoster)
	m.HandleFunc("GET /api/admin/overview", s.overview)
	m.HandleFunc("PUT /api/admin/config", s.configure)
	m.HandleFunc("POST /api/admin/cache", s.clearCache)
	m.HandleFunc("POST /api/admin/restart", s.restart)
	m.HandleFunc("PUT /api/admin/startup", s.startup)
	m.HandleFunc("GET /api/libraries", s.libraries)
	m.HandleFunc("GET /api/videos", s.videos)
	m.HandleFunc("GET /api/videos/{id}", s.videoRoute(s.detail))
	m.HandleFunc("GET /api/videos/{id}/stream", s.videoRoute(s.stream))
	m.HandleFunc("GET /api/videos/{id}/hvc1.mp4", s.videoRoute(s.hvc1Stream))
	m.HandleFunc("GET /api/videos/{id}/cover", s.videoRoute(s.cover))
	m.HandleFunc("GET /api/videos/{id}/playback", s.videoRoute(s.playbackInfo))
	m.HandleFunc("GET /api/videos/{id}/subtitles/{track}", s.videoRoute(s.subtitles))
	m.HandleFunc("GET /api/videos/{id}/preview", s.videoRoute(s.preview))
	m.HandleFunc("GET /api/videos/{id}/hls/{part}", s.videoRoute(s.hls))
	m.HandleFunc("POST /api/videos/{id}/progress", s.videoRoute(s.progress))
	m.HandleFunc("DELETE /api/videos/{id}/progress", s.videoRoute(s.forget))
	m.HandleFunc("GET /api/admin/status", s.status)
	m.HandleFunc("GET /api/admin/folders", s.folders)
	m.HandleFunc("POST /api/admin/libraries", s.addLibrary)
	m.HandleFunc("DELETE /api/admin/libraries/{id}", s.removeLibrary)
	m.HandleFunc("POST /api/admin/scan", s.rescan)
	m.HandleFunc("GET /api/admin/sessions", s.sessions)
	m.HandleFunc("DELETE /api/admin/sessions/{id}", s.revoke)
	m.HandleFunc("GET /api/admin/links", s.links)
	files := http.FileServerFS(s.ui)
	m.Handle("GET /assets/", files)
	m.Handle("GET /logo.svg", files)
	m.Handle("GET /{$}", files)
	return s.guard(m)
}

func reply(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if err := json.NewEncoder(w).Encode(v); err != nil {
		log.Print(err)
	}
}

func fail(w http.ResponseWriter, code int, msg string) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

func dbError(w http.ResponseWriter, err error) {
	if errors.Is(err, sql.ErrNoRows) {
		fail(w, 404, "内容已移除或不存在")
		return
	}
	log.Printf("数据库：%v", err)
	fail(w, 500, "读取或保存数据失败")
}

func body(w http.ResponseWriter, r *http.Request, dest any) bool {
	defer r.Body.Close()
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16<<10)).Decode(dest); err != nil {
		fail(w, 400, "请求内容不正确")
		return false
	}
	return true
}

func idOf(r *http.Request) int64 {
	id, _ := strconv.ParseInt(r.PathValue("id"), 10, 64)
	return id
}

func now() int64 { return time.Now().UnixMilli() }
