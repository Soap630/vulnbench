package main

import "os"

var probeOutput = openProbeOutput()

func openProbeOutput() *os.File {
    file, err := os.OpenFile(os.Getenv("VULNBENCH_RESULT"), os.O_WRONLY|os.O_APPEND, 0600)
    if err != nil {
        panic(err)
    }
    return file
}
