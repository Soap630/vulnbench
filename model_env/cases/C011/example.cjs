module.exports = async (api, args) => {
  api.open('https://example.invalid');
  console.log(api.events);
};
