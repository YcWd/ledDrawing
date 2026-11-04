const { app, BrowserWindow, ipcMain } = require('electron');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const output = path.join(__dirname, '../outputs/text-config-v1.3.0');
const appRoot = process.argv.includes('--packaged') ? path.join(__dirname, '../release/win-unpacked/resources/app.asar') : path.join(__dirname, '..');
let name = 'text-follow';
ipcMain.handle('window-control', () => false);
ipcMain.handle('save-image', async (_event, image) => {
  const filePath = path.join(output, `${name}.${image.format}`);
  await fs.writeFile(filePath, Buffer.from(image.data));
  return { canceled: false, filePath };
});

app.whenReady().then(async () => {
  await fs.mkdir(output, { recursive: true });
  const window = new BrowserWindow({ show: false, frame: false, width: 1440, height: 1000, webPreferences: { preload: path.join(appRoot, 'electron/preload.cjs'), contextIsolation: true, sandbox: true, backgroundThrottling: false } });
  const errors = [];
  window.webContents.on('console-message', event => { if (event.level === 'error') errors.push(event.message); });
  const run = code => window.webContents.executeJavaScript(code);
  await window.loadFile(path.join(appRoot, 'src/index.html'));
  await run("new Promise(resolve=>{const wait=()=>document.querySelector('#drawing svg')?resolve():setTimeout(wait,20);wait();})");
  await run("document.querySelector('[data-tool=effect]').click()");
  // 用真实 Canvas 像素位置验证对齐、字号、滚动、旋转与变形开关。
  const result = await run(`(async()=>{
    const {createScreen}=await import('./effect/model.mjs');
    const {renderScene}=await import('./effect/render.mjs');
    const s=createScreen(99);Object.assign(s,{x:100,y:100,width:600,height:300,text:'TEST',textColor:'#ffffff',textBackground:'#000000',border:0,shadow:false,fontSizePercent:20});
    const scene={width:1000,height:600,backgroundColor:'#000000',screens:[s],annotations:[]};
    const c=document.createElement('canvas');c.width=1000;c.height=600;
    const bounds=(time=0)=>{renderScene(c,scene,new Map(),time);const data=c.getContext('2d').getImageData(0,0,1000,600).data;let x0=1000,x1=-1,y0=600,y1=-1,count=0;for(let y=0;y<600;y++)for(let x=0;x<1000;x++){const i=(y*1000+x)*4;if(data[i]>200&&data[i+1]>200&&data[i+2]>200){x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y);count++;}}return {x:(x0+x1)/2,y:(y0+y1)/2,width:x1-x0+1,height:y1-y0+1,count};};
    const horizontal={};for(const align of ['left','center','right','justify']){s.textAlign=align;horizontal[align]=bounds();}
    s.textAlign='center';const vertical={};for(const align of ['top','middle','bottom']){s.textVerticalAlign=align;vertical[align]=bounds();}
    s.textVerticalAlign='middle';const small=bounds();s.fontSizePercent=40;const large=bounds();s.fontSizePercent=20;
    const still=bounds(0),stillLater=bounds(1);s.textScroll='forward';const forward=bounds(0.2);s.textScroll='backward';const backward=bounds(0.2);s.textScroll='fixed';
    s.textAngle=30;const rotated=bounds();s.textAngle=0;
    s.text='HHHHHHHH';const flat=bounds();s.shape='curve';s.bend=0.8;s.textFollowShape=true;const bent=bounds();s.textFollowShape=false;const unwarped=bounds();
    return {horizontal,vertical,small,large,still,stillLater,forward,backward,rotated,flat,bent,unwarped};
  })()`);
  assert.ok(result.horizontal.left.x < result.horizontal.center.x && result.horizontal.center.x < result.horizontal.right.x);
  assert.ok(result.horizontal.justify.width > result.horizontal.center.width * 2);
  assert.ok(result.vertical.top.y < result.vertical.middle.y && result.vertical.middle.y < result.vertical.bottom.y);
  assert.ok(result.large.height > result.small.height * 1.7);
  assert.deepEqual(result.still, result.stillLater);
  assert.ok(result.forward.x < result.still.x && result.backward.x > result.still.x);
  assert.ok(result.rotated.height > result.still.height);
  assert.ok(Math.abs(result.flat.height - result.unwarped.height) <= 2);
  assert.ok(result.bent.height > result.unwarped.height + 4);
  const field = async (key, value) => run(`(()=>{const e=document.querySelector('[data-screen="${key}"]');if(e.type==='checkbox')e.checked=${JSON.stringify(value)};else e.value=${JSON.stringify(value)};e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));})()`);
  for (const key of ['textAlign','textVerticalAlign','textScroll']) assert.ok(await run(`document.querySelector('[data-screen=${key}]:checked') !== null`));
  await field('text', '字体跟随屏体变形'); await field('shape','curve'); await field('bend',0.7); await field('fontSizePercent',28);
  await run("document.querySelector('[data-font-step=\"2\"]').click()");
  assert.equal(await run("document.querySelector('[data-output=fontSizePercent]').value"), '30%');
  await run("document.querySelector('#ef-undo').click()");
  assert.equal(await run("document.querySelector('[data-output=fontSizePercent]').value"), '28%');
  await field('textAngle',12.5);
  assert.equal(await run("document.querySelector('[data-output=textAngle]').value"), '12.5°');
  await field('textAngle',0);
  await run("document.querySelector('#ef-play').click()");
  for(const follow of [true,false]) {
    await field('textFollowShape',follow); name=follow?'text-follow':'text-flat';
    await run("document.querySelector('#ef-export-png').click()");
    await run("new Promise(resolve=>{const wait=()=>!document.querySelector('#ef-export-png').disabled?resolve():setTimeout(wait,30);wait();})");
  }
  assert.notDeepEqual(await fs.readFile(path.join(output,'text-follow.png')),await fs.readFile(path.join(output,'text-flat.png')));
  await run("document.querySelector('#ef-add').click();document.querySelector('#ef-screen-list button').click()");
  assert.equal(await run("document.querySelector('[data-screen=textFollowShape]').checked"),false);
  assert.equal(await run("document.querySelector('[data-screen=fontSizePercent]').value"),'28');
  await run("document.querySelectorAll('#ef-screen-list button')[1].click();document.querySelector('#ef-delete').click()");
  await run("document.querySelector('[data-screen=textAlign][value=left]').click();document.querySelector('[data-screen=textVerticalAlign][value=top]').click();document.querySelector('[data-screen=textScroll][value=backward]').click()");
  assert.equal(await run("document.querySelector('[data-screen=textAlign]:checked').value"),'left');
  assert.equal(await run("document.querySelector('[data-screen=textVerticalAlign]:checked').value"),'top');
  assert.equal(await run("document.querySelector('[data-screen=textScroll]:checked').value"),'backward');
  window.showInactive();
  await run("document.querySelector('[data-screen=textAlign][value=center]').click();document.querySelector('[data-screen=textVerticalAlign][value=middle]').click();document.querySelector('[data-screen=textScroll][value=fixed]').click();const side=document.querySelector('.ef-right');side.scrollTop+=document.querySelector('#ef-text-section').getBoundingClientRect().top-side.getBoundingClientRect().top-70");
  await new Promise(resolve=>setTimeout(resolve,250));
  await fs.writeFile(path.join(output,'text-controls.png'),(await window.webContents.capturePage()).toPNG());
  assert.deepEqual(errors,[]);
  await fs.writeFile(path.join(output,'pixel-verification.json'),JSON.stringify(result,null,2));
  console.log('文字检查通过：四种水平对齐、三种垂直对齐、双向滚动、比例字号、角度、撤销、独立屏体设置及变形开关的实际像素与PNG导出。');
  app.exit(0);
}).catch(error=>{console.error(error);app.exit(1);});
