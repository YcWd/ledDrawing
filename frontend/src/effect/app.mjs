import { createScene, createScreen, shapeNames, surfacePoint, boundary, contains, localDelta } from './model.mjs';
import { renderScene, renderOverlay } from './render.mjs';
import { template } from './template.mjs';

let root, canvas, overlay, scene = createScene(), selected = 1, nextId = 2;
let active = false, playing = true, mounted = false, meshMode = false, guides = true;
let time = 0, lastTime = 0, raf = 0, handles = [], drag = null, annotationMode = null;
let recording = null, toastTimer, nextResource = 1, loading = 0;
const resources = new Map(), history = [], future = [];
const $ = selector => root.querySelector(selector);
const current = () => scene.screens.find(s => s.id === selected);

// 保存编辑前的场景，媒体资源不复制，撤销时仍可使用。
function checkpoint() {
  history.push(structuredClone(scene));
  if (history.length > 60) history.shift();
  future.length = 0;
}

function notify(message, error = false) {
  clearTimeout(toastTimer);
  $('#ef-toast').textContent = message;
  $('#ef-toast').classList.toggle('error', error);
  $('#ef-toast').hidden = false;
  toastTimer = setTimeout(() => { $('#ef-toast').hidden = true; }, 4500);
}

// 区分百分比、角度及0–1比例参数的显示单位。
function formatOutput(key, value) {
  if (key === 'fontSizePercent') return `${Math.round(value)}%`;
  if (key === 'textAngle') return `${value.toFixed(1)}°`;
  return `${Math.round(value * 100)}%`;
}

// 更新表单与屏体列表，不重建输入元素以保留键盘焦点。
function syncControls() {
  const s = current();
  $('#ef-screen-settings').hidden = !s;
  for (const button of [$('#ef-delete'), $('#ef-duplicate'), $('#ef-reset-shape')]) button.disabled = !s;
  $('#ef-screen-count').textContent = `${scene.screens.length} / 8`;
  $('#ef-add').disabled = scene.screens.length >= 8;
  $('#ef-screen-list').replaceChildren(...scene.screens.map(item => {
    const button = document.createElement('button'); button.type = 'button'; button.textContent = item.name;
    button.classList.toggle('active', item.id === selected);
    button.addEventListener('click', () => { selected = item.id; syncControls(); }); return button;
  }));
  root.querySelectorAll('[data-global]').forEach(input => { input.value = scene[input.dataset.global]; });
  if (s) {
    root.querySelectorAll('[data-screen]').forEach(input => {
      if (input.type === 'checkbox') input.checked = s[input.dataset.screen];
      else if (input.type === 'radio') input.checked = input.value === s[input.dataset.screen];
      else input.value = s[input.dataset.screen];
    });
    root.querySelectorAll('[data-content]').forEach(button => button.classList.toggle('active', button.dataset.content === s.content));
    $('#ef-media-section').hidden = !['image', 'video'].includes(s.content);
    $('#ef-text-section').hidden = s.content !== 'text';
    $('#ef-text-color-setting').hidden = s.content !== 'text';
    $('#ef-text-follow-setting').hidden = s.content !== 'text';
    root.querySelector('[data-screen="textSpeed"]').disabled = s.textScroll === 'fixed';
    $('#ef-media').accept = s.content === 'video' ? 'video/*' : 'image/*';
    $('#ef-media-name').textContent = resources.get(s.resource)?.name || '尚未上传';
  }
  root.querySelectorAll('[data-output]').forEach(output => {
    const key = output.dataset.output, value = key in scene ? scene[key] : s?.[key];
    output.value = value === undefined ? '' : formatOutput(key, value);
  });
  $('#ef-bg-name').textContent = resources.get(scene.background)?.name || '纯色画布 · 请选择现场照片作为背景';
  $('#ef-width').value = scene.width; $('#ef-height').value = scene.height;
  $('#ef-canvas-size').textContent = `${scene.width} × ${scene.height}`;
  $('#ef-selection-status').textContent = s ? `${s.name} · ${shapeNames[s.shape]} · ${meshMode ? '拖动网格点局部变形' : '拖动四角调整形状'}` : '暂无屏体，点击右侧添加';
  $('#ef-undo').disabled = history.length === 0; $('#ef-redo').disabled = future.length === 0;
  updateSize(); syncMediaPlayback();
}

