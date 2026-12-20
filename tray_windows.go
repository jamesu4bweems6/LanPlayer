package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	"image/png"
	"log"
	"strings"
	"time"
	"unsafe"

	"fyne.io/systray"
	"github.com/atotto/clipboard"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const startupKey = `Software\Microsoft\Windows\CurrentVersion\Run`
const startupName = "LanPlayer"

func (d *desktopService) startupCommand() string {
	return windows.ComposeCommandLine(append([]string{d.exe}, d.args(true)...))
}
func (d *desktopService) startupEnabled() bool {
	key, err := registry.OpenKey(registry.CURRENT_USER, startupKey, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	defer key.Close()
	value, _, err := key.GetStringValue(startupName)
	return err == nil && strings.EqualFold(value, d.startupCommand())
}
func (d *desktopService) setStartup(enabled bool) error {
	if !enabled && !d.startupEnabled() {
		return nil
	}
	key, _, err := registry.CreateKey(registry.CURRENT_USER, startupKey, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer key.Close()
	if enabled {
		return key.SetStringValue(startupName, d.startupCommand())
	}
	err = key.DeleteValue(startupName)
	if errors.Is(err, registry.ErrNotExist) {
		return nil
	}
	return err
}

// Only hide a standalone console owned by this process. A caller's terminal
// should remain visible when LanPlayer is started from PowerShell.
func hideOwnConsole() {
	kernel := windows.NewLazySystemDLL("kernel32.dll")
	var pids [2]uint32
	count, _, _ := kernel.NewProc("GetConsoleProcessList").Call(uintptr(unsafe.Pointer(&pids[0])), 2)
	if count != 1 || pids[0] != windows.GetCurrentProcessId() {
		return
	}
	hwnd, _, _ := kernel.NewProc("GetConsoleWindow").Call()
	if hwnd != 0 {
		windows.NewLazySystemDLL("user32.dll").NewProc("ShowWindow").Call(hwnd, 0)
	}
}

func trayIcon() []byte {
	img := image.NewNRGBA(image.Rect(0, 0, 64, 64))
	for y := 0; y < 64; y++ {
		for x := 0; x < 64; x++ {
			dy := max(32-y, y-32)
			if x >= 6 && x+dy*17/10 < 61 && dy < 29 {
				col := color.NRGBA{uint8(148 - y), uint8(234 - y/2), 99, 255}
				if x >= 22 && x+dy*17/10 < 45 {
					col = color.NRGBA{18, 37, 27, 255}
				}
				img.SetNRGBA(x, y, col)
			}
		}
	}
	var b bytes.Buffer
	_ = png.Encode(&b, img)
	header := []byte{0, 0, 1, 0, 1, 0, 64, 64, 0, 0, 1, 0, 32, 0, 0, 0, 0, 0, 22, 0, 0, 0}
	binary.LittleEndian.PutUint32(header[14:18], uint32(b.Len()))
	binary.LittleEndian.PutUint32(header[18:22], 22)
	return append(header, b.Bytes()...)
}

func runTray(ctx context.Context, s *server) {
	d := s.desktop
	open := func(suffix string) {
		if err := openBrowser(d.url + suffix); err != nil {
			log.Print(err)
		}
	}
	systray.SetOnTapped(func() { open("") })
	systray.Run(func() {
		systray.SetIcon(trayIcon())
		systray.SetTooltip("LanPlayer " + version + " · " + s.network.port)
		home := systray.AddMenuItem("打开 LanPlayer", "")
		admin := systray.AddMenuItem("管理后台", "")
		qr := systray.AddMenuItem("显示手机访问二维码", "")
		address := systray.AddMenuItem("复制局域网地址", "")
		links := s.network.urls()
		if len(links) == 0 {
			address.Disable()
		}
		systray.AddSeparator()
		scan := systray.AddMenuItem("重新扫描媒体库", "")
		startup := systray.AddMenuItemCheckbox("登录 Windows 时启动", "", d.startupEnabled())
		systray.AddSeparator()
		restart := systray.AddMenuItem("重启服务", "")
		exit := systray.AddMenuItem("退出程序", "")
		d.tray.Store(true)
		hideOwnConsole()
		ticker := time.NewTicker(2 * time.Second)
		defer ticker.Stop()
		refresh := func() {
			enabled := d.startupEnabled()
			if enabled != startup.Checked() {
				if enabled {
					startup.Check()
				} else {
					startup.Uncheck()
				}
			}
		}
		for {
			select {
			case <-home.ClickedCh:
				open("")
			case <-admin.ClickedCh:
				open("/#settings")
			case <-qr.ClickedCh:
				open("/#connect")
			case <-address.ClickedCh:
				if len(links) > 0 {
					if err := clipboard.WriteAll(links[0]); err != nil {
						log.Print(err)
					}
				}
			case <-scan.ClickedCh:
				s.scan.request()
			case <-startup.ClickedCh:
				if err := d.setStartup(!d.startupEnabled()); err != nil {
					log.Print(err)
					open("/#settings")
				}
				refresh()
			case <-ticker.C:
				refresh()
			case <-restart.ClickedCh:
				d.requestRestart()
			case <-exit.ClickedCh:
				d.cancel()
			case <-ctx.Done():
				systray.Quit()
				return
			}
		}
	}, func() { d.tray.Store(false); d.cancel() })
}
