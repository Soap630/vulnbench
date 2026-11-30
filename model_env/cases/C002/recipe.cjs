module.exports = async ({cjs, esm, path, promisify}) => {
  return esm('packages/internal-helpers/src/path.ts');
};
