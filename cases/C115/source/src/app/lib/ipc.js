  ipcMain.on('sync-func', (event, { name, args }) => {
    event.returnValue = ipcSyncFuncs[name](...args)
  })

  ipcMain.handle('async', (event, { name, args }) => {
    return asyncGlobals[name](...args)
  })
