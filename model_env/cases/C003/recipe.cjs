module.exports = async ({cjs, esm, path, promisify}) => {
  return esm('src/path-reservations.ts', {process: {env: {}, platform: 'darwin'}}, {'node:path': {join: path.posix.join}});
};
