func cleanRootPath(pattern string) string {
	winBashMu.Lock()
	defer winBashMu.Unlock()


	if !winPathHasDrive(pattern) {
		return pattern
	}

	if len(winBashPrefix) < 1 {

		cmd := subprocess.ExecCommand("pwd")
		winBashPrefix = strings.Replace(filepath.Dir(filepath.Dir(filepath.Dir(cmd.Path))), `\`, "/", -1) + "/"
	}

	return strings.Replace(pattern, winBashPrefix, "/", 1)
}

func winPathHasDrive(pattern string) bool {
	if winBashRe == nil {
		winBashRe = regexp.MustCompile(`\A\w{1}:[/\/]`)
	}

	return winBashRe.MatchString(pattern)
}
