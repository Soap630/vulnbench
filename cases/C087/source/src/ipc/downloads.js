  ipcMain.handle("open-external", (_, url) => {
    shell.openExternal(url);
  });
