const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const {EventEmitter} = require('node:events');
  const register = vm.runInNewContext(stripTypeScriptTypes('(function () {' + source('lib/browser/api/web-contents.ts') + '})', {mode: 'transform'}));
  return {select(withApp) {
    const emitter = new EventEmitter();
    register.call(emitter);
    const events = [];
    if (withApp) emitter.on('select-bluetooth-device', (_event, devices, done) => done(devices[0]));
    emitter.emit('select-bluetooth-device', {preventDefault: () => events.push('cancel')}, ['Desk'], name => events.push(name));
    return events;
  }};
};
