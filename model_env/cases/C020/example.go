package main
import ("fmt"; "probe.test/exec")
func main() {
    repo, err := NewRepository("demo")
    if err!=nil { panic(err) }
    fmt.Println(repo.gitCommand("status").Args, exec.Paths)
}
