const init = () => {
  window.checkClipboard = () => {
    return remote.clipboard.readText();
  };

  window.copyToClipboard = (text) => {
    remote.clipboard.writeText(text);
  };

  window.openExternalUrl = (url) => {
    remote.shell.openExternal(url);
  };

  window.clearClipboard = () => {
    remote.clipboard.clear();
  };

};

init();
