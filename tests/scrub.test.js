const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const cmd=fs.readFileSync(require('node:path').join(__dirname,'../src/scrub.js'),'utf8');
const state=fs.readFileSync(require('node:path').join(__dirname,'../src/state.js'),'utf8');
const session=fs.readFileSync(require('node:path').join(__dirname,'../src/session.js'),'utf8');
function eventTarget(obj={}){
  const events=new Map();
  return Object.assign(obj,{addEventListener(k,fn){if(!events.has(k))events.set(k,new Set());events.get(k).add(fn);},removeEventListener(k,fn){events.get(k)?.delete(fn);},emit(k,e={}){for(const fn of [...(events.get(k)||[])])fn({...e,type:k});}});
}
function setup(paused=false,ignoreEvents=false){
  const seeks=[],events=[],timers=new Map();let n=0,held=false,scans=0,layoutReads=0,now=10000,sliderValue=null,tipValue=null;
  const v={duration:300,currentTime:42,paused,ended:false,playbackRate:1,pause(){this.paused=true;},play(){this.paused=false;return Promise.resolve();}};
  const window=eventTarget({PointerEvent:function(){}});
  let bar={getBoundingClientRect:()=>{layoutReads++;return {left:100,top:50,width:600,height:10,right:700};},contains:x=>x===bar,getAttribute:k=>sliderValue===null?null:({'aria-valuemin':'0','aria-valuemax':'300','aria-valuenow':String(sliderValue)}[k]??null),dispatchEvent(e){
    events.push(e);window.emit(e.type,{...e,target:{closest:()=>bar}});
    if(ignoreEvents)return true;
    if(e.type==='mousedown'){held=true;v.pause();}
    if(e.type==='mouseup'&&held){held=false;v.currentTime=(e.clientX-100)/2;}
    return true;
  }};
  let p={contains:x=>x===bar,classList:{contains:()=>false},getVideoData:()=>({video_id:'abc'}),seekTo(t){seeks.push(t);v.currentTime=t;},querySelector:s=>s==='.ytp-progress-bar'?bar:s.startsWith('.ytp-tooltip')&&tipValue!==null?{textContent:tipValue,getClientRects:()=>[{}]}:null,querySelectorAll:()=>{scans++;return [];}};
  const document=eventTarget({visibilityState:'visible',elementFromPoint:()=>bar,querySelector:s=>s==='video.html5-main-video'?v:s==='#movie_player'?p:null});
  const location={hostname:'www.youtube.com',pathname:'/watch',href:'https://www.youtube.com/watch?v=abc'};
  class MouseEvent{constructor(type,init){Object.assign(this,init,{type,isTrusted:false});}}
  const ctx=vm.createContext({URL,window,document,location,MouseEvent,Date:{now:()=>now},setTimeout:fn=>{timers.set(++n,fn);return n;},clearTimeout:i=>timers.delete(i)});
  const execute=vm.runInContext(cmd,ctx);
  const poll=(fast=false)=>JSON.parse(vm.runInContext(state.replace('/*CHAPTERBAR_FAST*/ false',String(fast)),ctx));
  const send=(op,t=0,g='g',bounds=null)=>execute(op,'abc',t,g,bounds);
  const event=(x,extra={})=>({button:0,buttons:1,isPrimary:true,isTrusted:true,pointerId:1,pointerType:'mouse',clientX:x,target:{closest:()=>bar},...extra});
  const claim=vm.runInContext(session,ctx);
  return {v,get p(){return p;},window,document,location,send,poll,claim,event,seeks,events,timers,scans:()=>scans,layoutReads:()=>layoutReads,setSlider(t){sliderValue=t;},setTip(t){tipValue=t;},advance(ms){now+=ms;},replacePlayer(){const old=p;bar={...bar,getBoundingClientRect:()=>({left:0,top:50,width:900,height:10,right:900})};p={...old};},expire(){for(const fn of [...timers.values()])fn();}};
}
let a=setup();a.poll();
assert.equal(a.send('scrubPreview',100),'ok');assert.equal(a.v.paused,true);
assert.deepEqual(a.events.map(e=>e.type),['mouseover','mousemove','mousedown','mousemove']);
assert.equal(a.v.currentTime,42);assert.equal(a.poll().scrubbing,false);
assert.equal(a.send('scrubPreview',100),'ok');assert.equal(a.send('scrubPreview',150),'ok');
assert.equal(a.events.at(-1).clientX,400);assert.equal(a.send('scrubEnd',180),'ok');assert.equal(a.v.paused,false);assert.equal(a.v.currentTime,180);assert.deepEqual(a.seeks,[]);assert.equal(a.timers.size,0);
a=setup(true);a.send('scrubPreview',20);a.send('scrubEnd',30);assert.equal(a.v.paused,true);
// Reproduce the player's rounded mouse-up crossing a fractional boundary.
a=setup(true);a.send('scrubPreview',99.75,'bounded',[10,99.75]);
const boundedSession=a.window.__chapterBarNativeScrubV1;
const emit=boundedSession.emit;
boundedSession.emit=(type,point,buttons,over)=>{const result=emit(type,point,buttons,over);if(type==='mouseup')a.v.currentTime=100;return result;};
assert.equal(a.send('scrubEnd',100,'bounded',[10,99.75]),'ok');
assert.equal(a.v.currentTime,99.75);assert.equal(a.v.paused,true);
assert.equal(a.send('scrubEnd',20,'bad',[100,10]),'invalid');
a=setup();a.send('scrubPreview',50,'bounded',[10,99.75]);a.send('scrubEnd',-1,'bounded',[10,99.75]);assert.equal(a.v.currentTime,10);assert.equal(a.v.paused,false);
console.log('PASS: bounded carousel scrub commit stays inside chapter despite rounded player mouse-up');
{
  // YouTube gives individual chapters a different scale. Test with a
  // conspicuous gap, then resize and detach the target during the gesture.
  const r=setup(true);r.poll();
  r.window.__chapterBarStateSnapshot={id:'abc',duration:300,chapters:[{start:0},{start:100}]};
  const bar=r.p.querySelector('.ytp-progress-bar');
  let width=360,attached=true,scans=0;
  const nodes=[{getBoundingClientRect:()=>({left:100,width:200})},
               {getBoundingClientRect:()=>({left:340,width})}];
  bar.querySelectorAll=()=>{scans++;return nodes;};
  bar.contains=node=>node===bar||(attached&&nodes.includes(node));
  assert.equal(r.send('scrubPreview',200),'ok');assert.equal(r.events.at(-1).clientX,520);
  r.send('scrubPreview',100);assert.equal(r.events.at(-1).clientX,341);
  r.send('scrubPreview',99.99);assert.equal(r.events.at(-1).clientX,299);
  nodes[0].getBoundingClientRect=()=>({left:100.25,width:199.5});
  r.send('scrubPreview',99.98);assert.equal(r.events.at(-1).clientX,299);
  nodes[0].getBoundingClientRect=()=>({left:100,width:200});
  width=320;r.send('scrubPreview',200);assert.equal(r.events.at(-1).clientX,500);
  r.send('scrubPreview',50);assert.equal(r.events.at(-1).clientX,200);
  attached=false;r.send('scrubPreview',150);assert.equal(r.events.at(-1).clientX,400);
  assert.equal(scans,1);assert.equal(r.v.currentTime,42);assert.deepEqual(r.seeks,[]);
  // A dispatched mouse-up can report seeking=true for a wrong rounded
  // position. Only a verified release may correct the final media time.
  attached=true;width=360;r.v.seeking=true;
  assert.equal(r.send('scrubEnd',200.123),'ok');
  assert.equal(r.window.__chapterBarCommandEvidence.fallback,true);
  assert.equal(r.v.currentTime,200.123);assert.equal(r.v.paused,true);
}
console.log('PASS: chapter gaps, resize, detached segment, and a wrong in-flight seek on release');
a=setup();a.send('scrubPreview',20);a.expire();assert.equal(a.v.paused,false);assert.equal(a.timers.size,0);assert.equal(a.v.currentTime,42);
a=setup();a.send('scrubPreview',20);a.send('scrubCancel');assert.equal(a.v.paused,false);assert.equal(a.v.currentTime,42);
a=setup();a.send('scrubPreview',20);a.window.emit('blur');assert.equal(a.v.paused,false);assert.equal(a.v.currentTime,42);
// In WebKit a captured blur from ytd-app follows pointerdown and mousedown
// when YouTube transfers focus to the progress bar.
a=setup();a.poll();a.window.emit('pointerdown',a.event(200));a.window.emit('mousedown',a.event(200));
a.window.emit('blur',{target:{tagName:'YTD-APP'}});a.window.emit('pointermove',a.event(500));
assert.equal(a.poll(true).scrubTime,200);
a.window.emit('blur',{target:a.window});assert.equal(a.poll(true).scrubbing,false);
a.send('scrubPreview',65);a.window.emit('blur',{target:a.p});
assert.ok(a.window.__chapterBarNativeScrubV1);assert.equal(a.v.paused,true);
a.window.emit('blur',{target:a.window});assert.equal(a.window.__chapterBarNativeScrubV1,undefined);
assert.equal(a.v.paused,false);assert.equal(a.v.currentTime,42);
console.log('PASS: player focus transfer preserves both gestures and window blur cancels them');
for(const state of ['ad','route','metadata']){
  a=setup();a.poll();a.window.emit('pointerdown',a.event(200));a.window.emit('pointermove',a.event(550));
  const oldURL=a.location.href;
  if(state==='ad')a.p.classList.contains=name=>name==='ad-showing';
  if(state==='route')a.location.href='https://www.youtube.com/watch?v=xyz';
  if(state==='metadata')a.v.duration=NaN;
  assert.equal(a.poll(true).active,false);
  a.location.href=oldURL;a.v.duration=300;a.p.classList.contains=()=>false;
  assert.equal(a.poll(true).scrubbing,false);
}
a=setup();a.poll();a.window.emit('pointerdown',a.event(200));
a.window.emit('pointermove',a.event(450));a.replacePlayer();
assert.equal(a.poll(true).scrubTime,150,'rebind to the same video using the new bar geometry');
console.log('PASS: inactive reads clear lost releases and same-video replacement retains pending movement');
a=setup();a.send('scrubPreview',20);a.location.href='https://www.youtube.com/watch?v=other';a.expire();assert.equal(a.v.paused,true);
a=setup();assert.equal(a.poll().scrubbing,false);a.window.emit('pointermove',a.event(400));assert.equal(a.poll().scrubbing,false);
a.window.emit('pointerdown',a.event(400,{isTrusted:false}));assert.equal(a.poll().scrubbing,false);
a.window.emit('pointerdown',a.event(400));let s=a.poll();assert.equal(s.scrubbing,true);assert.equal(s.scrubTime,150);assert.equal(s.time,42);
let count=a.scans();a.window.emit('pointermove',a.event(800));assert.equal(a.poll(true).scrubTime,300);assert.equal(a.scans(),count);
assert.equal(a.send('scrubPreview',80),'browser-owned');assert.deepEqual(a.seeks,[]);
a.window.emit('pointerup',a.event(800));assert.equal(a.poll(true).scrubbing,false);
a.window.emit('pointerdown',a.event(200));a.window.emit('pointercancel',a.event(200));assert.equal(a.poll().scrubbing,false);
a.send('scrubPreview',50);a.window.emit('pointerdown',a.event(200));assert.equal(a.v.paused,false);assert.equal(a.poll().scrubbing,true);
a.window.emit('blur');assert.equal(a.poll().scrubbing,false);
a=setup();a.send('scrubEnd',90);assert.equal(a.v.currentTime,90);assert.deepEqual(a.seeks,[]);
a.send('seek',120,'');assert.deepEqual(a.seeks,[120]);
a=setup();a.p.querySelector=()=>null;assert.equal(a.send('scrubPreview',20),'scrub-ui-unavailable');assert.deepEqual(a.seeks,[]);
// A native synthetic scrub must not be stolen by the fullscreen recovery
// heuristic. A genuine browser pointer-down still preempts it.
a=setup();a.poll();a.document.emit('fullscreenchange');a.send('scrubPreview',90);
a.window.emit('pointermove',a.event(450));assert.equal(a.poll(true).scrubbing,false);
assert.ok(a.window.__chapterBarNativeScrubV1);
a.window.emit('pointerdown',a.event(450));assert.equal(a.poll(true).scrubbing,true);
assert.equal(a.window.__chapterBarNativeScrubV1,undefined);
a.window.emit('pointerup',a.event(450));assert.equal(a.poll(true).scrubSettling,true);
a.send('scrubPreview',70,'new');assert.equal(a.poll(true).scrubSettling,false);
a.send('scrubCancel',0,'new');
// Fullscreen regression: capture the first gesture before the next native poll,
// even if YouTube replaced the progress bar and player.
a=setup();a.poll();a.replacePlayer();a.document.emit('fullscreenchange');
a.window.emit('pointerdown',a.event(450));assert.equal(a.poll().scrubbing,true);assert.equal(a.poll().scrubTime,150);
a.window.emit('pointerup',a.event(450));assert.equal(a.poll().scrubbing,false);
// Safari may deliver only mouse events on the first fullscreen gesture.
a=setup();a.poll();a.document.emit('webkitfullscreenchange');
a.window.emit('mousedown',a.event(400));assert.equal(a.poll().scrubTime,150);
a.window.emit('mousemove',a.event(500));assert.equal(a.poll(true).scrubTime,200);
a.window.emit('mouseup',a.event(500));assert.equal(a.poll().scrubbing,false);
// Lost down: recover a held move, but never an unpressed hover.
a=setup();a.poll();a.document.emit('fullscreenchange');
a.window.emit('pointermove',a.event(500,{buttons:0}));assert.equal(a.poll().scrubbing,false);
a.window.emit('pointermove',a.event(500));assert.equal(a.poll().scrubbing,true);assert.equal(a.poll().scrubTime,200);
a.window.emit('pointermove',a.event(500,{buttons:0}));assert.equal(a.poll().scrubbing,false);
// A first down retargeted to the fullscreen root is recovered through its composed path.
a=setup();a.poll();a.document.emit('fullscreenchange');const e=a.event(400);
a.window.emit('pointerdown',{...e,target:{},composedPath:()=>[e.target]});assert.equal(a.poll().scrubTime,150);
a.window.emit('pointercancel',a.event(400));assert.equal(a.poll().scrubbing,false);
// Release while YouTube still exposes the old media time.
a=setup();a.poll();a.window.emit('pointerdown',a.event(200));
a.window.emit('pointermove',a.event(500));a.window.emit('pointerup',a.event(600));
let released=a.poll(true);assert.equal(released.scrubbing,false);assert.equal(released.scrubSettling,true);assert.equal(released.scrubTime,200);assert.equal(released.time,42);
a.advance(100);a.v.seeking=true;a.v.currentTime=230;assert.equal(a.poll(true).scrubSettling,true);assert.equal(a.poll(true).scrubTime,230);
a.v.currentTime=250;a.v.seeking=false;a.document.emit('seeked',{target:a.v});assert.equal(a.poll(true).scrubSettling,false);
a=setup();a.poll();a.window.emit('pointerdown',a.event(400));a.window.emit('pointerup',a.event(400));a.advance(400);
assert.equal(a.poll(true).scrubSettling,false);
a=setup();a.poll();a.window.emit('pointerdown',a.event(400));a.window.emit('pointercancel',a.event(400));assert.equal(a.poll(true).scrubSettling,false);
a.v.readyState=2;assert.equal(a.poll(true).advancing,false);a.v.readyState=4;assert.equal(a.poll(true).advancing,true);
// The actual YouTube preview can differ significantly from pointer geometry.
a=setup();a.setSlider(42);a.poll();a.window.emit('pointerdown',a.event(600));
a.setSlider(110);assert.equal(a.poll(true).scrubTime,110);assert.equal(a.poll(true).scrubSource,'player-slider');
a.setTip('1:30');a.window.emit('pointermove',a.event(650));assert.equal(a.poll(true).scrubTime,90);
a.window.emit('pointerup',a.event(700));assert.equal(a.poll(true).scrubTime,90);
a.advance(130);a.v.currentTime=91;a.v.seeking=true;assert.equal(a.poll(true).scrubTime,91);
a.v.seeking=false;a.document.emit('seeked',{target:a.v});assert.equal(a.poll(true).scrubSettling,false);
console.log('PASS: actual preview clock, slider, no mouse-up overshoot, bounded settling and authoritative seek');

