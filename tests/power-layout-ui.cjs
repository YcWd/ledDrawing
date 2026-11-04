const { app, dialog } = require('electron');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const output = path.join(__dirname, '../outputs/power-layout-v1.2.3');
let name;
dialog.showSaveDialog = async (_owner, options) => ({ canceled: false, filePath: path.join(output, `${name}.${options.filters[0].extensions[0]}`) });

// 用实际表单与原始导出接口验证紧凑组、尾组、功率降载及尺寸改变。
app.once('browser-window-created', (_event, window) => {
  window.hide();
  window.webContents.once('did-finish-load', async () => {
    const run = code => window.webContents.executeJavaScript(code);
    try {
      await fs.mkdir(output, { recursive: true });
      await run("new Promise(resolve=>{const wait=()=>document.querySelector('#drawing svg')?resolve():setTimeout(wait,20);wait();})");
      const results = [];
      for (const item of [
        { name: '3cols-2rows', cols: 6, rows: 4, mw: 320, mh: 160, modules: 6, watts: 15, expected: 4, capacity: 6 },
        { name: 'partial-groups', cols: 7, rows: 5, mw: 320, mh: 160, modules: 8, watts: 15, expected: 5, capacity: 8 },
        { name: 'power-limited', cols: 5, rows: 3, mw: 320, mh: 160, modules: 6, watts: 60, expected: 8, capacity: 2 },
        { name: 'larger-modules', cols: 6, rows: 4, mw: 640, mh: 320, modules: 6, watts: 15, expected: 4, capacity: 6 },
      ]) {
        name = item.name;
        await run(`(()=>{
          const form=document.querySelector('#params-form');
          for(const [key,value] of Object.entries({cols:${item.cols},rows:${item.rows},mw:${item.mw},mh:${item.mh},modulesPerSupply:${item.modules},moduleWatts:${item.watts},supplyWatts:200,loadPercent:80,powerGroupColumns:3})){
            form.elements[key].value=value;
            form.elements[key].dispatchEvent(new Event('input',{bubbles:true}));
          }
          document.querySelector('[data-view=power]').click();form.requestSubmit();
        })()`);
        const groups = await run(`Array.from(document.querySelectorAll('#drawing [data-psu]'),group=>({
          modules:[...group.querySelectorAll('[data-module]')].map(m=>m.dataset.module),
          symbol:[...group.querySelectorAll(':scope > rect')].map(r=>[Number(r.getAttribute('width')),Number(r.getAttribute('height'))])[0],
          paths:[...group.querySelectorAll('[data-route]')].map(p=>p.getAttribute('d'))
        }))`);
        assert.equal(groups.length, item.expected);
        const covered = new Set();
        for (const group of groups) {
          assert.deepEqual(group.symbol, [12, 28]);
          assert.ok(group.modules.length <= item.capacity);
          const cols = group.modules.map(module => Number(module.split('C')[1]));
          assert.ok(Math.max(...cols) - Math.min(...cols) < 3);
          for (const module of group.modules) { assert.equal(covered.has(module), false); covered.add(module); }
        }
        for(let r=1;r<=item.rows;r++) for(let c=1;c<=item.cols;c++) assert.ok(covered.has(`R${r}C${c}`));
        for (const format of ['svg','pdf','png']) {
          await run(`document.querySelector('#export-${format}').click()`);
          await run(`new Promise(resolve=>{const wait=()=>!document.querySelector('#export-${format}').disabled?resolve():setTimeout(wait,30);wait();})`);
          assert.ok((await fs.stat(path.join(output, `${name}.${format}`))).size > 100);
        }
        results.push({ ...item, actual: groups.length, groupSizes: groups.map(group => group.modules.length), symbol: groups[0].symbol, firstGroupPaths: groups[0].paths });
      }
      assert.notDeepEqual(results[0].firstGroupPaths, results[3].firstGroupPaths);
      await fs.writeFile(path.join(output, 'verification.json'), JSON.stringify(results, null, 2));
      console.log('实际界面验证通过：3列2行、区域尾组、功率降载、固定符号与尺寸重布线；已导出四组 SVG/PDF/PNG。');
      app.exit(0);
    } catch(error) {console.error(error);app.exit(1);}
  });
});
require(process.argv.includes('--packaged') ? '../release/win-unpacked/resources/app.asar/electron/main.cjs' : '../electron/main.cjs');
setTimeout(()=>{console.error('布局界面验证超时');app.exit(1);},45000).unref();
