package main

import (
	"fixture.local/render/config"
	"fixture.local/render/record"
	"fmt"
)

func main() {
	client := config.Config{ProfilesFile: "settings.toml"}
	if err := client.EditConfig(); err != nil {
		panic(err)
	}
	fmt.Println(record.Calls[0].Name)
}
