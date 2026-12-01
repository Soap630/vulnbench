def generate(root, platform):
    component = (root / "sdk/resource/host_id.go").read_text()
    return {
        "go.mod": "module fixture.local/hostid\n\ngo 1.20\n",
        "component.go": 'package main\nimport ("errors"; "strings")\n' + component,
    }
