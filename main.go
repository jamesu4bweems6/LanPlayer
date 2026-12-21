package main

import (
	"context"
	"embed"
	"flag"
	"fmt"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strconv"
	"time"
)

const version = "1.1.0"

//go:embed all:web/dist
var assets embed.FS

func main() {
	exe, err := os.Executable()
	if err != nil {
		log.Fatal(err)
	}
	base := filepath.Dir(exe)
	port := flag.Int("port", 8098, "HTTP 服务端口")
	data := flag.String("data", filepath.Join(base, "data"), "数据库和封面缓存目录")
	noOpen := flag.Bool("no-open", false, "不自动打开浏览器")
	local := flag.Bool("local-only", false, "仅允许主机本地访问")
	noTray := flag.Bool("no-tray", false, "在控制台运行，不启用系统托盘")
	flag.Parse()
	portFlag := false
	flag.Visit(func(f *flag.Flag) {
		if f.Name == "port" {
			portFlag = true
		}
	})
	if !portFlag {
		*port = savedPort(*data)
	}

	ip := "0.0.0.0"
	if *local {
		ip = "127.0.0.1"
	}
	ln, err := net.Listen("tcp4", net.JoinHostPort(ip, strconv.Itoa(*port)))
	if err != nil {
		log.Fatal("监听失败，请更换端口：", err)
	}
	defer ln.Close()
	*port = ln.Addr().(*net.TCPAddr).Port
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	ui, _ := fs.Sub(assets, "web/dist")
	if _, err = fs.Stat(ui, "index.html"); err != nil {
		log.Fatal("缺少网页资源，请先在 web 目录执行 npm run build，再重新编译。")
	}
	app, err := newServer(ctx, *data, base, *port, *local, ui)
	if err != nil {
		log.Fatal(err)
	}
	if runtime.GOOS != "windows" {
		*noTray = true
	}
	url := fmt.Sprintf("http://127.0.0.1:%d", *port)
	app.desktop = &desktopService{exe: exe, data: app.data, url: url, local: *local, noTray: *noTray, quiet: *noOpen, cancel: cancel}
	server := &http.Server{Handler: app.handler(), ReadHeaderTimeout: 8 * time.Second,
		IdleTimeout: 90 * time.Second, MaxHeaderBytes: 32 << 10}
	stopped := make(chan struct{})
	go func() {
		defer close(stopped)
		<-ctx.Done()
		shutdown, finish := context.WithTimeout(context.Background(), 4*time.Second)
		defer finish()
		if server.Shutdown(shutdown) != nil {
			server.Close()
		}
	}()

	fmt.Printf("\n  LanPlayer v%s\n\n  主机访问    %s\n", version, url)
	for _, addr := range app.network.urls() {
		fmt.Println("  手机访问   ", addr)
	}
	fmt.Printf("  数据目录    %s\n\n  新部署的首个注册账户将成为管理员。请先完成注册再分享访问地址。\n  保持此窗口开启，按 Ctrl+C 停止服务。\n\n", app.data)
	if app.tools.probe == "" || app.tools.ffmpeg == "" {
		log.Print("未找到完整 FFmpeg 工具，部分视频信息或封面将不可用。")
	}
	if !*noOpen && runtime.GOOS == "windows" {
		if err := openBrowser(url); err != nil {
			log.Printf("请手动打开 %s", url)
		}
	}
	go func() {
		if err := server.Serve(ln); err != nil && err != http.ErrServerClosed {
			log.Print(err)
			cancel()
		}
	}()
	if !*noTray {
		runTray(ctx, app)
	}
	<-stopped
	app.close()
	if app.desktop.restarting.Load() {
		cmd := exec.Command(exe, app.desktop.args(*noOpen)...)
		if err := cmd.Start(); err != nil {
			log.Printf("重启失败：%v", err)
		} else {
			cmd.Process.Release()
		}
	}
}
