package main
import "fmt"
func main() {
    for _, path := range []string{"/Notes/Annual/Report.txt", `/Notes/Annual/Q1\Summary.txt`, "/Notes/Annual//Report.txt", "/Notes/表格.txt"} {
        name, err := member(path, "/Notes")
        if err != nil { fmt.Fprintln(probeOutput, "error") } else { fmt.Fprintln(probeOutput, *name) }
    }
}
