//go:build !windows

package main

import (
	"context"
	"errors"
	"os/exec"
)

func quiet(*exec.Cmd)                           {}
func openBrowser(string) error                  { return nil }
func drives() []string                          { return []string{"/"} }
func (d *desktopService) startupEnabled() bool  { return false }
func (d *desktopService) setStartup(bool) error { return errors.New("仅支持 Windows") }
func runTray(context.Context, *server)          {}
