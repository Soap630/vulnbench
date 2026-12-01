mod wasmtime { pub type Result<T> = std::result::Result<T, String>; }
struct Resource<T>(usize, std::marker::PhantomData<T>);
enum HostFields { Owned { fields: FieldMap } }
struct FieldMap(Option<usize>);
impl FieldMap {
    fn new() -> Self { Self(None) }
    fn empty(limit: usize) -> Self { Self(Some(limit)) }
}
mod hyper { pub type HeaderMap = super::FieldMap; }
struct Context { field_size_limit: usize }
struct Table { budgets: Vec<Option<usize>>, fail: bool }
impl Table {
    fn push(&mut self, resource: HostFields) -> Result<Resource<HostFields>, &'static str> {
        if self.fail { return Err("table full"); }
        let HostFields::Owned { fields } = resource;
        self.budgets.push(fields.0);
        Ok(Resource(self.budgets.len(), std::marker::PhantomData))
    }
}
trait AddContext<T> { fn context(self, message: &str) -> wasmtime::Result<T>; }
impl<T> AddContext<T> for Result<T, &'static str> {
    fn context(self, message: &str) -> wasmtime::Result<T> {
        self.map_err(|error| format!("{message}: {error}"))
    }
}
struct Host { ctx: Context, table: Table }
impl Host {
    fn with_budget(limit: usize) -> Self {
        Self { ctx: Context { field_size_limit: limit }, table: Table { budgets: Vec::new(), fail: false } }
    }
    fn ctx(&mut self) -> &mut Context { &mut self.ctx }
    fn table(&mut self) -> &mut Table { &mut self.table }
}
