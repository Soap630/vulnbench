module.exports = ({select}) => { for (const enabled of [false,true]) console.log(JSON.stringify(select(enabled))); };
