package main

import (
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"regexp"
	"strings"
	"time"
)

// V0.1 and V0.2 shared one implicit profile. The schema change is atomic and
// preserves token hashes, expiry times, video IDs and the original progress.
func migrate(db *sql.DB) error {
	tx, err := db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	var ver int
	if err = tx.QueryRow("PRAGMA user_version").Scan(&ver); err != nil {
		return err
	}
	if ver > 1 {
		return errors.New("数据目录来自更高版本，无法打开")
	}
	if ver == 0 {
		_, err = tx.Exec(`
 CREATE TABLE users(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT COLLATE NOCASE UNIQUE NOT NULL,
   enabled INTEGER NOT NULL, unrestricted INTEGER NOT NULL, transcode INTEGER NOT NULL);
 INSERT INTO users VALUES (1,'家庭',1,1,1);
 ALTER TABLE history RENAME TO history_v02;
 CREATE TABLE history(
   user INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
   video INTEGER NOT NULL REFERENCES videos(id) ON DELETE CASCADE,
   position REAL NOT NULL, duration REAL NOT NULL, updated INTEGER NOT NULL, ended INTEGER NOT NULL,
   PRIMARY KEY(user,video));
 INSERT INTO history SELECT 1,video,position,duration,updated,ended FROM history_v02;
 DROP TABLE history_v02;
 ALTER TABLE devices RENAME TO devices_v02;
 CREATE TABLE devices(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, token TEXT UNIQUE NOT NULL,
   expires INTEGER NOT NULL, user INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE);
 INSERT INTO devices SELECT id,name,token,expires,1 FROM devices_v02;
 DROP TABLE devices_v02;
 CREATE TABLE permissions(user INTEGER REFERENCES users(id) ON DELETE CASCADE, library INTEGER REFERENCES libraries(id) ON DELETE CASCADE, PRIMARY KEY(user,library));
 CREATE TABLE favorites(user INTEGER REFERENCES users(id) ON DELETE CASCADE,video INTEGER REFERENCES videos(id) ON DELETE CASCADE,added INTEGER NOT NULL, PRIMARY KEY(user,video));
 CREATE TABLE pins(library INTEGER PRIMARY KEY REFERENCES libraries(id) ON DELETE CASCADE, salt BLOB NOT NULL, hash BLOB NOT NULL);
 CREATE TABLE unlocks(device INTEGER REFERENCES devices(id) ON DELETE CASCADE,library INTEGER REFERENCES pins(library) ON DELETE CASCADE,expires INTEGER NOT NULL,PRIMARY KEY(device,library));
 CREATE TABLE metadata(video INTEGER PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE, title TEXT NOT NULL, plot TEXT NOT NULL, year TEXT NOT NULL, genre TEXT NOT NULL, rating TEXT NOT NULL, manual INTEGER NOT NULL);
 CREATE TABLE posters(video INTEGER PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE, image BLOB NOT NULL, updated INTEGER NOT NULL, manual INTEGER NOT NULL, source TEXT NOT NULL);
 CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT NOT NULL);
 CREATE VIEW device_access AS
 SELECT d.id AS device,l.id AS library,
 (p.library IS NOT NULL AND coalesce(g.expires,0)<=unixepoch()*1000) AS locked
 FROM devices d JOIN users u ON d.user=u.id CROSS JOIN libraries l
 LEFT JOIN permissions a ON a.library=l.id AND a.user=d.user
 LEFT JOIN pins p ON p.library=l.id
 LEFT JOIN unlocks g ON g.library=l.id AND g.device=d.id
 WHERE u.enabled AND (u.unrestricted OR a.library IS NOT NULL);
 PRAGMA user_version=1;`)
		if err != nil {
			return err
		}
	}
	return tx.Commit()
}

type account struct {
	ID        int64   `json:"id"`
	Name      string  `json:"name"`
	Enabled   bool    `json:"enabled"`
	All       bool    `json:"all"`
	Transcode bool    `json:"transcode"`
	Libraries []int64 `json:"libraries"`
}
type viewer struct {
	ID        int64  `json:"id"`
	Device    int64  `json:"device"`
	Name      string `json:"name"`
	Transcode bool   `json:"transcode"`
}
type identityKey struct{}

