const { app, BrowserWindow } = require('electron');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');

const root = path.join(__dirname, '..');
const output = path.join(root, 'outputs/text-auto-fit');

// 用未裁剪的真实文字像素检查是否完全落在屏体内，防止裁掉文字后误判为适配。
app.whenReady().then(async () => {
  await fs.mkdir(output, { recursive: true });
  const window = new BrowserWindow({ show: false, webPreferences: { contextIsolation: true } });
  await window.loadFile(path.join(root, 'src/index.html'));
  const result = await window.webContents.executeJavaScript(`(async () => {
    const { createScreen, boundary, surfacePoint } = await import('./effect/model.mjs');
    const { drawScreenText, textArea } = await import('./effect/text-layout.mjs');
    const { renderScene, renderOverlay } = await import('./effect/render.mjs');
    const makeCanvas = () => { const c = document.createElement('canvas'); c.width = 1200; c.height = 800; return c; };
    const cases = [
      ['窄梯形', { corners: [[0,0],[0,0],[-0.06,-0.82],[0.06,-0.78]], text: '欢迎光临', textAlign: 'right', fontSizePercent: 200 }],
      ['长文本', { width: 240, text: '欢迎光临 LED 展示中心', fontSizePercent: 150 }],
      ['多行旋转', { text: '欢迎光临\\nLED 展示中心\\n完整显示', textAngle: 35, fontSizePercent: 160, contentZoom: 2 }],
      ['弧形', { shape: 'curve', bend: 0.9, textAngle: -20, fontSizePercent: 180 }],
      ['折角', { shape: 'fold', bend: 0.8, textAlign: 'left', fontSizePercent: 180 }],
      ['圆柱', { shape: 'cylinder', bend: 0.8, textVerticalAlign: 'top', fontSizePercent: 180 }],
      ['网格凹陷', { shape: 'free', mesh: { '2,0': [0,0.5], '2,2': [0,-0.25] }, rotation: 18, fontSizePercent: 180 }],
    ];
    const checks = [];
    for (const [name, settings] of cases) {
      const s = Object.assign(createScreen(1), { x: 230, y: 220, width: 650, height: 240, text: '欢迎光临 LED', textColor: '#ffffff', textFollowShape: false, border: 0, shadow: false }, settings);
      const canvas = makeCanvas(), ctx = canvas.getContext('2d');
      const center = surfacePoint(s, 0.5, 0.5);
      ctx.translate(center.x, center.y); ctx.rotate(s.rotation * Math.PI / 180); ctx.translate(-s.width / 2, -s.height / 2);
      drawScreenText(ctx, s, s.width, s.height, 0, textArea(s));
      const mask = makeCanvas(), m = mask.getContext('2d'), points = boundary(s);
      m.beginPath(); points.forEach((p,i) => i ? m.lineTo(p.x,p.y) : m.moveTo(p.x,p.y)); m.closePath(); m.fill();
      const data = ctx.getImageData(0,0,1200,800).data, pixels = m.getImageData(0,0,1200,800).data;
      let ink = 0, outside = 0, minY = 800, maxY = 0;
      for (let i = 3; i < data.length; i += 4) if (data[i] > 32) {
        ink++; if (pixels[i] < 240) outside++;
        const y = Math.floor((i - 3) / 4 / 1200); minY = Math.min(minY,y); maxY = Math.max(maxY,y);
      }
      checks.push({ name, follow: false, ink, outside, height: maxY-minY+1 });
      // 跟随变形时先在原始纹理内适配；在更大的画布上绘制，检查未裁剪的文字边界。
      s.textFollowShape = true;
      const texture = makeCanvas(), t = texture.getContext('2d');
      t.translate(100,100); drawScreenText(t,s,s.width,s.height,0);
      const raw = t.getImageData(0,0,1200,800).data;
      ink = 0; outside = 0;
      for (let y = 0; y < 800; y++) for (let x = 0; x < 1200; x++) if (raw[(y*1200+x)*4+3] > 32) {
        ink++; if (x < 100 || x >= 100+s.width || y < 100 || y >= 100+s.height) outside++;
      }
      checks.push({ name, follow: true, ink, outside });
    }
    const s = Object.assign(createScreen(1), { x: 100, y: 120, width: 900, height: 200, corners: [[0,0],[0,0],[-0.06,-0.75],[0.05,-0.65]], text: '欢迎光临', textAlign: 'right', fontSizePercent: 68, textFollowShape: false, border: 0, shadow: false });
    const scene = { width: 1200, height: 420, backgroundColor: '#253248', screens: [s], annotations: [] };
    const image = document.createElement('canvas'); image.width = 1200; image.height = 420;
    renderScene(image, scene, new Map(), 0);
    const png = image.toDataURL('image/png');
    const overlay = document.createElement('canvas'); overlay.width = 1200; overlay.height = 420;
    renderOverlay(overlay,scene,1,false,null); image.getContext('2d').drawImage(overlay,0,0);
    return { checks, png, preview: image.toDataURL('image/png') };
  })()`);
  for (const check of result.checks) {
    assert.ok(check.ink > 40, `${check.name} 应完整绘制文字`);
    assert.equal(check.outside, 0, `${check.name} follow=${check.follow} 文字超出屏体`);
  }
  assert.ok(result.checks[0].height < 55, '窄梯形应自动减小字号');
  await fs.writeFile(path.join(output, 'narrow-screen.png'), Buffer.from(result.png.split(',')[1], 'base64'));
  await fs.writeFile(path.join(output, 'narrow-preview.png'), Buffer.from(result.preview.split(',')[1], 'base64'));
  await fs.writeFile(path.join(output, 'verification.json'), JSON.stringify(result.checks, null, 2));
  console.log('自动缩小验证通过：7 种场景 × 2 种变形设置，未裁剪文字像素均在屏体内。');
  app.exit(0);
}).catch(error => { console.error(error); app.exit(1); });