let ignored=setup(true,true);ignored.poll();
assert.equal(ignored.send('scrubPreview',200),'ok');
assert.equal(ignored.window.__chapterBarCommandEvidence.observed,false);
assert.equal(ignored.send('scrubEnd',200),'ok');
assert.equal(ignored.window.__chapterBarCommandEvidence.delivered,true);
assert.equal(ignored.window.__chapterBarCommandEvidence.confirmed,true);
assert.equal(ignored.window.__chapterBarCommandEvidence.fallback,true);
assert.equal(ignored.v.currentTime,200);
let verified=setup(true);verified.poll();verified.send('scrubPreview',200);verified.send('scrubEnd',200);
assert.equal(verified.window.__chapterBarCommandEvidence.confirmed,true);
console.log('PASS: ignored synthetic events recover on release with real media-clock evidence');
// Both timeline modes use the same unbounded protocol. A missing progress
// bar must never seek while previewing, but release still commits.
let missing=setup(true);missing.p.querySelector=()=>null;
assert.equal(missing.send('scrubPreview',200),'scrub-ui-unavailable');
assert.equal(missing.v.currentTime,42);
assert.equal(missing.send('scrubEnd',200),'ok');
assert.equal(missing.v.currentTime,200);
assert.equal(missing.window.__chapterBarCommandEvidence.fallback,true);
let lost=setup();lost.send('scrubPreview',90);lost.p.contains=()=>false;
assert.equal(lost.send('scrubEnd',120),'ok');assert.equal(lost.v.currentTime,120);assert.equal(lost.v.paused,false);
let owner=setup(true);owner.poll();owner.window.emit('pointerdown',owner.event(400));
assert.equal(owner.send('scrubEnd',200),'browser-owned');assert.equal(owner.v.currentTime,42);
let stale=setup(true);stale.location.href='https://www.youtube.com/watch?v=other';
assert.equal(stale.send('scrubEnd',200),'stale');assert.equal(stale.v.currentTime,42);
console.log('PASS: missing/replaced UI fallback, no preview media writes and no stale/browser-owned commits');