// 仅播放当前场景中实际使用的视频，切换工具后暂停。
function syncMediaPlayback() {
  const ids = new Set(scene.screens.filter(s => s.content === 'video').map(s => s.resource));
  for (const [id, resource] of resources) if (resource.kind === 'video') {
    if (active && (playing || recording) && ids.has(id)) resource.element.play().catch(error => notify(`视频无法播放：${error.message}`, true));
    else resource.element.pause();
  }
}

// 画布显示尺寸随视口适配，场景坐标和导出分辨率保持独立。
function updateSize() {
  const viewport = $('#ef-viewport'), stage = $('#ef-stage');
  const zoom = $('#ef-zoom').value;
  const availableWidth = Math.max(160, viewport.clientWidth - 48), availableHeight = Math.max(120, viewport.clientHeight - 48);
  const scale = zoom === 'fit' ? Math.min(availableWidth / scene.width, availableHeight / scene.height) : Number(zoom) / 100;
  stage.style.width = `${scene.width * scale}px`; stage.style.height = `${scene.height * scale}px`;
  for (const element of [canvas, overlay]) {
    if (element.width !== scene.width || element.height !== scene.height) { element.width = scene.width; element.height = scene.height; }
  }
}

// 统一时间轴驱动预览，切换到绘图工具时停止帧循环。
function frame(now) {
  if (!active) { raf = 0; return; }
  if (now - lastTime >= 30) {
    if (playing && !recording && lastTime) time += Math.min(0.1, (now - lastTime) / 1000);
    lastTime = now;
    if (!recording) {
      renderScene(canvas, scene, resources, time);
      handles = renderOverlay(overlay, scene, guides ? selected : null, meshMode, drag?.annotation);
    }
  }
  raf = requestAnimationFrame(frame);
}

export function setEffectActive(value) {
  active = value;
  if (!mounted) return;
  syncMediaPlayback();
  if (active && !raf) { lastTime = 0; raf = requestAnimationFrame(frame); updateSize(); }
}

// 将本地文件解码为图片或静音循环视频，读取失败时保留原场景。
async function loadResource(file, kind) {
  const url = URL.createObjectURL(file);
  const element = document.createElement(kind === 'video' ? 'video' : 'img');
  if (kind === 'video') { element.muted = true; element.loop = true; element.playsInline = true; element.preload = 'auto'; }
  try {
    await new Promise((resolve, reject) => {
      element.addEventListener(kind === 'video' ? 'loadeddata' : 'load', resolve, { once: true });
      element.addEventListener('error', () => reject(new Error('素材格式无法解码，请更换图片或视频格式。')), { once: true });
      element.src = url;
    });
    const id = nextResource++;
    resources.set(id, { element, url, name: file.name, kind }); return id;
  } catch (error) { URL.revokeObjectURL(url); throw error; }
}

function restoreHistory(undo) {
  const from = undo ? history : future, to = undo ? future : history;
  if (!from.length) return;
  to.push(structuredClone(scene)); scene = from.pop();
  if (!current()) selected = scene.screens.at(-1)?.id;
  syncControls();
}

