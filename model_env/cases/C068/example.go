package main

import "fmt"

func main() {
    reader := hostIDReaderBSD{readFile: func(string) (string, error) { return " notes \n", nil }}
    id, err := reader.read()
    fmt.Println(id, err)
}
