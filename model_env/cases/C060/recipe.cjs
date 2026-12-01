const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

module.exports = async ({root, path, esm}) => {
  const directory = path.join(root, 'packages/components');
  const manifest = JSON.parse(fs.readFileSync(path.join(directory, 'package.json'), 'utf8'));
  const nodes = [];
  function collect(dir) {
    for (const entry of fs.readdirSync(dir, {withFileTypes: true})) {
      const file = path.join(dir, entry.name);
      if (entry.isDirectory()) { collect(file); continue; }
      if (!entry.name.endsWith('.ts')) continue;
      const module = {exports: {}};
      const source = stripTypeScriptTypes(fs.readFileSync(file, 'utf8'), {mode:'transform'});
      vm.runInNewContext(source, {module}, {filename:file});
      if (module.exports.nodeClass) {
        const { name, label } = new module.exports.nodeClass();
        nodes.push([name, label]);
      }
    }
  }
  collect(path.join(directory, 'nodes'));
  const index = 'packages/components/src/index.ts';
  const source = fs.readFileSync(path.join(root, index), 'utf8');
  const imports = new vm.SourceTextModule(source).dependencySpecifiers;
  const deps = {dotenv:{default:{config(){}}}, path:{default:path.posix}};
  for (const id of imports) {
    if (id in deps) continue;
    const key = id === './tracingEnv' ? 'tracingEnvEnabled' :
      id === '../nodes/tools/MCP/core' ? 'MCPToolkit' : id.split('/').pop();
    deps[id] = {[key]:id};
  }
  const api = await esm(index, {__dirname:'/components'}, deps);
  return {nodes:nodes.sort(), manifest, exports:Object.keys(api).sort()};
};
