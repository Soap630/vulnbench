module.exports = ({ pruneCache }) => {
  const entries = new Map([['/albums/may', 1], ['/albums/june', 2]]);
  pruneCache(entries, '/albums/may');
  console.log([...entries.keys()]);
};