(async()=>{
  let x=setup();x.poll();x.send('scrubPreview',150);x.replacePlayer();x.poll();assert.equal(x.window.__chapterBarNativeScrubV1,undefined);assert.equal(x.timers.size,0);
  x=setup();x.poll();assert.equal(x.send('toggle',0,'pause-1'),'ok');assert.equal(x.poll(true).playback.status,'delivered');assert.equal(x.v.paused,true);
  x.v.play=()=>Promise.reject(Error('denied'));assert.equal(x.send('toggle',0,'play-1'),'ok');await new Promise(resolve=>setImmediate(resolve));assert.equal(x.poll(true).playback.status,'rejected');assert.equal(x.v.paused,true);
  x.v.play=()=>{x.v.paused=false;return Promise.resolve();};assert.equal(x.send('toggle',0,'play-2'),'ok');await new Promise(resolve=>setImmediate(resolve));assert.equal(x.poll(true).playback.status,'delivered');assert.equal(x.poll(true).paused,false);
  console.log('PASS: scrub cancellation, replaced player cleanup and asynchronous playback receipts');
})().catch(e=>{console.error(e);process.exitCode=1;});

 // Native restarts must dispose old closures and cancel an abandoned gesture.
{
  const r=setup();
  assert.equal(r.claim('process-A'),true);
  r.poll();const browser=r.window.__chapterBarBrowserScrubV1;
  const revision=r.window.__chapterBarPresentationV1;
  r.window.__chapterBarDocumentToken='document';
  assert.equal(r.send('scrubPreview',120),'ok');
  const native=r.window.__chapterBarNativeScrubV1;
  r.claim('process-A');
  assert.equal(r.window.__chapterBarNativeScrubV1,native);
  assert.equal(r.window.__chapterBarBrowserScrubV1,browser);
  assert.equal(r.timers.size,1);
  r.claim('process-B');
  assert.equal(r.window.__chapterBarNativeScrubV1,undefined);
  assert.equal(r.window.__chapterBarBrowserScrubV1,undefined);
  assert.equal(r.window.__chapterBarStateSnapshot,undefined);
  assert.equal(r.window.__chapterBarDocumentToken,'document');
  assert.equal(r.timers.size,0);
  assert.equal(r.v.currentTime,42);
  assert.equal(r.v.paused,false);
  r.poll();assert.notEqual(r.window.__chapterBarBrowserScrubV1,browser);
  assert.notEqual(r.window.__chapterBarPresentationV1,revision);
  const oldRevision=revision.value;
  r.document.emit('fullscreenchange');
  assert.equal(revision.value,oldRevision);
  assert.equal(r.window.__chapterBarPresentationV1.value,1);
  r.window.emit('pointerdown',r.event(400));
  assert.equal(r.poll(true).scrubbing,true);
  assert.equal(browser.active,false);
  r.claim('process-C');r.poll();
  assert.equal(r.poll(true).scrubbing,false);
  r.window.emit('pointerdown',r.event(400));
  assert.equal(r.poll(true).scrubTime,150);
  r.window.emit('pointerup',r.event(400));
  assert.equal(r.poll(true).scrubbing,false);
  assert.equal(r.send('scrubPreview',70,'new'),'ok');
  assert.equal(r.send('scrubEnd',100,'new'),'ok');
  assert.equal(r.v.currentTime,100);
}
{
  const r=setup();let released=null;
  const legacyRevision={value:3};
  r.window.__chapterBarPresentationV1=legacyRevision;
  r.window.__chapterBarNativeScrubV1={release:mode=>{released=mode;}};
  r.claim('migration');assert.equal(released,false);
  r.poll();assert.equal(r.window.__chapterBarPresentationV1,legacyRevision);
}
console.log('PASS: native process generation isolation, abandoned gesture cleanup, listener disposal, migration and bidirectional recovery');