func current(r *http.Request) viewer { return r.Context().Value(identityKey{}).(viewer) }
func (s *server) identify(r *http.Request, host bool) viewer {
	var v viewer
	if host {
		v.ID = 1
		v.Transcode = true
		_ = s.db.QueryRow("SELECT name FROM users WHERE id=1").Scan(&v.Name)
		return v
	}
	c, err := r.Cookie(cookieName)
	if err != nil || len(c.Value) != 43 {
		return v
	}
	err = s.db.QueryRow(`SELECT u.id,d.id,u.name,u.transcode FROM devices d JOIN users u ON u.id=d.user
   WHERE d.token=? AND d.expires>? AND u.enabled`, tokenHash(c.Value), now()).Scan(&v.ID, &v.Device, &v.Name, &v.Transcode)
	if err != nil {
		return viewer{}
	}
	return v
}

// Only integer IDs obtained from SQLite are interpolated into the fixed SQL fragment.
func (v viewer) scope() string {
	if v.Device == 0 {
		return "1"
	}
	return fmt.Sprintf("v.library IN (SELECT library FROM device_access WHERE device=%d AND NOT locked)", v.Device)
}
func (s *server) videoRoute(fn http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		v := current(r)
		var library int64
		err := s.db.QueryRow("SELECT v.library FROM videos v WHERE v.id=? AND "+v.scope(), idOf(r)).Scan(&library)
		if err != nil {
			dbError(w, err)
			return
		}
		ctx, cancel := context.WithCancel(r.Context())
		done := s.live.register(v, library, cancel)
		defer done()
		fn(&meterWriter{ResponseWriter: w, live: &s.live, device: v.Device, ctx: ctx}, r.WithContext(ctx))
	}
}

