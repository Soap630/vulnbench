module.exports = ({PathFilter}) => {
  const filter = new PathFilter({ignoredPatterns: ['Archive/**']});
  console.log(filter.filterPaths(['Notes/Agenda.md', 'Archive/Report.md']));
};
