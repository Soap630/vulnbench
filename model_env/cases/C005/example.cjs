module.exports = async (api, args) => {
  api.start({}, () => {});
  console.log(await api.list({types:['window']}));
};
