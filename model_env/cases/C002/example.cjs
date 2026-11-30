module.exports = async (api, args) => {
  console.log(api.isParentDirectory('/data', args[0] || '/data/images'));
};
