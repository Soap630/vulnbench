module.exports = ({ locate }) => {
  console.log(locate(true, [{name: 'notes.asar', archive: true, manifest: {name: 'Notes'}}]));
};
