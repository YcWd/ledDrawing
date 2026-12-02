const { app, dialog } = require('electron');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const output = path.join(__dirname, '../outputs/reference-current-v1.2.3');
let name = '结构图';
dialog.showSaveDialog = async (_owner, options) => ({ canceled: false, filePath: path.join(output, `${name}.${options.filters[0].extensions[0]}`) });

// 从 SVG 实际折线路径读取线段，检查模块端子到电源上沿的连通性。
function routeSegments(d) {
  let point;
  const segments = [];
  for (const [, command, x, y] of d.matchAll(/([MVH])(-?[\d.]+)(?:\s+(-?[\d.]+))?/g)) {
    const next = command === 'M' ? [Number(x), Number(y)] : command === 'V' ? [point[0], Number(x)] : [Number(x), point[1]];
    if (command !== 'M') segments.push([point, next]);
    point = next;
  }
  return segments;
}

// 正交线段在端点或中间交点相交均视为连通，容许浮点坐标误差。
function intersects(a, b) {
  const range = (segment, axis) => [Math.min(segment[0][axis], segment[1][axis]), Math.max(segment[0][axis], segment[1][axis])];
  return [0, 1].every(axis => { const x = range(a, axis), y = range(b, axis); return Math.max(x[0], y[0]) <= Math.min(x[1], y[1]) + 1e-7; });
}

