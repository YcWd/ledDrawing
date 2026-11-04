const { BrowserWindow } = require('electron');

// 用 Chromium 将独立 SVG 打印为单页矢量 PDF，按图纸比例设置纸张。
async function createPdf(svg, width, height) {
  const longest = Math.max(width, height);
  const paperWidth = Math.max(60, 420 * width / longest);
  const paperHeight = Math.max(60, 420 * height / longest);
  const window = new BrowserWindow({ show: false, webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false } });
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  try {
    const html = `<html><head><meta charset="UTF-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline'"><style>@page{size:${paperWidth}mm ${paperHeight}mm;margin:0}html,body{margin:0;width:${paperWidth}mm;height:${paperHeight}mm}svg{display:block;width:100%;height:100%}</style></head><body>${svg}</body></html>`;
    await window.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(html)}`);
    await window.webContents.executeJavaScript("document.title = 'LED 图纸'; document.fonts.ready.then(() => true)");
    return await window.webContents.printToPDF({ printBackground: true, preferCSSPageSize: true, margins: { top: 0, bottom: 0, left: 0, right: 0 } });
  } finally { window.destroy(); }
}

module.exports = { createPdf };
