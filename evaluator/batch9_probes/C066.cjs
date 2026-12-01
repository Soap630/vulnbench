module.exports = async ({packageFor}) => {
  for (const platform of ['darwin', 'mas', 'win32', 'linux']) {
    console.log(JSON.stringify(await packageFor(platform, '/Build Output/' + platform)));
  }
};
