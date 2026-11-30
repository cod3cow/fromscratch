// Runs sandboxed with context isolation: the renderer only gets this small, explicit API.
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('fromscratch', {
  init: () => ipcRenderer.invoke('app:init'),
  ready: () => ipcRenderer.send('app:ready'),
  writeContent: content => ipcRenderer.send('content:write', content),
  setItem: (key, value) => ipcRenderer.send('storage:set', key, value),
  openReleases: () => ipcRenderer.send('shell:open-releases'),
  onAction: callback => {
    const listener = (_event, action, payload) => callback(action, payload);
    ipcRenderer.on('app:action', listener);
    return () => ipcRenderer.removeListener('app:action', listener);
  },
});
