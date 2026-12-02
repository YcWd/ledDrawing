const { app, BrowserWindow, ipcMain, nativeImage } = require('electron');
const assert = require('node:assert/strict');
const path = require('node:path');
const { mkdir, writeFile } = require('node:fs/promises');

const output = path.join(__dirname, '../test-output');
const saved = [];

// 隐藏测试窗口只读取初始状态，窗口操作由桌面主进程处理。
ipcMain.handle('window-control', event => BrowserWindow.fromWebContents(event.sender).isMaximized());

// 测试保存桥接与实际图片数据，不弹出交互式保存对话框。
ipcMain.handle('save-image', async (_event, image) => {
  const filePath = path.join(output, `export.${image.format}`);
  const data = image.format === 'svg' ? image.data : Buffer.from(image.data);
  await writeFile(filePath, data);
  saved.push({ format: image.format, data });
  return { canceled: false, filePath };
});

// 等待界面异步导出结束，超时后使测试明确失败。
async function waitFor(window, expression) {
  for (let attempt = 0; attempt < 150; attempt++) {
    if (await window.webContents.executeJavaScript(expression)) return;
    await new Promise(resolve => setTimeout(resolve, 40));
  }
  throw new Error(`等待界面状态超时：${expression}`);
}

app.whenReady().then(async () => {
  await mkdir(output, { recursive: true });
  const window = new BrowserWindow({
    show: false, frame: false, width: 1440, height: 1000,
    webPreferences: { preload: path.join(__dirname, '../electron/preload.cjs'), contextIsolation: true, nodeIntegration: false, sandbox: true },
  });
  const errors = [];
  window.webContents.on('console-message', event => {
    if (event.level === 'error') errors.push(event.message);
  });
  const run = code => window.webContents.executeJavaScript(code);
  await window.loadFile(path.join(__dirname, '../src/index.html'));
  await waitFor(window, "document.querySelector('#drawing svg') !== null");
  assert.equal(await run("document.querySelector('#total-kg').textContent"), '41.5 kg');
  await writeFile(path.join(output, 'desktop.png'), (await window.webContents.capturePage()).toPNG());
  await run("document.querySelector('#export-svg').click()");
  await waitFor(window, "!document.querySelector('#export-svg').disabled");
  assert.equal(saved[0].format, 'svg');
  assert.match(saved[0].data, /1920×1920/);
  await run("document.querySelector('#png-size').value='2400';document.querySelector('#export-png').click()");
  await waitFor(window, "!document.querySelector('#export-png').disabled");
  assert.equal(saved[1].format, 'png');
  assert.equal(nativeImage.createFromBuffer(saved[1].data).getSize().width, 2400);
  await run("document.querySelector('[name=cols]').value='12';document.querySelector('[name=cols]').dispatchEvent(new Event('input',{bubbles:true}));document.querySelector('#export-svg').click()");
  await waitFor(window, "!document.querySelector('#export-svg').disabled");
  assert.match(saved[2].data, /2304×1920/);
  await run("document.querySelector('[data-view=steel]').click()");
  assert.equal(await run("document.querySelector('#drawing svg').getAttribute('width')"), '820');
  await run("document.querySelector('#reset').click(); document.querySelector('[name=wt]').value='10'; document.querySelector('[name=wt]').dispatchEvent(new Event('input',{bubbles:true}));document.querySelector('#export-svg').click()");
  assert.equal(await run("document.querySelector('#form-error').hidden"), false);
  assert.equal(saved.length, 3);
  await run("document.querySelector('#reset').click();document.querySelector('[data-view=combined]').click()");
  window.setSize(800, 1000);
  await new Promise(resolve => setTimeout(resolve, 150));
  assert.equal(await run('document.documentElement.scrollWidth > window.innerWidth'), false);
  await writeFile(path.join(output, 'narrow.png'), (await window.webContents.capturePage()).toPNG());
  assert.deepEqual(errors, []);
  console.log('界面检查通过：默认数据、SVG/PNG导出、最新参数同步、视图切换、非法参数拦截、窄窗口布局。');
  app.exit(0);
}).catch(error => { console.error(error); app.exit(1); });
