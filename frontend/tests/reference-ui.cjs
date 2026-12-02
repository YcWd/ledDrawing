const { app, dialog, nativeImage } = require('electron');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs/promises');

const output = path.join(__dirname, '../outputs/reference-22x24');
let documentName = '结构图';
dialog.showSaveDialog = async (_owner, options) => ({ canceled: false, filePath: path.join(output, `${documentName}.${options.filters[0].extensions[0]}`) });

// 通过已打包应用的真实页面和保存接口生成与参考图对应的一对图纸。
app.once('browser-window-created', (_event, window) => {
  window.hide();
  window.webContents.once('did-finish-load', async () => {
    const run = code => window.webContents.executeJavaScript(code);
    try {
      await fs.mkdir(output, { recursive: true });
      await run("new Promise(resolve => { const wait = () => document.querySelector('#drawing svg') ? resolve() : setTimeout(wait, 20); wait(); })");
      await run(`(() => {
        const form = document.querySelector('#params-form');
        form.elements.preset.value = '2';
        form.elements.preset.dispatchEvent(new Event('change', { bubbles: true }));
        const params = { cols: 22, rows: 24, gap: 50, tubeW: 40, tubeH: 20, frameW: 50, frameH: 100, wt: 1, wtFrame: 1, htubes: 2, vtubes: '', moduleWatts: 15, supplyWatts: 200, loadPercent: 80, voltage: 5, modulesPerSupply: 6, powerGroupColumns: 1 };
        for (const [name, value] of Object.entries(params)) {
          form.elements[name].value = value;
          form.elements[name].dispatchEvent(new Event('input', { bubbles: true }));
        }
        form.elements.orientation.value = 'horizontal';
        form.requestSubmit();
      })()`);
      const stats = await run("Object.fromEntries([...document.querySelectorAll('#stats .stat')].map(card => [card.querySelector('span').textContent, card.querySelector('strong').textContent]))");
      assert.equal(await run("document.querySelector('#total-kg').textContent"), '144.7 kg');
      assert.equal(stats['模组排列'], '22 列 × 24 行');
      assert.equal(stats['显示区域'], '7040×3840');
      assert.equal(stats['包框外尺寸'], '7140×3940');
      assert.equal(stats['整屏分辨率'], '3784×2064');
      assert.equal(stats['竖管 / 横管'], '23 / 2');
      assert.equal(stats['结构管总长'], '102.40');
      assert.equal(stats['结构管重量'], '93.2');
      assert.equal(stats['包边框总长'], '22.16');
      assert.equal(stats['包边框重量'], '51.5');
      assert.equal(await run("document.querySelectorAll('#drawing svg line[stroke=\"#cc2222\"]').length"), 44);

      // 三种格式均调用原程序导出按钮，PDF 使用真实主进程打印。
      const exportFiles = async () => {
        await run("document.querySelector('#png-size').value = '4800'");
        for (const format of ['svg', 'png', 'pdf']) {
          await run(`document.querySelector('#export-${format}').click()`);
          await run(`new Promise(resolve => { const wait = () => !document.querySelector('#export-${format}').disabled ? resolve() : setTimeout(wait, 30); wait(); })`);
          const bytes = await fs.readFile(path.join(output, `${documentName}.${format}`));
          if (format === 'pdf') assert.equal(bytes.toString('ascii', 0, 5), '%PDF-');
          if (format === 'png') assert.equal(Math.max(...Object.values(nativeImage.createFromBuffer(bytes).getSize())), 4800);
        }
      };
      await exportFiles();
      documentName = '电源图';
      await run("document.querySelector('[data-view=power]').click()");
      const groups = await run(`Array.from(document.querySelectorAll('#drawing g[data-psu]'), group => ({
        id: Number(group.dataset.psu), col: Number(group.dataset.col), start: Number(group.dataset.firstRow), count: Number(group.dataset.count),
        modules: Array.from(group.querySelectorAll('[data-module]'), node => node.dataset.module),
        branches: Array.from(group.querySelectorAll('[data-branch]'), branch => ({ side: branch.dataset.side, modules: Array.from(branch.querySelectorAll('[data-module]'), node => node.dataset.module) }))
      }))`);
      assert.equal(groups.length, 88);
      const allModules = new Set();
      for (const group of groups) {
        assert.equal(group.count, 6);
        assert.equal(group.modules.length, 6);
        assert.equal(group.col, Math.floor((group.id - 1) / 4) + 1);
        assert.equal(group.start, (group.id - 1) % 4 * 6 + 1);
        assert.deepEqual(group.branches.map(branch => branch.side), ['upper', 'left', 'right']);
        assert.deepEqual(group.branches.map(branch => branch.modules), [group.modules.slice(0, 2), group.modules.slice(2, 4), group.modules.slice(4, 6)]);
        for (let i = 0; i < 6; i++) {
          assert.equal(group.modules[i], `R${group.start + i}C${group.col}`);
          assert.equal(allModules.has(group.modules[i]), false);
          allModules.add(group.modules[i]);
        }
      }
      for (let row = 1; row <= 24; row++) for (let col = 1; col <= 22; col++) assert.ok(allModules.has(`R${row}C${col}`));
      assert.equal(allModules.size, 528);
      assert.ok(await run("document.querySelector('#drawing').textContent.includes('17.6kW')"));
      await exportFiles();
      const csv = ['电源编号,模组列,起始行,结束行,模组数,额定功率W,模组编号,上方支路,左侧折返支路,右侧下引支路', ...groups.map(group => `PSU-${group.id},${group.col},${group.start},${group.start + 5},6,200,${group.modules.join(' / ')},${group.branches.map(branch => branch.modules.join(' / ')).join(',')}`)].join('\r\n');
      await fs.writeFile(path.join(output, '供电对应关系.csv'), '\ufeff' + csv);
      const report = `# 参考图实机验证结果\n\n验证对象：已打包 v1.2.3 应用（app.asar），通过原程序表单、生成按钮和导出按钮操作。仅替换保存对话框以指定输出路径，计算、绘图与编码均使用程序本身。\n\n## 参考参数与结果\n\n| 项目 | 程序结果 | 核对 |\n|---|---|---|\n| 模组 | P1.86 / 320×160mm，横装 | 与参考匹配 |\n| 排列 | 22列×24行，共528块 | 通过 |\n| 显示区域 | 7040×3840mm | 通过 |\n| 包边 | 每侧50mm，包框7140×3940mm | 通过 |\n| 分辨率 | 3784×2064 | 通过 |\n| 竖管/横管 | 23/2根，40×20mm，壁厚1mm | 通过 |\n| 结构管 | 102.40m / 93.2kg | 通过 |\n| 包边框 | 22.16m / 51.5kg | 通过 |\n| 理论用钢量 | 144.7kg | 与参考匹配 |\n| 电源分区 | 横向设为1列，竖向6块/组，24÷6=4组/列 | 通过 |\n| 电源数量 | 22×4=88台 | 与参考匹配 |\n| 电源额定总功率 | 88×200W=17.6kW | 与参考匹配 |\n| 支路关系 | 88台×3路=264路，每路2块；上路、左折返、右下引 | 逐路检查通过 |\n| 覆盖关系 | 528块全部覆盖，无遗漏、无重复、不跨列 | 逐组逐块检查通过 |\n| 导出 | 结构图与电源图各自 SVG / PNG / PDF | 通过；PNG长边4800px |\n\n## 分组示例\n\n- PSU-1：第1列第1–6行。\n- PSU-4：第1列第19–24行。\n- PSU-5：第2列第1–6行。\n- PSU-88：第22列第19–24行。\n\n参考图未给出模组实际功耗；验证保留程序示例值15W/块、负载上限80%、输出5V。因此模组标称总功耗7.92kW是示例参数计算结果，不作为参考图匹配结论。17.6kW表示电源额定功率总和，不等于实际耗电量。\n`;
      await fs.writeFile(path.join(output, '验证报告.md'), report);
      console.log(JSON.stringify({ version: '1.2.3', modules: allModules.size, supplies: groups.length, ratedKW: 17.6, steelKG: 144.7, groupsChecked: 88, output }));
      app.exit(0);
    } catch (error) { console.error(error); app.exit(1); }
  });
});
require('../release/win-unpacked/resources/app.asar/electron/main.cjs');
setTimeout(() => { console.error('参考数据验证超时'); app.exit(1); }, 45000).unref();
