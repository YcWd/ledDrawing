import { mountEffect, setEffectActive } from './effect/app.mjs';

const effect = document.querySelector('#effect-workspace');
let mounted = false;

// 在同一窗口切换工作台，保留两种工具各自的编辑状态。
function switchTool(tool) {
  const isEffect = tool === 'effect';
  if (isEffect && !mounted) { mountEffect(effect); mounted = true; }
  effect.hidden = !isEffect;
  document.querySelector('.workspace').hidden = isEffect;
  document.querySelector('.app-footer').hidden = isEffect;
  document.body.classList.toggle('effect-mode', isEffect);
  document.querySelectorAll('[data-tool]').forEach(button => {
    button.classList.toggle('active', button.dataset.tool === tool);
    button.setAttribute('aria-pressed', String(button.dataset.tool === tool));
  });
  document.querySelector('.brand h1 span').textContent = isEffect ? '效果图视频工具' : '钢结构绘图工具';
  document.querySelector('.brand p').textContent = isEffect ? '场景合成 · 多屏编辑 · 本地导出' : '参数化绘图 · 本地图片导出';
  document.title = isEffect ? 'LED 效果图视频工具' : 'LED 钢结构绘图工具';
  setEffectActive(isEffect);
}

document.querySelectorAll('[data-tool]').forEach(button => button.addEventListener('click', () => switchTool(button.dataset.tool)));
