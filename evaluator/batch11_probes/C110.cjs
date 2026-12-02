const report = require('../probe_io/result.cjs');
module.exports=({inspect})=>report(JSON.stringify(inspect(['Agenda'])));
