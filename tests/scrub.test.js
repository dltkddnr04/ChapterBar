const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const cmd=fs.readFileSync(require('node:path').join(__dirname,'../src/scrub.js'),'utf8');
const state=fs.readFileSync(require('node:path').join(__dirname,'../src/state.js'),'utf8');
function eventTarget(obj={}){
  const events=new Map();
  return Object.assign(obj,{addEventListener(k,fn){if(!events.has(k))events.set(k,new Set());events.get(k).add(fn);},removeEventListener(k,fn){events.get(k)?.delete(fn);},emit(k,e={}){for(const fn of [...(events.get(k)||[])])fn(e);}});
}
function setup(paused=false){
  const seeks=[],timers=new Map();let n=0;
  const v={duration:300,currentTime:42,paused,ended:false,playbackRate:1,pause(){this.paused=true;},play(){this.paused=false;return Promise.resolve();}};
  const bar={getBoundingClientRect:()=>({left:100,width:600,right:700})};
  const p={contains:x=>x===bar,classList:{contains:()=>false},getVideoData:()=>({video_id:'abc'}),seekTo(t){seeks.push(t);v.currentTime=t;},querySelector:()=>null,querySelectorAll:()=>[]};
  const window=eventTarget({PointerEvent:function(){}});
  const document=eventTarget({visibilityState:'visible',querySelector:s=>s==='video.html5-main-video'?v:s==='#movie_player'?p:null});
  const location={hostname:'www.youtube.com',pathname:'/watch',href:'https://www.youtube.com/watch?v=abc'};
  const ctx=vm.createContext({URL,window,document,location,setTimeout:fn=>{timers.set(++n,fn);return n;},clearTimeout:i=>timers.delete(i)});
  const execute=vm.runInContext(cmd,ctx);
  const poll=()=>JSON.parse(vm.runInContext(state,ctx));
  const send=(op,t=0,g='g')=>execute(op,'abc',t,g);
  const event=(x,extra={})=>({button:0,buttons:1,isPrimary:true,pointerId:1,pointerType:'mouse',clientX:x,target:{closest:()=>bar},...extra});
  return {v,p,window,document,location,send,poll,event,seeks,timers,expire(){for(const fn of [...timers.values()])fn();}};
}
let a=setup();
assert.equal(a.send('scrubPreview',100),'ok');assert.equal(a.v.paused,true);
assert.equal(a.send('scrubPreview',100),'ok');assert.deepEqual(a.seeks,[100]);
assert.equal(a.send('scrubPreview',150),'ok');assert.equal(a.send('scrubEnd',180),'ok');assert.equal(a.v.paused,false);assert.deepEqual(a.seeks,[100,150,180]);assert.equal(a.timers.size,0);
a=setup(true);a.send('scrubPreview',20);a.send('scrubEnd',30);assert.equal(a.v.paused,true);
a=setup();a.send('scrubPreview',20);a.expire();assert.equal(a.v.paused,false);assert.equal(a.timers.size,0);
a=setup();a.send('scrubPreview',20);a.send('scrubCancel');assert.equal(a.v.paused,false);
a=setup();a.send('scrubPreview',20);a.window.emit('blur');assert.equal(a.v.paused,false);
a=setup();a.send('scrubPreview',20);a.location.href='https://www.youtube.com/watch?v=other';a.expire();assert.equal(a.v.paused,true);
a=setup();assert.equal(a.poll().scrubbing,false);a.window.emit('pointermove',a.event(400));assert.equal(a.poll().scrubbing,false);
a.window.emit('pointerdown',a.event(400));let s=a.poll();assert.equal(s.scrubbing,true);assert.equal(s.scrubTime,150);assert.equal(s.time,42);
a.window.emit('pointermove',a.event(800));assert.equal(a.poll().scrubTime,300);assert.equal(a.send('scrubPreview',80),'browser-owned');assert.deepEqual(a.seeks,[]);
a.window.emit('pointerup',a.event(800));assert.equal(a.poll().scrubbing,false);
a.window.emit('pointerdown',a.event(200));a.window.emit('pointercancel',a.event(200));assert.equal(a.poll().scrubbing,false);
a.send('scrubPreview',50);a.window.emit('pointerdown',a.event(200));assert.equal(a.v.paused,false);assert.equal(a.poll().scrubbing,true);
a.window.emit('blur');assert.equal(a.poll().scrubbing,false);
console.log('PASS: live seek, final position, pause restoration, lease, cancellation, browser drag and arbitration');