// Whole-second tooltips must not quantize a matching fractional pointer.
// Disagreeing fine-scrub mappings remain authoritative (earlier fixture).
a=setup();a.poll();a.window.emit('pointerdown',a.event(280.5));
a.setTip('1:30');assert.ok(Math.abs(a.poll(true).scrubTime-90.25)<1e-8);
a.window.emit('pointermove',a.event(281));assert.ok(Math.abs(a.poll(true).scrubTime-90.5)<1e-8);
a.window.emit('pointermove',a.event(280.5));assert.ok(Math.abs(a.poll(true).scrubTime-90.25)<1e-8);
a.setSlider(90.75);assert.ok(Math.abs(a.poll(true).scrubTime-90.75)<1e-8);
let scanCount=a.scans();a.advance(10000);a.poll(false);assert.equal(a.scans(),scanCount);
a.window.emit('pointercancel',a.event(280.5));a.poll(true);assert.ok(a.scans()>scanCount);
a=setup();a.poll();scanCount=a.scans();a.send('scrubPreview',90);a.advance(10000);
a.poll(false);assert.equal(a.scans(),scanCount);
a.send('scrubEnd',90);a.poll(true);assert.ok(a.scans()>scanCount);
console.log('PASS: fractional bidirectional scrub and metadata deferral for both input sources');

