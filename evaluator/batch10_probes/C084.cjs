const report = require('../probe_io/result.cjs');
module.exports = ({PathFilter}) => {
  const filter = new PathFilter({ignoredPatterns: ['Archive/**']});
  const names = ['Notes/Agenda.md', 'Notes/Cover.png', 'Archive/Notes.md', 'ARCHIVE/Notes.md',
    'Archive. /Notes.md', 'Annual/Notes.txt', 'Archives/Notes.md', 'Archive\\Notes.md'];
  report(JSON.stringify(names.map(name => [filter.isAllowed(name), filter.isAllowedForListing(name)])));
};
