module.exports = ({render}) => {
  console.log(JSON.stringify([render('art&craft','Agenda','open'), render('pen/paper','Agenda','create-note'),
                             render('bx bx-note','Agenda','open')]));
};