// 拖动屏体、四角和网格节点；一次拖动只产生一条撤销记录。
function bindCanvas() {
  const pointer = event => { const rect = overlay.getBoundingClientRect(); return { x: (event.clientX - rect.left) * scene.width / rect.width, y: (event.clientY - rect.top) * scene.height / rect.height }; };
  overlay.addEventListener('pointerdown', event => {
    if (recording || event.button !== 0) return;
    overlay.focus(); overlay.setPointerCapture(event.pointerId);
    const point = pointer(event);
    if (annotationMode) {
      const s = current();
      drag = { start: point, annotation: { start: point, end: point, label: $('#ef-annotation-text').value || '尺寸标注', color: s?.annotationColor || '#ff5f5f', size: s?.annotationSize || 24 } }; return;
    }
    const threshold = 12 * scene.width / overlay.getBoundingClientRect().width;
    const handle = guides ? handles.find(h => Math.hypot(h.x - point.x, h.y - point.y) < threshold) : null;
    if (!handle) { const hit = [...scene.screens].reverse().find(s => contains(boundary(s), point)); selected = hit?.id; }
    const s = current(); syncControls();
    if (!s) return;
    checkpoint(); drag = { start: point, screen: structuredClone(s), handle };
  });
  overlay.addEventListener('pointermove', event => {
    if (!drag) return;
    const point = pointer(event);
    if (drag.annotation) {
      drag.annotation.end = annotationMode === 'horizontal' ? { x: point.x, y: drag.start.y } : annotationMode === 'vertical' ? { x: drag.start.x, y: point.y } : point;
      return;
    }
    const s = current(), before = drag.screen;
    const dx = point.x - drag.start.x, dy = point.y - drag.start.y;
    if (drag.handle) {
      const delta = localDelta(before, dx, dy);
      if (drag.handle.key !== undefined) {
        const offset = before.mesh[drag.handle.key] || [0, 0];
        s.mesh[drag.handle.key] = [offset[0] + delta[0], offset[1] + delta[1]];
      } else {
        const i = drag.handle.index;
        s.corners[i] = [before.corners[i][0] + delta[0], before.corners[i][1] + delta[1]];
      }
    } else { s.x = Math.round(before.x + dx); s.y = Math.round(before.y + dy); }
  });
  const finish = () => {
    if (!drag) return;
    if (drag.annotation && Math.hypot(drag.annotation.end.x - drag.start.x, drag.annotation.end.y - drag.start.y) > 8) { checkpoint(); scene.annotations.push(drag.annotation); }
    drag = null; annotationMode = null; $('#ef-annotation-hint').textContent = '选择方向后，在画布按住并拖到终点。';
    syncControls();
  };
  overlay.addEventListener('pointerup', finish); overlay.addEventListener('pointercancel', finish);
  overlay.addEventListener('lostpointercapture', finish);
}

// 校验数字输入后更新独立屏体配置，空值与越界值不写入场景。
function bindInputs() {
  for (const input of root.querySelectorAll('[data-screen], [data-global]')) {
    input.addEventListener('focus', () => { input.dataset.editing = ''; });
    input.addEventListener('input', () => {
      if (recording) return;
      if (input.type === 'radio' && !input.checked) return;
      if ((input.type === 'number' || input.type === 'range') && (!input.checkValidity() || !Number.isFinite(input.valueAsNumber) || input.value === '')) return;
      const target = input.dataset.global ? scene : current(); if (!target) return;
      if (input.dataset.editing !== 'yes') { checkpoint(); input.dataset.editing = 'yes'; }
      const key = input.dataset.global || input.dataset.screen;
      const value = input.type === 'checkbox' ? input.checked : ['number', 'range'].includes(input.type) ? input.valueAsNumber : input.value;
      target[key] = value;
      if (key === 'cols' || key === 'rows') target.mesh = {};
      const output = root.querySelector(`[data-output="${key}"]`); if (output) output.value = formatOutput(key, value);
      if (input.tagName === 'SELECT' || ['checkbox', 'radio'].includes(input.type)) syncControls();
    });
    input.addEventListener('change', () => { delete input.dataset.editing; syncControls(); });
  }
}

function outputCanvas() {
  const output = document.createElement('canvas');
  const size = $('#ef-export-size').value;
  const scale = size === 'scene' ? 1 : Number(size) / Math.max(scene.width, scene.height);
  output.width = Math.max(2, Math.round(scene.width * scale / 2) * 2);
  output.height = Math.max(2, Math.round(scene.height * scale / 2) * 2);
  return output;
}

