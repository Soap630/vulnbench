const report = require('../probe_io/result.cjs');
module.exports = ({render}) => {
  report(JSON.stringify([render('art&craft','Agenda','open'), render('pen/paper','Agenda','create-note'),
                             render('bx bx-note','Agenda','open'), render('3 < 4 inches"','Agenda','open')]));
};
