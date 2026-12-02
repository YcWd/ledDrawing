const { app, BrowserWindow, dialog, ipcMain } = require('electron');
const path = require('node:path');
const { writeFile } = require('node:fs/promises');
const { pathToFileURL } = require('node:url');
const { createPdf } = require('./pdf.cjs');

const pageUrl = pathToFileURL(path.join(__dirname, '../src/index.html')).href;

// 创建无系统标题栏的本地窗口，并同步最大化状态到自定义标题栏。
function createWindow() {
  const window = new BrowserWindow({
    width: 1440, height: 960, minWidth: 780, minHeight: 680,
    title: 'LED 钢结构绘图工具', backgroundColor: '#171d30',
    icon: path.join(__dirname, '../src/assets/app-icon.ico'),
    frame: false, autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      contextIsolation: true, nodeIntegration: false, sandbox: true, backgroundThrottling: false,
    },
  });
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.on('will-navigate', event => event.preventDefault());
  window.on('maximize', () => window.webContents.send('window-maximized', true));
  window.on('unmaximize', () => window.webContents.send('window-maximized', false));
  window.loadURL(pageUrl);
}

// 处理自定义标题栏操作，仅允许本地页面控制所属窗口。
ipcMain.handle('window-control', (event, action) => {
  if (event.senderFrame.url !== pageUrl) throw new Error('不支持的窗口操作');
  const window = BrowserWindow.fromWebContents(event.sender);
  switch (action) {
    case 'minimize': window.minimize(); break;
    case 'toggle-maximize': window.isMaximized() ? window.unmaximize() : window.maximize(); break;
    case 'close': window.close(); break;
    case 'is-maximized': return window.isMaximized();
    default: throw new Error('不支持的窗口操作');
  }
});

// 弹出系统保存对话框，保存本地生成的图片或合成视频。
ipcMain.handle('save-image', async (event, { format, data, name, width, height }) => {
  if (event.senderFrame.url !== pageUrl || !['png', 'svg', 'pdf', 'webm', 'mp4'].includes(format)) {
    throw new Error('不支持的导出请求');
  }
  const owner = BrowserWindow.fromWebContents(event.sender);
  const video = ['webm', 'mp4'].includes(format);
  const { canceled, filePath } = await dialog.showSaveDialog(owner, {
    title: `导出 ${format.toUpperCase()} ${video ? '视频' : '图纸'}`,
    defaultPath: path.join(app.getPath(video ? 'videos' : 'pictures'), `${path.basename(name)}.${format}`),
    filters: [{ name: `${format.toUpperCase()} ${video ? '视频' : '图纸'}`, extensions: [format] }],
  });
  if (canceled) return { canceled: true };
  if (format === 'pdf' && (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0)) throw new Error('无效的 PDF 图纸尺寸');
  const contents = format === 'pdf' ? await createPdf(data, width, height) : format === 'svg' ? data : Buffer.from(data);
  await writeFile(filePath, contents);
  return { canceled: false, filePath };
});

app.whenReady().then(createWindow);
app.on('window-all-closed', () => app.quit());
