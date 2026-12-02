export const template = `
<aside class="ef-sidebar ef-left">
  <div class="ef-sidebar-title"><span>整体配置</span><small>SCENE</small></div>
  <section class="ef-card"><h3>场景背景</h3>
    <label class="ef-upload">＋ 上传背景图片<input id="ef-background" type="file" accept="image/*" hidden></label>
    <p id="ef-bg-name" class="ef-hint">纯色画布 · 请选择现场照片作为背景</p>
    <div class="ef-row"><button id="ef-clear-background" type="button">移除背景</button><label class="ef-color-label">底色<input data-global="backgroundColor" type="color" value="#253248"></label></div>
    <label class="ef-field">背景填充<select data-global="backgroundFit"><option value="cover">等比铺满</option><option value="contain">完整显示</option><option value="stretch">拉伸填充</option></select></label>
    <label class="ef-field">背景缩放 <output data-output="backgroundZoom"></output><input data-global="backgroundZoom" type="range" min="0.2" max="3" step="0.01"></label>
    <label class="ef-field">背景亮度 <output data-output="backgroundBrightness"></output><input data-global="backgroundBrightness" type="range" min="0.1" max="2" step="0.01"></label>
  </section>
  <section class="ef-card"><h3>画布尺寸</h3><div class="ef-row"><label class="ef-field">宽 / px<input id="ef-width" type="number" min="320" max="3840" step="1" value="1920"></label><label class="ef-field">高 / px<input id="ef-height" type="number" min="240" max="3840" step="1" value="1080"></label></div><button id="ef-apply-size" type="button" class="ef-wide">应用画布尺寸</button><p class="ef-hint">画布调整后按比例缩放现有屏体及标注</p></section>
  <section class="ef-card"><h3>编辑选项</h3><label class="ef-check"><input id="ef-mesh" type="checkbox">显示并编辑控制网格</label><label class="ef-check"><input id="ef-guides" type="checkbox" checked>显示选中屏体控制点</label><p class="ef-hint">拖动屏体移动；拖动四角调整透视。开启网格后，可单独拖动网格节点。</p><button id="ef-reset-shape" type="button" class="ef-wide">重置当前屏体变形</button></section>
  <section class="ef-card"><h3>操作提示</h3><p class="ef-hint">点击画面选择屏体；右侧修改当前屏体。<br>Ctrl + Z 撤销，Ctrl + Y 重做。<br>选中屏体后按方向键微调，Shift 加速。<br>Delete 删除屏体，Esc 取消标注。</p></section>
</aside>
<section class="ef-center">
  <div class="ef-toolbar"><div class="ef-toolbar-actions"><button id="ef-undo" type="button" title="撤销 Ctrl+Z">↶ 撤销</button><button id="ef-redo" type="button" title="重做 Ctrl+Y">↷ 重做</button><span class="ef-toolbar-divider"></span><button id="ef-play" type="button">Ⅱ 暂停预览</button></div><div class="ef-toolbar-actions"><span id="ef-canvas-size">1920 × 1080</span><label>缩放<select id="ef-zoom"><option value="fit">适应</option><option value="50">50%</option><option value="100">100%</option><option value="150">150%</option></select></label></div></div>
  <div class="ef-viewport" id="ef-viewport"><div class="ef-stage" id="ef-stage"><canvas id="ef-canvas" width="1920" height="1080" aria-label="效果图预览"></canvas><canvas id="ef-overlay" width="1920" height="1080" tabindex="0" aria-label="屏体拖动和变形编辑画布"></canvas></div></div>
  <div class="ef-bottom"><span id="ef-selection-status">屏体 1 · 平面 · 拖动四角调整形状</span><span>选择框与控制点不参与导出</span></div>
  <div class="ef-progress" id="ef-progress" hidden><div><strong id="ef-progress-label">正在导出视频</strong><button id="ef-cancel-export" type="button">取消</button></div><progress id="ef-progress-value" max="1" value="0"></progress></div>
</section>
<aside class="ef-sidebar ef-right">
  <div class="ef-sidebar-title"><span>屏体配置与导出</span><small>SCREEN</small></div>
  <section class="ef-card"><div class="ef-card-heading"><h3>屏体列表</h3><span id="ef-screen-count"></span></div><div id="ef-screen-list" class="ef-screen-list"></div><div class="ef-row"><button id="ef-add" type="button" class="ef-blue">＋ 添加屏体</button><button id="ef-duplicate" type="button">复制</button><button id="ef-delete" type="button" class="ef-danger">删除</button></div></section>
  <div id="ef-screen-settings">
  <section class="ef-card"><h3>位置与形状</h3><label class="ef-field">名称<input data-screen="name" type="text" maxlength="40"></label>
    <div class="ef-row"><label class="ef-field">X / px<input data-screen="x" type="number" min="-10000" max="10000" step="1"></label><label class="ef-field">Y / px<input data-screen="y" type="number" min="-10000" max="10000" step="1"></label></div>
    <div class="ef-row"><label class="ef-field">宽 / px<input data-screen="width" type="number" min="40" max="7680" step="1"></label><label class="ef-field">高 / px<input data-screen="height" type="number" min="30" max="7680" step="1"></label></div>
    <div class="ef-row"><label class="ef-field">形状<select data-screen="shape"><option value="plane">平面</option><option value="curve">弧形</option><option value="fold">折角</option><option value="cylinder">圆柱</option><option value="free">自由形状</option></select></label><label class="ef-field">旋转 / °<input data-screen="rotation" type="number" min="-180" max="180" step="1"></label></div>
    <label class="ef-field">弧度 / 折角强度<output data-output="bend"></output><input data-screen="bend" type="range" min="0" max="1" step="0.01"></label>
    <div class="ef-row"><label class="ef-field">网格列数<input data-screen="cols" type="number" min="1" max="12" step="1"></label><label class="ef-field">网格行数<input data-screen="rows" type="number" min="1" max="8" step="1"></label></div>
    <div class="ef-row"><button id="ef-lower" type="button">下移一层</button><button id="ef-raise" type="button">上移一层</button></div>
  </section>
  <section class="ef-card"><h3>屏内内容</h3><div class="ef-content-types"><button type="button" data-content="image">图片</button><button type="button" data-content="video">视频</button><button type="button" data-content="text">文字</button><button type="button" data-content="bars">彩条</button></div>
    <div id="ef-media-section"><label class="ef-upload" id="ef-upload-label">＋ 上传屏内素材<input id="ef-media" type="file" accept="image/*,video/*" hidden></label><p id="ef-media-name" class="ef-hint">尚未上传</p><label class="ef-field">填充方式<select data-screen="fit"><option value="cover">等比铺满</option><option value="contain">完整显示</option><option value="stretch">拉伸</option></select></label></div>
    <div class="ef-row"><label id="ef-text-color-setting" class="ef-field">文字颜色<input data-screen="textColor" type="color"></label><label class="ef-field">背景颜色<input data-screen="textBackground" type="color"></label></div>
    <div id="ef-text-section">
      <label class="ef-field">显示文字<textarea data-screen="text" rows="3" maxlength="2000"></textarea></label>
      <fieldset class="ef-text-options"><legend>水平对齐</legend><div class="ef-radio-row">
        <label><input type="radio" name="ef-text-align" data-screen="textAlign" value="left">左对齐</label>
        <label><input type="radio" name="ef-text-align" data-screen="textAlign" value="center">居中</label>
        <label><input type="radio" name="ef-text-align" data-screen="textAlign" value="right">右对齐</label>
        <label><input type="radio" name="ef-text-align" data-screen="textAlign" value="justify">两端对齐</label>
      </div></fieldset>
      <fieldset class="ef-text-options"><legend>垂直对齐</legend><div class="ef-radio-row">
        <label><input type="radio" name="ef-text-vertical" data-screen="textVerticalAlign" value="top">顶部</label>
        <label><input type="radio" name="ef-text-vertical" data-screen="textVerticalAlign" value="middle">居中</label>
        <label><input type="radio" name="ef-text-vertical" data-screen="textVerticalAlign" value="bottom">底部</label>
      </div></fieldset>
      <fieldset class="ef-text-options"><legend>滚动特效</legend><div class="ef-radio-row">
        <label><input type="radio" name="ef-text-scroll" data-screen="textScroll" value="fixed">固定</label>
        <label><input type="radio" name="ef-text-scroll" data-screen="textScroll" value="forward">向前滚动循环</label>
        <label><input type="radio" name="ef-text-scroll" data-screen="textScroll" value="backward">向后滚动循环</label>
      </div></fieldset>
      <label class="ef-field">滚动速度 / px·s⁻¹<input data-screen="textSpeed" type="number" min="0" max="600" step="1"></label>
      <div class="ef-font-size"><span>字号</span><button type="button" data-font-step="-2" aria-label="减小字号">−</button><output data-output="fontSizePercent"></output><button type="button" data-font-step="2" aria-label="增大字号">＋</button></div>
      <input class="ef-font-range" aria-label="字号占屏体高度百分比" data-screen="fontSizePercent" type="range" min="1" max="200" step="1">
      <p class="ef-hint">字号百分比以屏体高度为基准；文字放不下时自动缩小，多行文字支持换行。</p>
      <label class="ef-field">水平角度<output data-output="textAngle"></output><input data-screen="textAngle" type="range" min="-180" max="180" step="0.5"></label>
    </div>
    <label class="ef-field">内容缩放<output data-output="contentZoom"></output><input data-screen="contentZoom" type="range" min="0.2" max="3" step="0.01"></label>
    <label class="ef-field">画面不透明度<output data-output="opacity"></output><input data-screen="opacity" type="range" min="0" max="1" step="0.01"></label>
    <label class="ef-field">亮度<output data-output="brightness"></output><input data-screen="brightness" type="range" min="0.1" max="2" step="0.01"></label>
    <div id="ef-text-follow-setting"><label class="ef-check"><input data-screen="textFollowShape" type="checkbox">画面变形（跟随屏体）</label><p class="ef-hint">开启：文字随曲面、四角及网格变形；关闭：文字保持平面，并自动缩小至屏体轮廓内。滚动文字按所选方向循环进出。</p></div>
  </section>
  <section class="ef-card"><h3>包边与阴影</h3><div class="ef-row"><label class="ef-field">包边 / px<input data-screen="border" type="number" min="0" max="100" step="1"></label><label class="ef-field">包边颜色<input data-screen="borderColor" type="color"></label></div><label class="ef-check"><input data-screen="shadow" type="checkbox">显示屏体投影</label></section>
  <section class="ef-card"><h3>标注设置 <small>每屏独立</small></h3><label class="ef-check"><input data-screen="dimensions" type="checkbox">显示屏体尺寸标注</label><div class="ef-row"><label class="ef-field">实际宽 / mm<input data-screen="physicalWidth" type="number" min="1" max="100000" step="1"></label><label class="ef-field">实际高 / mm<input data-screen="physicalHeight" type="number" min="1" max="100000" step="1"></label></div><div class="ef-row"><label class="ef-field">标注颜色<input data-screen="annotationColor" type="color"></label><label class="ef-field">字号 / px<input data-screen="annotationSize" type="number" min="10" max="100" step="1"></label></div><p class="ef-hint">物理尺寸仅用于标注，不改变画面中的屏体大小。</p></section>
  </div>
  <section class="ef-card"><h3>自定义标注</h3><label class="ef-field">标注文字<input id="ef-annotation-text" type="text" value="尺寸标注" maxlength="80"></label><div class="ef-row"><button type="button" data-annotation="horizontal">＋ 横向</button><button type="button" data-annotation="vertical">＋ 纵向</button><button type="button" data-annotation="free">＋ 自由</button></div><button id="ef-clear-annotations" type="button" class="ef-wide">清空自定义标注</button><p class="ef-hint" id="ef-annotation-hint">选择方向后，在画布按住并拖到终点。</p></section>
  <section class="ef-card ef-export-card"><h3>导出设置</h3><div class="ef-row"><label class="ef-field">分辨率<select id="ef-export-size"><option value="scene">画布原始尺寸</option><option value="1280">长边 1280 px</option><option value="1920" selected>长边 1920 px</option><option value="2560">长边 2560 px</option></select></label><label class="ef-field">视频时长<select id="ef-duration"><option value="5">5 秒</option><option value="10">10 秒</option><option value="15" selected>15 秒</option><option value="30">30 秒</option></select></label></div><label class="ef-field">视频格式<select id="ef-video-format"><option value="mp4" selected>MP4（H.264）</option><option value="webm">WebM（VP8）</option></select></label><button id="ef-export-png" type="button" class="ef-primary ef-wide">↓ 导出 PNG</button><button id="ef-export-video" type="button" class="ef-primary ef-wide">↓ 导出视频</button><p class="ef-hint">视频：MP4 / WebM · 30fps · 无声合成<br>按实际时长录制，导出时请保持程序运行。</p></section>
</aside>
<div class="ef-toast" id="ef-toast" role="status" hidden></div>`;
