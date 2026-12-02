import { presets, defaults, computeModel, fmt } from './model.mjs';
import { renderDrawing } from './drawing.mjs';
import { renderPower, computePower } from './power.mjs';

const form = document.querySelector('#params-form');
const preset = form.elements.preset;
const errorBox = document.querySelector('#form-error');
const status = document.querySelector('#generation-status');
const drawingCaption = document.querySelector('.preview-caption').innerHTML;
const viewNames = { combined: '完整图', modules: '模组排列图', steel: '钢结构图', power: 'LED电源连接图' };
let model, drawing, view = 'combined', zoom = 100, dirty = false, toastTimer;

presets.forEach(([label], index) => preset.add(new Option(label, String(index))));
preset.add(new Option('自定义模组尺寸', 'custom'));

// 从表单读取明确的参数，空竖管数表示按列数自动计算。
function readParams() {
  const data = new FormData(form);
  const params = { preset: data.get('preset'), vertical: data.get('orientation') === 'vertical' };
  for (const key of Object.keys(defaults)) {
    if (['preset', 'vertical', 'rx', 'ry'].includes(key)) continue;
    params[key] = key === 'vtubes' && data.get(key) === '' ? '' : Number(data.get(key));
  }
  const selected = params.preset === 'custom' ? null : presets[Number(params.preset)];
  params.rx = selected ? selected[4] : 0;
  params.ry = selected ? selected[5] : 0;
  return params;
}

// 用默认参数初始化表单。
function fillDefaults() {
  for (const [key, value] of Object.entries(defaults)) {
    if (form.elements[key]) form.elements[key].value = value;
  }
  form.elements.orientation.value = 'horizontal';
}

// 表单编辑后标记预览尚未更新，避免误导出上一次图纸。
function markDirty() {
  dirty = true;
  status.textContent = '● 参数已修改，待生成';
  status.classList.add('dirty');
  errorBox.hidden = true;
}

// 将同一计算结果呈现在图纸与统计卡片中。
function renderResult() {
  drawing = view === 'power' ? renderPower(model) : renderDrawing(model, view);
  document.querySelector('#drawing').innerHTML = drawing.svg;
  document.querySelector('#export-hint').textContent = `${viewNames[view]} · 白色背景 · SVG 矢量图片`;
  document.querySelector('.preview-caption').innerHTML = view === 'power' ? '<span>绿色：电源　紫色：按实际模组位置计算的支路</span><span>每组横向最多3列</span>' : drawingCaption;
  const m = model, p = m.params;
  const stats = [
    ['模组排列', `${p.cols} 列 × ${p.rows} 行`, ''],
    ['显示区域', `${fmt(m.width)}×${fmt(m.height)}`, 'mm'],
    ['包框外尺寸', `${fmt(m.outerWidth)}×${fmt(m.outerHeight)}`, 'mm'],
    ['竖管 / 横管', `${m.verticalCount} / ${p.htubes}`, '根'],
    ['结构形式', m.embedded ? '内嵌式' : '外框式', ''],
    ['管材规格', `${fmt(p.tubeW)}×${fmt(p.tubeH)}`, 'mm'],
    ['每跨宽度', fmt(m.bay), 'mm'],
    ['整屏分辨率', p.preset === 'custom' ? '自定义尺寸' : m.resolution, p.preset === 'custom' ? '' : 'px'],
    ['结构管重量', m.tubeWeight.toFixed(1), 'kg'],
    ['包边框重量', m.frameWeight.toFixed(1), 'kg'],
    ['结构管总长', m.tubeLength.toFixed(2), 'm'],
    ['包边框总长', m.frameLength.toFixed(2), 'm'],
  ];
  if (view === 'power') {
    const power = computePower(m);
    stats.unshift(['电源数量', power.groups.length, '台'], ['横向区域', power.regions, '个'], ['每台实际容量上限', power.capacity, '块'], ['每组横向最多', p.powerGroupColumns, '列'], ['电源额定总功率', power.ratedWatts / 1000, 'kW'], ['模组标称总功耗', power.totalWatts, 'W'], ['输出电压', p.voltage, 'V']);
  }
  document.querySelector('#stats').innerHTML = stats.map(([label, value, unit]) => `<div class="stat"><span>${label}</span><strong>${value}</strong><small>${unit}</small></div>`).join('');
  document.querySelector('#total-kg').textContent = `${m.weight.toFixed(1)} kg`;
  document.querySelector('#total-ton').textContent = `${(m.weight / 1000).toFixed(3)} t`;
}

// 校验并生成快照，导出始终使用该快照。
function generate() {
  if (!form.reportValidity()) return false;
  try {
    model = computeModel(readParams());
    renderResult();
    dirty = false;
    status.textContent = '● 已生成';
    status.classList.remove('dirty');
    errorBox.hidden = true;
    return true;
  } catch (error) {
    drawing = null;
    dirty = true;
    errorBox.textContent = error.message;
    errorBox.hidden = false;
    return false;
  }
}

