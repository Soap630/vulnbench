use std::fmt::Write;
struct Config { enabled_protocol_handlers: Vec<String> }
struct Site { config: Config }
struct Args { site: Site }
#[derive(Default)] struct Output { value:String }
impl Output {fn set(&mut self,group:&str,key:&str,value:Option<String>){
    self.value=format!("{group}/{key}={}",value.unwrap_or_default());
}}
