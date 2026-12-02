const report = require('../probe_io/result.cjs');
module.exports = ({nodes, manifest, exports}) => report(JSON.stringify({nodes, manifest, exports}));
