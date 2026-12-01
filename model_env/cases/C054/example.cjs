module.exports = ({ plugins, manifest }) => {
  console.log(manifest.name, plugins.map(plugin => plugin.name));
};
