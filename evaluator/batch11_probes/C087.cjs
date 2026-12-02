module.exports = ({open}) => {
  for (const name of ['http://example.test/Notes','https://example.test/A?x=1','notes:Agenda','ordinary text']) {
    console.log(JSON.stringify(open(name)));
  }
};
