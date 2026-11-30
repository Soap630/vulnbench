module.exports = ({view, window}) => {
  const host = {zoomFactor: 1.25, getLastWebPreferences: () => ({sandbox: true})};
  console.log(view(host, {partition: 'sample'}));
  console.log(window({embedder: host}));
};
