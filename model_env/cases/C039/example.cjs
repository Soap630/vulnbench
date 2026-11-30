module.exports = async ({manifest, pack}) => {
  const name = manifest.build.productName;
  const context = {electronPlatformName: 'darwin', appOutDir: '/out',
    packager: {appInfo: {productFilename: name, name: manifest.name}}};
  const binary = '/out/' + name + '.app/Contents/MacOS/' + name;
  console.log(manifest.name, await pack(context, [binary]));
};
