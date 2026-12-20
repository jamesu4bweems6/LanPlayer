//go:build !windows

package main

import "os/exec"

func quiet(*exec.Cmd)          {}
func openBrowser(string) error { return nil }
func drives() []string         { return []string{"/"} }
