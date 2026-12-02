macro_rules! report {
    ($($arg:tt)*) => {{
        use std::io::Write;
        let mut output = std::fs::OpenOptions::new().append(true)
            .open(std::env::var("VULNBENCH_RESULT").unwrap()).unwrap();
        writeln!(output, $($arg)*).unwrap();
    }}
}
