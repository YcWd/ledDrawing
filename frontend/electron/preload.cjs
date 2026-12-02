const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('desktop', {
  saveImage: image => ipcRenderer.invoke('save-image', image),
  minimize: () => ipcRenderer.invoke('window-control', 'minimize'),
  toggleMaximize: () => ipcRenderer.invoke('window-control', 'toggle-maximize'),
  closeWindow: () => ipcRenderer.invoke('window-control', 'close'),
  isMaximized: () => ipcRenderer.invoke('window-control', 'is-maximized'),
  // 将窗口状态通知交给界面，并提供取消订阅方法。
  onMaximized: callback => {
    const listener = (_event, maximized) => callback(maximized);
    ipcRenderer.on('window-maximized', listener);
    return () => ipcRenderer.removeListener('window-maximized', listener);
  },
});
