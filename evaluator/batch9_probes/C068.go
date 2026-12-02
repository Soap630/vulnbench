package main

import (
    "errors"
    "fmt"
    "strings"
)

func main() {
    for _, mode := range []string{"file", "fallback", "unavailable"} {
        var calls []string
        reader := hostIDReaderBSD{
            readFile: func(path string) (string, error) {
                calls = append(calls, path)
                if mode == "file" { return " A17\n", nil }
                return "", errors.New("no file")
            },
            execCommand: func(path string, args ...string) (string, error) {
                calls = append(calls, path+" "+strings.Join(args, " "))
                if mode == "fallback" { return "\tB28 ", nil }
                return "", errors.New("unavailable")
            },
        }
        id, err := reader.read()
        fmt.Fprintf(probeOutput, "%s|%v|%s\n", id, err, strings.Join(calls, ","))
    }
}
