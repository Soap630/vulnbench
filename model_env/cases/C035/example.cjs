module.exports = ({mergeOptions}) => {
  const parent = {width: 800, webPreferences: {defaultFontSize: 16}};
  console.log(mergeOptions({width: 640}, parent));
};
