const maximizeButton = document.querySelector('#window-maximize');

// 同步最大化与还原图标，兼容拖动、双击和系统快捷键改变窗口状态。
function updateMaximized(maximized) {
  const label = maximized ? '向下还原' : '最大化';
  maximizeButton.title = label;
  maximizeButton.setAttribute('aria-label', label);
  document.querySelector('#window-maximize-icon').setAttribute('d', maximized
    ? 'M5.5 5.5h-3v8h8v-3M5.5 2.5h8v8h-8z'
    : 'M3.5 3.5h9v9h-9z');
}

if (window.desktop) {
  document.documentElement.classList.add('desktop');
  document.querySelector('#window-controls').hidden = false;
  document.querySelector('#window-minimize').addEventListener('click', () => window.desktop.minimize());
  maximizeButton.addEventListener('click', () => window.desktop.toggleMaximize());
  document.querySelector('#window-close').addEventListener('click', () => window.desktop.closeWindow());
  window.desktop.onMaximized(updateMaximized);
  updateMaximized(await window.desktop.isMaximized());
}
