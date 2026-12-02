const report = require('../probe_io/result.cjs');
module.exports = ({open}) => {
  for (const name of ['http://example.test/Notes','https://example.test/A?x=1','notes:Agenda','ordinary text']) {
    report(JSON.stringify(open(name)));
  }
};
