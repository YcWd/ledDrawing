const { app, dialog } = require('electron');
const path = require('node:path');
const fs = require('node:fs/promises');
const assert = require('node:assert/strict');
let view = 'combined', saved;
dialog.showSaveDialog = async (_owner, options) => { saved = path.join(__dirname, '../test-output', `${view}.${options.filters[0].extensions[0]}`); return { canceled: false, filePath: saved }; };
app.once('browser-window-created', (_event, window) => {
  window.hide();
  window.webContents.once('did-finish-load', async () => {
    const run = code => window.webContents.executeJavaScript(code);
    try {
      await run("new Promise(resolve=>{const wait=()=>document.querySelector('#drawing svg')?resolve():setTimeout(wait,20);wait();})");
      for (view of ['combined', 'modules', 'steel', 'power']) {
        await run(`document.querySelector('[data-view=${view}]').click();document.querySelector('#export-pdf').click()`);
        await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#export-pdf').disabled?resolve():setTimeout(wait,40);wait();})");
        const bytes = await fs.readFile(saved); assert.equal(bytes.toString('ascii', 0, 5), '%PDF-');
      }
      await run("document.querySelector('#export-svg').click()");
      await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#export-svg').disabled?resolve():setTimeout(wait,40);wait();})");
      assert.match(await fs.readFile(saved, 'utf8'), /PSU-17/);
      await run("document.querySelector('#png-size').value='2400';document.querySelector('#export-png').click()");
      await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#export-png').disabled?resolve():setTimeout(wait,40);wait();})");
      await run("(()=>{const p=document.querySelector('#preset');p.value='2';p.dispatchEvent(new Event('change',{bubbles:true}));for(const [name,value] of [['cols',22],['rows',24]]){const input=document.querySelector('[name='+name+']');input.value=value;input.dispatchEvent(new Event('input',{bubbles:true}));}})()");
      view = 'power-reference';
      await run("document.querySelector('#export-svg').click()");
      await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#export-svg').disabled?resolve():setTimeout(wait,40);wait();})");
      const reference = await fs.readFile(saved, 'utf8');
      assert.equal((reference.match(/data-psu=/g) || []).length, 88);
      assert.equal((reference.match(/data-module=/g) || []).length, 528);
      assert.match(reference, /17.6kW/);
      await run("document.querySelector('#export-pdf').click()");
      await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#export-pdf').disabled?resolve():setTimeout(wait,40);wait();})");
      assert.equal((await fs.readFile(saved)).toString('ascii', 0, 5), '%PDF-');
      console.log('真实主进程检查通过：四种图纸 PDF 及电源图 SVG/PNG 导出。'); app.exit(0);
    } catch (error) { console.error(error); app.exit(1); }
  });
});
require('../electron/main.cjs');
setTimeout(() => { console.error('PDF检查超时'); app.exit(1); }, 30000).unref();