async function saveBlob(blob, format) {
  const data = new Uint8Array(await blob.arrayBuffer());
  const name = `LED效果-${scene.width}x${scene.height}-${new Date().toISOString().replace(/[:.]/g, '-')}`;
  if (window.desktop) {
    const result = await window.desktop.saveImage({ format, data, name });
    notify(result.canceled ? '已取消保存' : `已保存：${result.filePath}`);
  } else {
    const url = URL.createObjectURL(blob), link = document.createElement('a');
    link.href = url; link.download = `${name}.${format}`; link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000); notify('已下载');
  }
}

// PNG 从当前预览时间点重新合成，排除编辑控件。
async function exportPng() {
  if (loading) { notify('素材正在读取，请稍后导出。'); return; }
  const button = $('#ef-export-png'); button.disabled = true;
  try {
    const output = outputCanvas(); renderScene(output, scene, resources, time);
    const blob = await new Promise(resolve => output.toBlob(resolve, 'image/png'));
    if (!blob) throw new Error('图片编码失败。');
    await saveBlob(blob, 'png');
  } catch (error) { notify(`导出失败：${error.message}`, true); }
  finally { button.disabled = false; }
}

// 视频按真实时长录制合成画布，可取消；结束后恢复预览播放状态。
async function exportVideo() {
  if (recording) return;
  if (loading) { notify('素材正在读取，请稍后导出。'); return; }
  const output = outputCanvas(), duration = Number($('#ef-duration').value);
  const format = $('#ef-video-format').value;
  const mimeType = format === 'mp4' ? 'video/mp4;codecs=avc1.640034' : 'video/webm;codecs=vp8';
  if (!MediaRecorder.isTypeSupported(mimeType)) { notify('当前设备不支持所选视频编码，请选择其他格式。', true); return; }
  if (format === 'mp4' && Math.ceil(output.width / 16) * Math.ceil(output.height / 16) > 36864) { notify('MP4 画面过大，请将导出分辨率设为长边 2560 或更小。', true); return; }
  const videos = [...new Set(scene.screens.filter(s => s.content === 'video' && resources.has(s.resource)).map(s => resources.get(s.resource).element))];
  const previousTime = time;
  const positions = videos.map(video => video.currentTime);
  const controls = [...root.querySelectorAll('button,input,select,textarea')].filter(element => element.id !== 'ef-cancel-export').map(element => [element, element.disabled]);
  let stream, timer, recorder;
  recording = { canceled: false };
  document.body.classList.add('effect-recording'); $('#ef-progress').hidden = false;
  document.querySelectorAll('[data-tool]').forEach(button => { button.disabled = true; });
  controls.forEach(([element]) => { element.disabled = true; });
  try {
    for (const video of videos) {
      video.pause();
      if (video.currentTime !== 0) await new Promise((resolve, reject) => {
        video.addEventListener('seeked', resolve, { once: true });
        video.addEventListener('error', () => reject(new Error('视频定位失败')), { once: true });
        video.currentTime = 0;
      });
    }
    if (recording.canceled) return;
    time = 0;
    // 录制画布挂载到预览区，确保 Chromium 按帧提交画面。
    output.className = 'ef-recording-canvas';
    $('#ef-stage').append(output);
    renderScene(output, scene, resources, 0);
    stream = output.captureStream(0);
    recorder = new MediaRecorder(stream, { mimeType, videoBitsPerSecond: 8000000 });
    recording.recorder = recorder;
    const chunks = [];
    const result = new Promise((resolve, reject) => {
      recorder.ondataavailable = event => { if (event.data.size) chunks.push(event.data); };
      recorder.onstop = () => resolve(new Blob(chunks, { type: format === 'mp4' ? 'video/mp4' : 'video/webm' }));
      recorder.onerror = event => reject(event.error);
    });
    await Promise.all(videos.map(video => video.play()));
    recorder.start(500);
    stream.getVideoTracks()[0].requestFrame();
    const started = performance.now();
    timer = setInterval(() => {
      const elapsed = Math.min(duration, (performance.now() - started) / 1000);
      time = elapsed; renderScene(output, scene, resources, elapsed);
      stream.getVideoTracks()[0].requestFrame();
      $('#ef-progress-value').value = elapsed / duration;
      $('#ef-progress-label').textContent = `正在录制 ${elapsed.toFixed(1)} / ${duration} 秒`;
      if (elapsed >= duration && recorder.state === 'recording') { clearInterval(timer); recorder.stop(); }
    }, 1000 / 30);
    const blob = await result;
    clearInterval(timer);
    if (!recording.canceled && blob.size === 0) throw new Error('编码器未生成视频，请降低导出分辨率。');
    if (recording.canceled) notify('已取消视频导出');
    else { $('#ef-progress-label').textContent = '编码完成，正在保存…'; await saveBlob(blob, format); }
  } catch (error) { notify(`视频导出失败：${error.message}`, true); }
  finally {
    clearInterval(timer);
    if (recorder?.state === 'recording') recorder.stop();
    stream?.getTracks().forEach(track => track.stop());
    output.remove();
    videos.forEach((video, i) => { video.pause(); video.currentTime = positions[i]; });
    time = previousTime; recording = null;
    $('#ef-progress').hidden = true; document.body.classList.remove('effect-recording');
    document.querySelectorAll('[data-tool]').forEach(button => { button.disabled = false; });
    controls.forEach(([element, disabled]) => { element.disabled = disabled; });
    syncMediaPlayback();
  }
}

