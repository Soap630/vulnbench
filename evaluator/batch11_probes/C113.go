package main
import ("fmt"; subprocess "fixture.local/git/sp")
func main(){
    for _, available := range []bool{false,true,true}{
        subprocess.Available=available
        fmt.Printf("%s|%d\n",cleanRootPath("C:/Tools/Notes"),subprocess.Lookups)
    }
    fmt.Printf("%s|%d\n",cleanRootPath("Agenda"),subprocess.Lookups)
}