// 在可滚动的画布中缩放预览，不改变导出尺寸。
function setZoom(value) {
  zoom = Math.min(300, Math.max(50, value));
  document.querySelector('#drawing').style.width = `${zoom}%`;
  document.querySelector('#drawing').style.marginInline = zoom < 100 ? 'auto' : '0';
  document.querySelector('#zoom-label').textContent = `${zoom}%`;
  document.querySelector('#zoom-out').disabled = zoom === 50;
  document.querySelector('#zoom-in').disabled = zoom === 300;
}

// 显示保存成功、取消或失败的反馈。
function toast(message, isError = false) {
  const element = document.querySelector('#toast');
  clearTimeout(toastTimer);
  element.textContent = message;
  element.classList.toggle('error-toast', isError);
  element.hidden = false;
  toastTimer = setTimeout(() => { element.hidden = true; }, 5000);
}

// 将当前独立 SVG 栅格化为指定长边的白底 PNG。
async function rasterize(snapshot, longEdge) {
  const ratio = longEdge / Math.max(snapshot.width, snapshot.height);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(snapshot.width * ratio);
  canvas.height = Math.round(snapshot.height * ratio);
  const image = new Image();
  const url = URL.createObjectURL(new Blob([snapshot.svg], { type: 'image/svg+xml;charset=utf-8' }));
  try {
    image.src = url;
    await image.decode();
    canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
    if (!blob) throw new Error('PNG 编码失败，请降低导出分辨率。');
    return new Uint8Array(await blob.arrayBuffer());
  } finally {
    URL.revokeObjectURL(url);
  }
}

// 导出前同步已修改的参数，再打开系统保存对话框。
async function exportImage(format) {
  if (format === 'pdf' && !window.desktop) { toast('PDF 导出请在桌面程序中使用。', true); return; }
  if ((dirty || !model || !drawing) && !generate()) return;
  const snapshot = drawing;
  const p = model.params;
  const name = `LED-${viewNames[view]}-${p.vertical ? '竖装' : '横装'}-${p.cols}x${p.rows}-${fmt(model.width)}x${fmt(model.height)}mm`;
  const buttons = [document.querySelector('#export-svg'), document.querySelector('#export-png'), document.querySelector('#export-pdf')];
  buttons.forEach(button => { button.disabled = true; });
  try {
    const data = ['svg', 'pdf'].includes(format) ? snapshot.svg : await rasterize(snapshot, Number(document.querySelector('#png-size').value));
    if (window.desktop) {
      const result = await window.desktop.saveImage({ format, data, name, width: snapshot.width, height: snapshot.height });
      toast(result.canceled ? '已取消保存' : `图片已保存：${result.filePath}`);
    } else {
      const url = URL.createObjectURL(new Blob([data], { type: format === 'svg' ? 'image/svg+xml;charset=utf-8' : 'image/png' }));
      const link = document.createElement('a');
      link.href = url;
      link.download = `${name}.${format}`;
      link.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      toast('图片已下载');
    }
  } catch (error) {
    toast(`导出失败：${error.message}`, true);
  } finally {
    buttons.forEach(button => { button.disabled = false; });
  }
}

form.addEventListener('input', markDirty);
form.addEventListener('change', markDirty);
form.addEventListener('submit', event => { event.preventDefault(); generate(); });
preset.addEventListener('change', () => {
  if (preset.value === 'custom') { document.querySelector('#advanced').open = true; return; }
  const [, , width, height] = presets[Number(preset.value)];
  form.elements.mw.value = width;
  form.elements.mh.value = height;
});
for (const key of ['mw', 'mh']) form.elements[key].addEventListener('input', () => { preset.value = 'custom'; });
document.querySelector('#reset').addEventListener('click', () => { fillDefaults(); setZoom(100); generate(); toast('已恢复默认参数'); });
document.querySelectorAll('[data-view]').forEach(button => button.addEventListener('click', () => {
  view = button.dataset.view;
  if (view === 'power') document.querySelector('#power-settings').open = true;
  document.querySelectorAll('[data-view]').forEach(tab => {
    const selected = tab === button;
    tab.classList.toggle('active', selected);
    tab.setAttribute('aria-pressed', String(selected));
  });
  setZoom(100);
  if (dirty) generate();
  else {
    try { renderResult(); }
    catch (error) { drawing = null; dirty = true; document.querySelector('#drawing').replaceChildren(); errorBox.textContent = error.message; errorBox.hidden = false; }
  }
}));
document.querySelector('#zoom-in').addEventListener('click', () => setZoom(zoom + 25));
document.querySelector('#zoom-out').addEventListener('click', () => setZoom(zoom - 25));
document.querySelector('#zoom-reset').addEventListener('click', () => setZoom(100));
document.querySelector('#export-svg').addEventListener('click', () => exportImage('svg'));
document.querySelector('#export-png').addEventListener('click', () => exportImage('png'));
document.querySelector('#export-pdf').addEventListener('click', () => exportImage('pdf'));
fillDefaults();
generate();
