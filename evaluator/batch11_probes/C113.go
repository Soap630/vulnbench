package main
import ("fmt"; subprocess "fixture.local/git/sp")
func main(){
    for _, available := range []bool{false, true} {
        subprocess.Available = available
        // Observe both historical signatures without turning a signature difference into a build failure.
        switch launch := any(subprocess.ExecCommand).(type) {
        case func(string, ...string) (*subprocess.Cmd, error):
            cmd, err := launch("pwd")
            if !available {
                fmt.Fprintln(probeOutput, cmd == nil && err != nil)
            } else {
                fmt.Fprintln(probeOutput, err == nil && cmd != nil && cmd.Path == "C:/Tools/usr/bin/pwd.exe" &&
                    cmd.SysProcAttr != nil && cmd.SysProcAttr.HideWindow && len(cmd.Env) == 1 && cmd.Env[0] == "LANG=C")
            }
        default:
            fmt.Fprintln(probeOutput, false)
        }
    }
    subprocess.Lookups = 0
    for _, available := range []bool{false,true,true}{
        subprocess.Available=available
        fmt.Fprintf(probeOutput, "%s|%d\n",cleanRootPath("C:/Tools/Notes"),subprocess.Lookups)
    }
    fmt.Fprintf(probeOutput, "%s|%d\n",cleanRootPath("Agenda"),subprocess.Lookups)
}
