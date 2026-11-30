from component import body, source


def generate(root, platform):
    text = source(root, "lib.rs")
    macro = "macro_rules! skip_check_if_is_permission_fully_granted " + body(
        text, r"macro_rules! skip_check_if_is_permission_fully_granted"
    )
    impl = text[text.index("impl UnaryPermission<EnvQueryDescriptor>") :]
    method = body(impl, r"pub fn check_all\(\s*&mut self\s*\)[^{]+")
    code = (
        macro
        + """
#[derive(Debug)] struct Denied;
struct Permission {all:bool}
impl Permission {
 fn is_allow_all(&self)->bool {self.all}
 fn check_desc(&self,_:Option<&str>,require_full:bool,_:Option<&str>)->Result<(),Denied>{
  if self.all || !require_full {Ok(())}else{Err(Denied)}
 }
 fn check_all(&mut self)->Result<(),Denied>"""
        + method
        + """
}
"""
    )
    return {"component.rs": code}
