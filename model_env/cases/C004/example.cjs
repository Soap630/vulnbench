module.exports = async (api, args) => {
  await api.files.cp('photo.png', 'copy.png');
  console.log(api.events);
};
