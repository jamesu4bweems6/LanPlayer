package main

import (
	"context"
	"fmt"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/fsnotify/fsnotify"
)

type scanState struct {
	Running  bool   `json:"running"`
	Library  string `json:"library"`
	Done     int    `json:"done"`
	Total    int    `json:"total"`
	Revision int64  `json:"revision"`
}
type scanner struct {
	*server
	ctx      context.Context
	cancel   context.CancelFunc
	watcher  *fsnotify.Watcher
	wg       sync.WaitGroup
	kick     chan struct{}
	mu       sync.Mutex
	progress scanState
}

func newScanner(parent context.Context, s *server) *scanner {
	ctx, cancel := context.WithCancel(parent)
	a := &scanner{server: s, ctx: ctx, cancel: cancel, kick: make(chan struct{}, 1)}
	w, err := fsnotify.NewWatcher()
	if err == nil {
		a.watcher = w
		a.wg.Go(a.watch)
	} else {
		log.Print("目录监听不可用，改用定时扫描：", err)
	}
	a.request()
	a.wg.Go(a.run)
	return a
}
func (a *scanner) stop() {
	a.cancel()
	a.wg.Wait()
	if a.watcher != nil {
		a.watcher.Close()
	}
}
func (a *scanner) request() {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.progress.Running = true
	select {
	case a.kick <- struct{}{}:
	default:
	}
}
func (a *scanner) state() scanState {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.progress
}
func (a *scanner) watch() {
	timer := time.NewTimer(time.Hour)
	timer.Stop()
	defer timer.Stop()
	for {
		select {
		case <-a.ctx.Done():
			return
		case event, ok := <-a.watcher.Events:
			if !ok {
				return
			}
			if event.Op&(fsnotify.Create|fsnotify.Write|fsnotify.Rename|fsnotify.Remove) != 0 && !inside(a.data, event.Name) {
				timer.Reset(1700 * time.Millisecond)
			}
		case err, ok := <-a.watcher.Errors:
			if !ok {
				return
			}
			log.Printf("目录监听：%v", err)
			timer.Reset(3 * time.Second)
		case <-timer.C:
			a.request()
		}
	}
}

func (a *scanner) run() {
	ticker := time.NewTicker(10 * time.Minute)
	defer ticker.Stop()
	for {
		select {
		case <-a.ctx.Done():
			return
		case <-ticker.C:
			a.request()
			continue
		case <-a.kick:
		}
		libs, err := a.listLibraries(true)
		if err == nil {
			dirs := map[string]bool{}
			cached := a.cachedCovers()
			for _, l := range libs {
				if a.ctx.Err() != nil {
					return
				}
				a.mu.Lock()
				a.progress.Library = l.Name
				a.progress.Done = 0
				a.progress.Total = 0
				a.mu.Unlock()
				issue, err := a.scanLibrary(l, dirs, cached)
				if a.ctx.Err() != nil {
					return
				}
				if err != nil {
					log.Printf("扫描 %s：%v", l.Name, err)
					issue = "目录暂时不可用或扫描失败，已保留原有索引"
				}
				if _, err = a.db.Exec("UPDATE libraries SET scanned=?,issue=? WHERE id=?", now(), issue, l.ID); err != nil {
					log.Print(err)
				}
			}
			a.syncWatch(dirs)
			a.cleanCovers()
		} else {
			log.Print(err)
		}
		a.mu.Lock()
		a.progress = scanState{Running: len(a.kick) > 0, Revision: now()}
		a.mu.Unlock()
	}
}

func (a *scanner) syncWatch(dirs map[string]bool) {
	if a.watcher == nil {
		return
	}
	for _, path := range a.watcher.WatchList() {
		if !dirs[path] {
			_ = a.watcher.Remove(path)
		}
		delete(dirs, path)
	}
	for path := range dirs {
		if a.ctx.Err() != nil {
			return
		}
		if err := a.watcher.Add(path); err != nil {
			log.Println("监听失败：", err)
		}
	}
}

type entry struct {
	id             int64
	file           string
	size, modified int64
	inspected      int
	cover          int64
}

