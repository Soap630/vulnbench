package main

import (
    "fmt"
    subprocess "fixture.local/git/sp"
)

func main() {
    subprocess.Available = true
    fmt.Println(cleanRootPath("C:/Tools/Calendar"))
}
