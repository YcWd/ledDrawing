const { app, BrowserWindow, ipcMain, nativeImage } = require('electron');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs/promises');
const output = path.join(__dirname, '../test-output');
const saved = [];

ipcMain.handle('window-control', () => false);
ipcMain.handle('save-image', async (_event, image) => {
  const data = Buffer.from(image.data), filePath = path.join(output, `effect-${saved.length + 1}.${image.format}`);
  await fs.writeFile(filePath, data); saved.push({ format: image.format, data, filePath });
  return { canceled: false, filePath };
});

// 等待素材解码、预览绘制和异步编码完成。
async function waitFor(window, expression, timeout = 10000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (await window.webContents.executeJavaScript(expression)) return;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  throw new Error(`等待超时：${expression}`);
}

app.whenReady().then(async () => {
  await fs.mkdir(output, { recursive: true });
  const background = path.join(output, 'effect-background.svg');
  await fs.writeFile(background, `<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080"><defs><linearGradient id="wall" x2="0" y2="1"><stop stop-color="#727e8b"/><stop offset="1" stop-color="#323e4f"/></linearGradient><linearGradient id="floor" x2="0" y2="1"><stop stop-color="#6c727b"/><stop offset="1" stop-color="#262d38"/></linearGradient></defs><rect width="1920" height="1080" fill="url(#wall)"/><path d="M0 840H1920V1080H0Z" fill="url(#floor)"/><g stroke="#a6b0b9" opacity=".35"><path d="M0 280H1920M0 560H1920M320 0V840M640 0V840M960 0V840M1280 0V840M1600 0V840M960 840L0 1080M960 840L1920 1080M960 840V1080"/></g><rect x="70" y="100" width="140" height="630" fill="#131f30"/><rect x="1640" y="100" width="210" height="630" fill="#17263b"/><text x="120" y="175" font-family="sans-serif" font-size="36" fill="#d6e5f3">LOBBY</text></svg>`);
  const picture = path.join(output, 'effect-content.svg');
  await fs.writeFile(picture, '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="400"><rect width="800" height="400" fill="#0b6fbd"/><circle cx="600" cy="80" r="100" fill="#ffbc5e"/><path d="M0 400V250L200 100L450 400M300 400L650 180L800 360V400" fill="#133c64"/><text x="50" y="100" font-family="sans-serif" font-size="50" fill="white">LED VISION</text></svg>');
  const window = new BrowserWindow({ show: false, frame: false, width: 1660, height: 1040, webPreferences: { preload: path.join(__dirname, '../electron/preload.cjs'), contextIsolation: true, nodeIntegration: false, sandbox: true, backgroundThrottling: false } });
  const errors = []; window.webContents.on('console-message', event => { if (event.level === 'error') errors.push(event.message); });
  const run = code => window.webContents.executeJavaScript(code);
  await window.loadFile(path.join(__dirname, '../src/index.html'));
  await waitFor(window, "document.querySelector('#drawing svg') !== null");
  await run("document.querySelector('[data-tool=effect]').click()");
  await waitFor(window, "document.querySelector('#ef-canvas')?.width === 1920");
  window.showInactive();
  window.webContents.debugger.attach('1.3');
  // 使用文件输入的真实上传路径，验证 blob 素材与 CSP。
  const upload = async (selector, file) => {
    const { root } = await window.webContents.debugger.sendCommand('DOM.getDocument');
    const { nodeId } = await window.webContents.debugger.sendCommand('DOM.querySelector', { nodeId: root.nodeId, selector });
    await window.webContents.debugger.sendCommand('DOM.setFileInputFiles', { nodeId, files: [file] });
  };
  const field = async (name, value, checkbox = false) => run(`(()=>{const e=document.querySelector('[data-screen="${name}"]');e.${checkbox ? 'checked' : 'value'}=${JSON.stringify(value)};e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));})()`);
  await upload('#ef-background', background);
  await waitFor(window, "document.querySelector('#ef-bg-name').textContent.includes('effect-background')");
  await field('text', '欢迎光临 · LED'); await field('textSpeed', 40);
  await run("document.querySelector('[data-screen=textScroll][value=forward]').click()");
  await field('textFollowShape', false, true); await field('textAngle', 10);
  await field('dimensions', true, true);
  await run("document.querySelector('#ef-add').click(); document.querySelector('[data-content=image]').click()");
  await field('x', 1050); await field('y', 650); await field('width', 600); await field('height', 270);
  await upload('#ef-media', picture);
  await waitFor(window, "document.querySelector('#ef-media-name').textContent.includes('effect-content')");
  assert.equal(await run("document.querySelector('[data-content=image]').classList.contains('active')"), true);
  for (const shape of ['curve', 'fold', 'cylinder', 'free']) { await field('shape', shape); await new Promise(resolve => setTimeout(resolve, 80)); }
  await field('shape', 'plane');
  const point = await run("(()=>{const r=document.querySelector('#ef-overlay').getBoundingClientRect();return {x:r.left+1350/1920*r.width,y:r.top+780/1080*r.height};})()");
  window.webContents.sendInputEvent({ type: 'mouseDown', x: Math.round(point.x), y: Math.round(point.y), button: 'left', clickCount: 1 });
  window.webContents.sendInputEvent({ type: 'mouseMove', x: Math.round(point.x + 20), y: Math.round(point.y + 10), button: 'left' });
  window.webContents.sendInputEvent({ type: 'mouseUp', x: Math.round(point.x + 20), y: Math.round(point.y + 10), button: 'left', clickCount: 1 });
  await waitFor(window, "Number(document.querySelector('[data-screen=x]').value)>1050");
  await run("document.querySelector('#ef-undo').click()");
  assert.equal(await run("Number(document.querySelector('[data-screen=x]').value)"), 1050);
  await run("document.querySelector('[data-tool=drawing]').click()");
  assert.equal(await run("document.querySelector('#total-kg').textContent"), '41.5 kg');
  await run("document.querySelector('[data-tool=effect]').click(); document.querySelector('#ef-export-png').click()");
  await waitFor(window, "!document.querySelector('#ef-export-png').disabled");
  assert.equal(saved[0].format, 'png'); assert.equal(nativeImage.createFromBuffer(saved[0].data).getSize().width, 1920);
  await fs.writeFile(path.join(output, 'effect-desktop.png'), (await window.webContents.capturePage()).toPNG());
  const videoFile = path.join(__dirname, 'fixtures/effect-input.webm');
  await run("document.querySelector('[data-content=video]').click()");
  await upload('#ef-media', videoFile);
  await waitFor(window, "document.querySelector('#ef-media-name').textContent.includes('effect-input')");
  await run("document.querySelector('#ef-video-format').value='webm';document.querySelector('#ef-duration').value='5';document.querySelector('#ef-export-size').value='1280';document.querySelector('#ef-export-video').click()");
  await waitFor(window, "!document.body.classList.contains('effect-recording')", 15000);
  assert.equal(saved[1].format, 'webm'); assert.ok(saved[1].data.length > 10000);
  const encoded = saved[1].data.toString('base64');
  const videoCheck = await run(`(async()=>{const video=document.createElement('video');const url=URL.createObjectURL(new Blob([Uint8Array.from(atob('${encoded}'),c=>c.charCodeAt(0))],{type:'video/webm'}));video.src=url;await new Promise((resolve,reject)=>{video.onloadeddata=resolve;video.onerror=()=>reject(Error('导出视频无法解码'));});const size={width:video.videoWidth,height:video.videoHeight};URL.revokeObjectURL(url);return size;})()`);
  assert.equal(videoCheck.width, 1280); assert.equal(videoCheck.height, 720);
  await run("document.querySelector('#ef-video-format').value='mp4';document.querySelector('#ef-export-video').click()");
  await waitFor(window, "!document.body.classList.contains('effect-recording')", 15000);
  assert.equal(saved[2].format, 'mp4');
  assert.equal(saved[2].data.toString('ascii', 4, 8), 'ftyp');
  assert.ok(saved[2].data.includes(Buffer.from('avcC')));
  const mp4 = saved[2].data.toString('base64');
  const mp4Check = await run(`(async()=>{const v=document.createElement('video');v.src=URL.createObjectURL(new Blob([Uint8Array.from(atob('${mp4}'),c=>c.charCodeAt(0))],{type:'video/mp4'}));await new Promise((resolve,reject)=>{v.onloadeddata=resolve;v.onerror=()=>reject(Error('MP4解码失败'));});return {width:v.videoWidth,height:v.videoHeight};})()`);
  assert.deepEqual(mp4Check, {width:1280,height:720});
  await run("document.querySelector('#ef-export-video').click()");
  await waitFor(window, "document.body.classList.contains('effect-recording')");
  assert.equal(await run("document.querySelector('#ef-add').disabled"), true);
  await new Promise(resolve => setTimeout(resolve, 500));
  await run("document.querySelector('#ef-cancel-export').click()");
  await waitFor(window, "!document.body.classList.contains('effect-recording')");
  assert.equal(saved.length, 3);
  assert.equal(await run("document.querySelector('#ef-add').disabled"), false);
  window.setSize(800, 1000);
  await new Promise(resolve => setTimeout(resolve, 100));
  assert.equal(await run('document.documentElement.scrollWidth > window.innerWidth'), false);
  assert.deepEqual(errors, []);
  window.webContents.debugger.detach();
  console.log('效果工具检查通过：真实素材上传、多屏形状、拖动撤销、工具切换、PNG、5秒视频编码解码、取消导出与编辑锁定、窄窗口布局。');
  app.exit(0);
}).catch(error => { console.error(error); app.exit(1); });