app.once('browser-window-created', (_event, window) => {
  window.hide();
  window.webContents.once('did-finish-load', async () => {
    const run = code => window.webContents.executeJavaScript(code);
    try {
      await fs.mkdir(output, { recursive: true });
      await run("new Promise(resolve=>{const wait=()=>document.querySelector('#drawing svg')?resolve():setTimeout(wait,20);wait();})");
      await run(`(()=>{
        const f=document.querySelector('#params-form');f.elements.preset.value='2';f.elements.preset.dispatchEvent(new Event('change',{bubbles:true}));
        for(const [key,value] of Object.entries({cols:22,rows:24,gap:50,tubeW:40,tubeH:20,frameW:50,frameH:100,wt:1,wtFrame:1,htubes:2,vtubes:'',modulesPerSupply:6,powerGroupColumns:3,moduleWatts:15,supplyWatts:200,loadPercent:80,voltage:5})){
          f.elements[key].value=value;f.elements[key].dispatchEvent(new Event('input',{bubbles:true}));
        }
        f.elements.orientation.value='horizontal';f.requestSubmit();
      })()`);
      const stats = await run("Object.fromEntries([...document.querySelectorAll('#stats .stat')].map(c=>[c.querySelector('span').textContent,c.querySelector('strong').textContent]))");
      assert.equal(stats['显示区域'], '7040×3840');
      assert.equal(stats['包框外尺寸'], '7140×3940');
      assert.equal(stats['整屏分辨率'], '3784×2064');
      assert.equal(await run("document.querySelector('#total-kg').textContent"), '144.7 kg');
      const exportAll = async () => {
        await run("document.querySelector('#png-size').value='4800'");
        for(const format of ['svg','png','pdf']) {
          await run(`document.querySelector('#export-${format}').click()`);
          await run(`new Promise(resolve=>{const wait=()=>!document.querySelector('#export-${format}').disabled?resolve():setTimeout(wait,30);wait();})`);
          assert.ok((await fs.stat(path.join(output, `${name}.${format}`))).size > 100);
        }
      };
      await exportAll();
      const results = [];
      for (const limit of [3, 1]) {
        name = `电源图-横向${limit}列`;
        await run(`(()=>{const f=document.querySelector('#params-form');f.elements.powerGroupColumns.value=${limit};f.elements.powerGroupColumns.dispatchEvent(new Event('input',{bubbles:true}));document.querySelector('[data-view=power]').click();f.requestSubmit();})()`);
        const groups = await run(`Array.from(document.querySelectorAll('#drawing [data-psu]'),g=>({
          id:Number(g.dataset.psu),
          symbol:[...g.querySelectorAll(':scope > rect')][0].getAttributeNames().reduce((r,k)=>{r[k]=g.querySelector(':scope > rect').getAttribute(k);return r;},{}),
          branches:[...g.querySelectorAll('[data-branch]')].map(b=>({
            paths:[...b.querySelectorAll('[data-route]')].map(p=>p.getAttribute('d')),
            modules:[...b.querySelectorAll('[data-module]')].map(m=>{const l=m.querySelector('line');return {id:m.dataset.module,line:[[Number(l.getAttribute('x1')),Number(l.getAttribute('y1'))],[Number(l.getAttribute('x2')),Number(l.getAttribute('y2'))]]};})
          }))
        }))`);
        assert.equal(groups.length, 88);
        const covered = new Set(), widths = {}, csv = ['电源,支路,模组,行,列'];
        let connected = 0;
        for (const group of groups) {
          const modules = group.branches.flatMap(b=>b.modules);
          assert.equal(modules.length, 6);
          assert.equal(group.branches.length, 3);
          assert.equal(Number(group.symbol.width), 12); assert.equal(Number(group.symbol.height), 28);
          const columns = modules.map(m=>Number(m.id.split('C')[1]));
          const span = Math.max(...columns) - Math.min(...columns) + 1;
          assert.ok(span <= limit); widths[span] = (widths[span] || 0) + 1;
          for (const [index, branch] of group.branches.entries()) {
            assert.equal(branch.modules.length, 2);
            const segments = branch.paths.flatMap(routeSegments);
            assert.ok(segments.length);
            const pin = segments[0][0];
            assert.equal(pin[1], Number(group.symbol.y));
            assert.ok(pin[0] >= Number(group.symbol.x) && pin[0] <= Number(group.symbol.x) + 12);
            const reachable = new Set([0]);
            let changed = true;
            while(changed) { changed = false; for(let i=0;i<segments.length;i++) if(!reachable.has(i) && [...reachable].some(j=>intersects(segments[i],segments[j]))) {reachable.add(i);changed=true;} }
            for(const module of branch.modules) {
              const [,row,col] = module.id.match(/R(\d+)C(\d+)/).map(Number);
              assert.ok(row >= 1 && row <= 24 && col >= 1 && col <= 22);
              assert.equal(covered.has(module.id), false); covered.add(module.id);
              assert.equal(module.line[0][1], 120 + (row - 0.5) * 48);
              assert.ok(module.line[0][0] >= 60 + (col - 1) * 96 && module.line[0][0] <= 60 + col * 96);
              assert.ok([...reachable].some(i=>intersects(module.line,segments[i])), `${module.id} not connected to PSU-${group.id}`);
              csv.push(`PSU-${group.id},${index+1},${module.id},${row},${col}`); connected++;
            }
          }
        }
        assert.equal(covered.size, 528); assert.equal(connected, 528);
        for(let r=1;r<=24;r++)for(let c=1;c<=22;c++)assert.ok(covered.has(`R${r}C${c}`));
        await exportAll();
        await fs.writeFile(path.join(output, `对应关系-横向${limit}列.csv`), '\ufeff' + csv.join('\r\n'));
        results.push({maxColumns:limit,powerSupplies:88,modules:528,branches:264,connectedTerminals:connected,widthDistribution:widths,ratedKW:17.6,remainderGroups:0,capacityReduction:false});
      }
      await fs.writeFile(path.join(output,'verification.json'),JSON.stringify({appVersion:'1.2.3',params:{cols:22,rows:24,moduleMM:[320,160],gapMM:50,modulesPerSupply:6,supplyWatts:200,moduleWattsExample:15,loadPercent:80},results},null,2));
      await fs.writeFile(path.join(output,'验证结果.md'),`# 参考配置验证结果\n\n使用已打包 v1.2.3 程序的实际表单、生成和导出功能完成。\n\n- 模组：22列×24行，320×160mm，共528块。\n- 显示区域7040×3840mm，包框7140×3940mm，分辨率3784×2064，用钢144.7kg。\n- 每台指定6块，200W电源，输出5V；15W/块和80%负载为验证采用的示例参数，参考图片未提供实际模组功耗。每组90W，小于160W可用功率，未触发减载。\n- 当前3列规则：84组为3列×2行，最右侧剩余1列分为4组×6行；合计88台、264条支路。\n- 1列对照：22列×4组，合计88台、264条支路，布局对应原参考图。\n- 两种布局均逐块检查528个模组、逐支路检查实际SVG线段连通到电源上沿，无漏接、重复接线或超过设定横向跨度。\n- 电源符号保持12×28，未等比拉伸。\n- 额定总功率88×200W=17.6kW；与实际耗电量不同。\n- 本组数据没有不足6块的尾组，尾组处理与功率不足减载未在此案例触发。\n- 已分别导出结构图和两种电源布局的SVG、PNG、PDF，以及逐块对应关系CSV。\n`);
      console.log(JSON.stringify(results));app.exit(0);
    } catch(error) {console.error(error);app.exit(1);}
  });
});
require('../release/win-unpacked/resources/app.asar/electron/main.cjs');
setTimeout(()=>{console.error('参考配置验证超时');app.exit(1);},45000).unref();
