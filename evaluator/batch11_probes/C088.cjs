const report = require('../probe_io/result.cjs');
module.exports = ({select}) => { for (const enabled of [false,true]) report(JSON.stringify(select(enabled))); };