a=setup();a.poll();a.window.emit('pointerdown',a.event(200));a.poll(true);
const reads=a.layoutReads();
let moveLookups=0;
const findElement=a.document.querySelector;
a.document.querySelector=s=>{moveLookups++;return findElement(s);};
a.p.getVideoData=()=>{moveLookups++;return {video_id:'abc'};};
for(let x=201;x<=400;x++)a.window.emit('pointermove',a.event(x));
assert.equal(a.layoutReads(),reads);
assert.equal(moveLookups,0,'no DOM discovery or player API calls during a held pointer burst');
assert.equal(a.poll(true).scrubTime,150);
assert.ok(moveLookups>0,'the consumer revalidates the player');
assert.equal(a.layoutReads(),reads+1);
console.log('PASS: coalesced trusted pointer events require one layout sample per read');

a=setup();a.poll();a.window.emit('pointerdown',a.event(200));
assert.equal(a.poll(true).scrubTime,50);
a.window.emit('pointermove',a.event(530));
a.window.emit('pointermove',a.event(350));
a.window.emit('pointerup',a.event(650));
assert.equal(a.poll(true).scrubTime,125,'last held sample, not previous poll or mouse-up');
a=setup();a.poll();a.window.emit('pointerdown',a.event(200));
a.setTip('1:10');assert.equal(a.poll(true).scrubTime,70);
a.window.emit('pointermove',a.event(470));a.setTip(null);
a.window.emit('pointerup',a.event(600));
assert.equal(a.poll(true).scrubTime,70,'preserve semantic fine-scrub when tooltip disappears');
console.log('PASS: pending last move, reversal and fine-scrub release');

a=setup();a.poll();a.send('scrubPreview',70);
let identityReads=0;
a.p.getVideoData=()=>{identityReads++;return {video_id:'abc'};};
assert.equal(a.send('scrubPreview',110),'ok');
assert.equal(identityReads,2,'one player ID lookup per command and per dispatch check');
assert.equal(a.send('scrubPreview',65),'ok');
assert.equal(a.events.at(-1).clientX,230);
assert.equal(a.v.currentTime,42);
assert.equal(a.send('scrubEnd',63.25),'ok');
assert.equal(a.v.currentTime,63.25);
console.log('PASS: reverse native previews, identity checks and exact release');
