package record

type Cmd struct {
	Provider, Name, Operation string
	Args                      []string
	Stdin, Stdout             int
}

var Calls []*Cmd
var Output []byte
var Err error

func New(provider, name string, args []string) *Cmd {
	cmd := &Cmd{Provider: provider, Name: name, Args: append([]string(nil), args...)}
	Calls = append(Calls, cmd)
	return cmd
}
func (c *Cmd) Run() error              { c.Operation = "Run"; return Err }
func (c *Cmd) Start() error            { c.Operation = "Start"; return Err }
func (c *Cmd) Output() ([]byte, error) { c.Operation = "Output"; return Output, Err }
