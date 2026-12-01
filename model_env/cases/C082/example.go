package main
import "fmt"
func main() {
    name, err := member("/Notes/Annual/Report.txt", "/Notes")
    if err == nil { fmt.Println(*name) }
}
