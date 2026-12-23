const { contextBridge, ipcRenderer, webUtils } = require('electron')
contextBridge.exposeInMainWorld('api', {
  call: (name, arg) => ipcRenderer.invoke('api', name, arg),
  on: (name, go) => { if (['open', 'closing', 'token'].includes(name)) ipcRenderer.on(name, (_, x) => go(x)) },
  path: f => webUtils.getPathForFile(f),
  mac: process.platform === 'darwin'
})
