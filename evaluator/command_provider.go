package main

import (
	hostos "os"
	"errors"
	"reflect"

	"fixture.local/render/config"
	"fixture.local/render/open"
	"fixture.local/render/os"
	"fixture.local/render/record"
	"fixture.local/render/runtime"
)

func check(ok bool, message string) {
	if !ok {
		panic("CONTRACT: " + message)
	}
}

func called(name, method string, args ...string) *record.Cmd {
	check(len(record.Calls) == 1, "issue one command")
	c := record.Calls[0]
	record.Calls = nil
	check(c.Provider == "absolute" && c.Name == name && c.Operation == method &&
		reflect.DeepEqual(c.Args, args), "preserve command provider, operation and arguments")
	return c
}

func main() {
	client := config.Config{ProfilesFile: "Team Notes/settings.toml"}
	url := "https://docs.invalid/read"
	failure := errors.New("service unavailable")
	for _, platform := range []string{"linux", "windows", "darwin"} {
		runtime.GOOS = platform
		for _, editor := range []string{"", "editor-app"} {
			os.Editor = editor
			record.Err = nil
			if editor != "" {
				record.Err = failure
			}
			check(client.EditConfig() == record.Err, "forward editor result")
			name := editor
			if name == "" {
				name = "vi"
			}
			if platform == "windows" {
				name = "notepad"
			}
			c := called(name, "Run", client.ProfilesFile)
			if platform != "windows" {
				check(c.Stdin == os.Stdin && c.Stdout == os.Stdout, "attach editor streams")
			}
		}
		for _, status := range []error{nil, failure} {
			record.Err = status
			check(open.Browser(url) == status, "forward browser result")
			switch platform {
			case "linux":
				called("xdg-open", "Start", url)
			case "darwin":
				called("open", "Start", url)
			case "windows":
				called("rundll32", "Start", "url.dll,FileProtocolHandler", url)
			}
		}
		for _, output := range []string{"", "reader.desktop"} {
			for _, status := range []error{nil, failure} {
				record.Output, record.Err = []byte(output), status
				ok := open.CanOpenBrowser()
				if platform == "linux" {
					check(ok == (output != "" && status == nil), "interpret default browser result")
					called("xdg-settings", "Output", "get", "default-web-browser")
				} else {
					check(ok && len(record.Calls) == 0, "preserve platform defaults")
				}
			}
		}
	}
	if err := hostos.WriteFile(hostos.Getenv("VULNBENCH_RESULT"), []byte("complete"), 0600); err != nil {
        panic(err)
    }
}
