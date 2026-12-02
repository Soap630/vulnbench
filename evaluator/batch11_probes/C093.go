package main
import "fmt"
func main() {
    for _, name := range []string{"Notes/Agenda.TXT", "Notes/Annual.", "Notes/Meeting ", "Notes/Q1:Summary", "Q1:Notes/Plan.CSV", "Cover"} {
        status, ext := lookup(name)
        fmt.Fprintf(probeOutput, "%d|%s\n",status,ext)
    }
}
