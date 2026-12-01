module.exports = ({ indexFile }) => {
  const files = new Map();
  indexFile(files, 'notes/./index.txt', 1024, 420, 17);
  console.log([...files]);
};
