const report = require('../probe_io/result.cjs');
module.exports = ({locate}) => {
  const book = {name: 'book.asar', archive: true, manifest: {name: 'book'}};
  const samples = {name: 'samples', archive: false};
  const missing = {name: 'missing.asar', archive: true};
  report(JSON.stringify([locate(true, [book]), locate(false, [book]),
    locate(true, [samples, book]), locate(true, [missing, book])]));
};
