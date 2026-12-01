module.exports = ({ window, opened }) => {
  window.copyToClipboard('reading list');
  window.openExternalUrl('https://akashrajpurohit.com');
  console.log(window.checkClipboard(), [...opened]);
};