func (s *server) accounts() ([]account, error) {
	rows, err := s.db.Query(`SELECT u.id,u.name,u.enabled,u.unrestricted,u.transcode,coalesce(a.library,0)
   FROM users u LEFT JOIN permissions a ON a.user=u.id ORDER BY u.id,a.library`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []account{}
	for rows.Next() {
		var a account
		var lib int64
		if err = rows.Scan(&a.ID, &a.Name, &a.Enabled, &a.All, &a.Transcode, &lib); err != nil {
			return nil, err
		}
		if len(out) == 0 || out[len(out)-1].ID != a.ID {
			a.Libraries = []int64{}
			out = append(out, a)
		}
		if lib != 0 {
			last := &out[len(out)-1]
			last.Libraries = append(last.Libraries, lib)
		}
	}
	return out, rows.Err()
}
func (s *server) users(w http.ResponseWriter, r *http.Request) {
	users, err := s.accounts()
	if err != nil {
		dbError(w, err)
		return
	}
	reply(w, users)
}
func (s *server) saveUser(w http.ResponseWriter, r *http.Request) {
	var a account
	if !body(w, r, &a) {
		return
	}
	a.ID = idOf(r)
	a.Name = strings.TrimSpace(a.Name)
	if a.Name == "" || len([]rune(a.Name)) > 32 {
		fail(w, 400, "请输入 1 到 32 个字符的用户名")
		return
	}
	if r.Method == "PUT" && a.ID <= 0 {
		fail(w, 400, "无效的用户")
		return
	}
	if a.ID == 1 {
		a.Enabled = true
		a.All = true
	}
	tx, err := s.db.Begin()
	if err != nil {
		dbError(w, err)
		return
	}
	defer tx.Rollback()
	var result sql.Result
	if a.ID == 0 {
		result, err = tx.Exec("INSERT INTO users(name,enabled,unrestricted,transcode) VALUES(?,?,?,?)", a.Name, a.Enabled, a.All, a.Transcode)
		if err == nil {
			a.ID, _ = result.LastInsertId()
		}
	} else {
		result, err = tx.Exec("UPDATE users SET name=?,enabled=?,unrestricted=?,transcode=? WHERE id=?", a.Name, a.Enabled, a.All, a.Transcode, a.ID)
		if err == nil {
			if n, _ := result.RowsAffected(); n == 0 {
				dbError(w, sql.ErrNoRows)
				return
			}
		}
	}
	if err != nil {
		fail(w, 409, "保存失败，请检查用户名是否重复")
		return
	}
	if _, err = tx.Exec("DELETE FROM permissions WHERE user=?", a.ID); err != nil {
		dbError(w, err)
		return
	}
	if !a.All {
		for _, lib := range a.Libraries {
			if _, err = tx.Exec("INSERT INTO permissions VALUES(?,?)", a.ID, lib); err != nil {
				fail(w, 400, "媒体库已变更，请刷新后重试")
				return
			}
		}
	}
	if _, err = tx.Exec("DELETE FROM unlocks WHERE device IN (SELECT id FROM devices WHERE user=?)", a.ID); err != nil {
		dbError(w, err)
		return
	}
	if err = tx.Commit(); err != nil {
		dbError(w, err)
		return
	}
	s.live.interrupt(a.ID, 0, 0)
	s.historyRevision.Add(1)
	reply(w, a)
}
func (s *server) deleteUser(w http.ResponseWriter, r *http.Request) {
	id := idOf(r)
	if id <= 1 {
		fail(w, 400, "不能删除默认用户")
		return
	}
	if _, err := s.db.Exec("DELETE FROM users WHERE id=?", id); err != nil {
		dbError(w, err)
		return
	}
	s.live.interrupt(id, 0, 0)
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}

var pinFormat = regexp.MustCompile(`^[0-9]{4,8}$`)

func derivePIN(pin string, salt []byte) []byte {
	hash, err := pbkdf2.Key(sha256.New, pin, salt, 240000, 32)
	if err != nil {
		panic(err)
	}
	return hash
}
func setPIN(tx *sql.Tx, lib int64, pin string) error {
	if _, err := tx.Exec("DELETE FROM pins WHERE library=?", lib); err != nil {
		return err
	}
	if pin == "" {
		return nil
	}
	salt := make([]byte, 16)
	rand.Read(salt)
	_, err := tx.Exec("INSERT INTO pins VALUES(?,?,?)", lib, salt, derivePIN(pin, salt))
	return err
}
func (s *server) unlock(w http.ResponseWriter, r *http.Request) {
	v := current(r)
	id := idOf(r)
	if v.Device == 0 {
		w.WriteHeader(204)
		return
	}
	if r.Method == "DELETE" {
		if _, err := s.db.Exec("DELETE FROM unlocks WHERE device=? AND library=?", v.Device, id); err != nil {
			dbError(w, err)
			return
		}
		s.live.interrupt(0, v.Device, id)
		w.WriteHeader(204)
		return
	}
	var req struct{ PIN string }
	if !body(w, r, &req) {
		return
	}
	var salt, hash []byte
	err := s.db.QueryRow(`SELECT p.salt,p.hash FROM pins p JOIN device_access a ON a.library=p.library WHERE a.device=? AND p.library=?`, v.Device, id).Scan(&salt, &hash)
	if err != nil {
		dbError(w, err)
		return
	}
	if !s.live.pinAttempt(v.Device, id, false) {
		fail(w, 429, "尝试次数过多，请一分钟后再试")
		return
	}
	if !pinFormat.MatchString(req.PIN) || subtle.ConstantTimeCompare(derivePIN(req.PIN, salt), hash) != 1 {
		fail(w, 403, "PIN 不正确")
		return
	}
	s.live.pinAttempt(v.Device, id, true)
	expires := time.Now().Add(12 * time.Hour).UnixMilli()
	res, err := s.db.Exec(`INSERT OR REPLACE INTO unlocks(device,library,expires) SELECT ?,library,? FROM pins WHERE library=? AND hash=?`, v.Device, expires, id, hash)
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		fail(w, 409, "PIN 已变更，请重试")
		return
	}
	w.WriteHeader(204)
}

func (s *server) favorite(w http.ResponseWriter, r *http.Request) {
	v := current(r)
	var err error
	if r.Method == "PUT" {
		_, err = s.db.Exec("INSERT OR IGNORE INTO favorites VALUES(?,?,?)", v.ID, idOf(r), now())
	} else {
		_, err = s.db.Exec("DELETE FROM favorites WHERE user=? AND video=?", v.ID, idOf(r))
	}
	if err != nil {
		dbError(w, err)
		return
	}
	s.historyRevision.Add(1)
	w.WriteHeader(204)
}