// 初始化三栏工作台，并绑定素材、屏体管理、编辑及导出操作。
export function mountEffect(container) {
  root = container; root.innerHTML = template; mounted = true;
  canvas = $('#ef-canvas'); overlay = $('#ef-overlay');
  bindInputs(); bindCanvas();
  root.querySelectorAll('[data-font-step]').forEach(button => button.addEventListener('click', () => {
    if (!current() || recording) return;
    checkpoint();
    current().fontSizePercent = Math.max(1, Math.min(200, current().fontSizePercent + Number(button.dataset.fontStep)));
    syncControls();
  }));
  $('#ef-background').addEventListener('change', async event => {
    const file = event.target.files[0]; if (!file) return;
    loading++;
    try { const id = await loadResource(file, 'image'); checkpoint(); scene.background = id; syncControls(); }
    catch (error) { notify(error.message, true); }
    finally { loading--; event.target.value = ''; }
  });
  $('#ef-media').addEventListener('change', async event => {
    const file = event.target.files[0], s = current(); if (!file || !s) return;
    const kind = s.content;
    loading++;
    try {
      const id = await loadResource(file, kind);
      if (scene.screens.includes(s)) { checkpoint(); s.resource = id; s.content = kind; syncControls(); }
    } catch (error) { notify(error.message, true); }
    finally { loading--; event.target.value = ''; }
  });
  $('#ef-clear-background').addEventListener('click', () => { checkpoint(); scene.background = null; syncControls(); });
  $('#ef-add').addEventListener('click', () => {
    if (scene.screens.length >= 8) return;
    checkpoint(); const s = createScreen(nextId++);
    s.width = scene.width * 0.45; s.height = scene.height * 0.25; s.x = (scene.width - s.width) / 2; s.y = (scene.height - s.height) / 2;
    scene.screens.push(s); selected = s.id; syncControls();
  });
  $('#ef-duplicate').addEventListener('click', () => {
    if (!current() || scene.screens.length >= 8) return;
    checkpoint(); const s = structuredClone(current()); s.id = nextId++; s.name += ' 副本'; s.x += 40; s.y += 40;
    scene.screens.push(s); selected = s.id; syncControls();
  });
  $('#ef-delete').addEventListener('click', () => { if (!current()) return; checkpoint(); scene.screens = scene.screens.filter(s => s.id !== selected); selected = scene.screens.at(-1)?.id; syncControls(); });
  for (const [id, delta] of [['ef-raise', 1], ['ef-lower', -1]]) $(`#${id}`).addEventListener('click', () => {
    const index = scene.screens.findIndex(s => s.id === selected), to = index + delta;
    if (index < 0 || to < 0 || to >= scene.screens.length) return;
    checkpoint(); [scene.screens[index], scene.screens[to]] = [scene.screens[to], scene.screens[index]]; syncControls();
  });
  root.querySelectorAll('[data-content]').forEach(button => button.addEventListener('click', () => {
    if (!current()) return;
    checkpoint(); current().content = button.dataset.content;
    const resource = resources.get(current().resource); if (resource && resource.kind !== current().content) current().resource = null;
    syncControls();
  }));
  $('#ef-apply-size').addEventListener('click', () => {
    const width = $('#ef-width').valueAsNumber, height = $('#ef-height').valueAsNumber;
    if (!$('#ef-width').checkValidity() || !$('#ef-height').checkValidity() || !Number.isInteger(width) || !Number.isInteger(height)) { notify('画布宽度应为 320–3840，高度为 240–3840 的整数。', true); return; }
    checkpoint(); const sx = width / scene.width, sy = height / scene.height;
    for (const s of scene.screens) { s.x *= sx; s.y *= sy; s.width *= sx; s.height *= sy; }
    for (const a of scene.annotations) for (const p of [a.start, a.end]) { p.x *= sx; p.y *= sy; }
    scene.width = width; scene.height = height; syncControls();
  });
  $('#ef-mesh').addEventListener('change', event => { meshMode = event.target.checked; syncControls(); });
  $('#ef-guides').addEventListener('change', event => { guides = event.target.checked; });
  $('#ef-reset-shape').addEventListener('click', () => { const s = current(); if (!s) return; checkpoint(); s.mesh = {}; s.corners = [[0, 0], [0, 0], [0, 0], [0, 0]]; s.rotation = 0; s.shape = 'plane'; syncControls(); });
  $('#ef-play').addEventListener('click', () => { playing = !playing; $('#ef-play').textContent = playing ? 'Ⅱ 暂停预览' : '▷ 播放预览'; syncMediaPlayback(); });
  $('#ef-undo').addEventListener('click', () => restoreHistory(true)); $('#ef-redo').addEventListener('click', () => restoreHistory(false));
  $('#ef-zoom').addEventListener('change', updateSize);
  new ResizeObserver(() => requestAnimationFrame(updateSize)).observe($('#ef-viewport'));
  root.querySelectorAll('[data-annotation]').forEach(button => button.addEventListener('click', () => { annotationMode = button.dataset.annotation; $('#ef-annotation-hint').textContent = '标注模式：在画布拖动绘制，Esc 取消。'; }));
  $('#ef-clear-annotations').addEventListener('click', () => { checkpoint(); scene.annotations = []; syncControls(); });
  $('#ef-export-png').addEventListener('click', exportPng); $('#ef-export-video').addEventListener('click', exportVideo);
  $('#ef-cancel-export').addEventListener('click', () => { if (!recording) return; recording.canceled = true; if (recording.recorder?.state === 'recording') recording.recorder.stop(); });
  window.addEventListener('keydown', event => {
    if (!active || recording || /INPUT|TEXTAREA|SELECT/.test(event.target.tagName)) return;
    if (event.ctrlKey && event.key.toLowerCase() === 'z') { event.preventDefault(); restoreHistory(!event.shiftKey); }
    if (event.ctrlKey && event.key.toLowerCase() === 'y') { event.preventDefault(); restoreHistory(false); }
    if (event.key === 'Delete') { event.preventDefault(); $('#ef-delete').click(); }
    if (event.key === 'Escape') { drag = null; annotationMode = null; $('#ef-annotation-hint').textContent = '选择方向后，在画布按住并拖到终点。'; }
    if (current() && ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(event.key)) {
      event.preventDefault(); checkpoint(); const step = event.shiftKey ? 10 : 1;
      current().x += event.key === 'ArrowLeft' ? -step : event.key === 'ArrowRight' ? step : 0;
      current().y += event.key === 'ArrowUp' ? -step : event.key === 'ArrowDown' ? step : 0; syncControls();
    }
  });
  syncControls();
}