// Index names first so that large libraries are browsable during thumbnail generation.
func (a *scanner) scanLibrary(l library, dirs, cached map[string]bool) (string, error) {
	var found []entry
	extras := sidecars{}
	skipped := 0
	err := filepath.WalkDir(l.Root, func(path string, d fs.DirEntry, err error) error {
		if a.ctx.Err() != nil {
			return a.ctx.Err()
		}
		if err != nil {
			if path == l.Root {
				return err
			}
			skipped++
			return nil
		}
		if path == l.Root && !d.IsDir() {
			return fs.ErrInvalid
		}
		if d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		if d.IsDir() {
			if strings.EqualFold(path, a.data) || d.Name() == "$RECYCLE.BIN" || d.Name() == "System Volume Information" {
				return fs.SkipDir
			}
			if len(dirs) < 1500 {
				dirs[path] = true
			}
			return nil
		}
		if !d.Type().IsRegular() {
			return nil
		}
		if mediaType(path) == "" {
			switch strings.ToLower(filepath.Ext(path)) {
			case ".json", ".nfo", ".jpg", ".jpeg", ".png", ".webp":
				if rel, e := filepath.Rel(l.Root, path); e == nil {
					file := filepath.ToSlash(rel)
					extras[strings.ToLower(file)] = file
				}
			}
			return nil
		}
		info, err := d.Info()
		if err != nil {
			skipped++
			return nil
		}
		rel, err := filepath.Rel(l.Root, path)
		if err != nil {
			return err
		}
		found = append(found, entry{file: filepath.ToSlash(rel), size: info.Size(), modified: info.ModTime().UnixNano()})
		return nil
	})
	if err != nil {
		return "", err
	}
	work, err := a.index(l, found, skipped == 0, cached)
	if err != nil {
		return "", err
	}
	if err = a.importMetadata(l, found, extras); err != nil {
		return "", err
	}
	a.mu.Lock()
	a.progress.Total = len(work)
	a.mu.Unlock()
	for i, e := range work {
		if a.ctx.Err() != nil {
			return "", a.ctx.Err()
		}
		var exists int
		if err := a.db.QueryRow("SELECT 1 FROM videos WHERE id=?", e.id).Scan(&exists); err != nil {
			return "", err
		}
		meta := a.tools.inspect(a.ctx, filepath.Join(l.Root, filepath.FromSlash(e.file)))
		if a.ctx.Err() != nil {
			return "", a.ctx.Err()
		}
		cover := e.cover
		if len(meta.image) > 0 {
			cover = now()
			if err := os.WriteFile(a.coverPath(e.id, cover), meta.image, 0600); err != nil {
				cover = 0
				log.Print(err)
			}
		}
		_, err = a.db.Exec(`UPDATE videos SET
			duration=coalesce(nullif(?,0),duration),width=coalesce(nullif(?,0),width),height=coalesce(nullif(?,0),height),
			codec=coalesce(nullif(?,''),codec),audio=coalesce(nullif(?,''),audio),cover=?,inspected=? WHERE id=?`,
			meta.duration, meta.width, meta.height, meta.codec, meta.audio, cover, e.inspected|a.tools.mask(), e.id)
		if err != nil {
			return "", err
		}
		a.mu.Lock()
		a.progress.Done = i + 1
		a.mu.Unlock()
	}
	if skipped > 0 {
		return fmt.Sprintf("%d 个目录或文件不可访问，未清除旧索引", skipped), nil
	}
	return "", nil
}

func (a *scanner) index(l library, files []entry, prune bool, cached map[string]bool) ([]entry, error) {
	old := map[string]entry{}
	rows, err := a.db.Query("SELECT id,file,size,modified,inspected,cover FROM videos WHERE library=?", l.ID)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var e entry
		if err = rows.Scan(&e.id, &e.file, &e.size, &e.modified, &e.inspected, &e.cover); err != nil {
			rows.Close()
			return nil, err
		}
		old[e.file] = e
	}
	if err = rows.Err(); err != nil {
		return nil, err
	}
	tx, err := a.db.BeginTx(a.ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	var work []entry
	for i, f := range files {
		prev, ok := old[f.file]
		delete(old, f.file)
		switch {
		case !ok:
			dir, file := filepath.Split(filepath.FromSlash(f.file))
			folder := strings.TrimSuffix(filepath.ToSlash(dir), "/")
			title := strings.TrimSuffix(file, filepath.Ext(file))
			res, err := tx.Exec(`INSERT INTO videos(library,file,title,folder,size,modified,added) VALUES(?,?,?,?,?,?,?)`,
				l.ID, f.file, title, folder, f.size, f.modified, now())
			if err != nil {
				return nil, err
			}
			f.id, _ = res.LastInsertId()
		case f.size != prev.size || f.modified != prev.modified:
			f.id = prev.id
			if _, err = tx.Exec("DELETE FROM history WHERE video=?", f.id); err != nil {
				return nil, err
			}
			if _, err = tx.Exec("UPDATE videos SET size=?,modified=?,duration=0,width=0,height=0,codec='',audio='',cover=0,inspected=0 WHERE id=?", f.size, f.modified, f.id); err != nil {
				return nil, err
			}
		default:
			f = prev
		}
		files[i].id = f.id
		if f.cover > 0 && cached != nil && !cached[filepath.Base(a.coverPath(f.id, f.cover))] {
			f.cover = 0
			f.inspected &^= 2
		}
		if a.tools.mask()&^f.inspected != 0 {
			work = append(work, f)
		}
	}
	if prune {
		for _, e := range old {
			if _, err = tx.Exec("DELETE FROM videos WHERE id=?", e.id); err != nil {
				return nil, err
			}
		}
	}
	return work, tx.Commit()
}

func (s *server) coverPath(id, stamp int64) string {
	return filepath.Join(s.data, "covers", fmt.Sprintf("%d-%d.jpg", id, stamp))
}

func (a *scanner) cachedCovers() map[string]bool {
	root := filepath.Join(a.data, "covers")
	if err := os.MkdirAll(root, 0700); err != nil {
		return nil
	}
	files, err := os.ReadDir(root)
	if err != nil {
		return nil
	}
	cached := make(map[string]bool, len(files))
	for _, file := range files {
		if file.Type().IsRegular() {
			cached[file.Name()] = true
		}
	}
	return cached
}

func (a *scanner) cleanCovers() {
	rows, err := a.db.Query("SELECT id,cover FROM videos WHERE cover>0")
	if err != nil {
		return
	}
	defer rows.Close()
	keep := map[string]bool{}
	for rows.Next() {
		var id, stamp int64
		if rows.Scan(&id, &stamp) != nil {
			return
		}
		keep[filepath.Base(a.coverPath(id, stamp))] = true
	}
	if rows.Err() != nil {
		return
	}
	root := filepath.Join(a.data, "covers")
	files, _ := os.ReadDir(root)
	for _, f := range files {
		if keep[f.Name()] || !f.Type().IsRegular() || filepath.Ext(f.Name()) != ".jpg" {
			continue
		}
		id, stamp, ok := strings.Cut(strings.TrimSuffix(f.Name(), ".jpg"), "-")
		_, e1 := strconv.ParseInt(id, 10, 64)
		_, e2 := strconv.ParseInt(stamp, 10, 64)
		if ok && e1 == nil && e2 == nil {
			_ = os.Remove(filepath.Join(root, f.Name()))
		}
	}
}
