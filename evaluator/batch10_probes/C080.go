package main
import "fmt"
func main() {
    for _, name := range []string{"Office/Agenda.txt", "Office\\Cover.png", "Notes/Cafe\u0301.txt"} {
        normalized = nil
        a, b, c := direct(name), form(header{name}), index(header{name})
        fmt.Printf("%s|%s|%s|%v\n", a, b, c, normalized)
    }
}
