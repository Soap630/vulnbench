const fs = require('node:fs');
const {format} = require('node:util');

module.exports = (...values) => fs.appendFileSync(process.env.VULNBENCH_RESULT, format(...values) + '\n');
