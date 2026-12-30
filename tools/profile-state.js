// Offline state/command profiling. Uses synthetic Safari/YouTube DOM fixtures.
// Run: node tools/profile-state.js [samples] [rounds] [chapter count]
const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const {performance}=require('node:perf_hooks');
const root=process.env.RUNTIME_TREE||path.join(__dirname,'..');
const read=f=>fs.readFileSync(path.join(root,f),'utf8');
const count=Number(process.argv[4]||0);
if(process.argv[4]!==undefined&&(!Number.isInteger(count)||count<2||count>2048))
  throw Error('Specify a chapter count between 2 and 2048 or omit it for the recorded fixture');
const duration=Math.max(900,count*12);
const fixture=count?{duration,starts:Array.from({length:count},(_,i)=>duration*i/count)}:
  JSON.parse(read('tests/heatmap-fixture.json'));
const state=read('src/state.js').replace('/*CHAPTERBAR_DIAGNOSTICS*/ true','false');
const end=state.lastIndexOf('})(/*CHAPTERBAR_HEAT_TOKEN*/');
if(end<0)throw Error('State reader entry point changed');
const scripts={
  state:new vm.Script(state.slice(0,end+2)),
  session:new vm.Script(read('src/session.js')),
  combined:new vm.Script(read('src/combined.js')),
  scrub:new vm.Script(read('src/scrub.js'))
};
function environment(kind,sparse){
  let ms=10000,counts={queries:0,layouts:0,playerReads:0,events:0,scans:0};
  const on=(o={})=>{
    const listeners=new Map();
    return Object.assign(o,{addEventListener(n,f){if(!listeners.has(n))listeners.set(n,new Set());listeners.get(n).add(f);},
      removeEventListener(n,f){listeners.get(n)?.delete(f);},
      emit(n,e){for(const f of [...(listeners.get(n)||[])])f({...e,type:n});}});
  };
  const video={duration:fixture.duration,currentTime:42,paused:kind==='paused',ended:false,playbackRate:1,
    pause(){this.paused=true;},play(){this.paused=false;return Promise.resolve();}};
  const rects=fixture.starts.map((t,i)=>{
    const span=800*((fixture.starts[i+1]??fixture.duration)-t)/fixture.duration;
    const left=100+800*t/fixture.duration,width=span-Math.min(1,span/4);
    return {left,right:left+width,top:50,width,height:10};
  });
  const nodes=rects.map(r=>({getBoundingClientRect(){counts.layouts++;return r;}}));
  const container={getBoundingClientRect(){counts.layouts++;return {width:800};},querySelectorAll(){counts.scans++;return nodes;}};
  const window=on({ytInitialPlayerResponse:{videoDetails:{videoId:'abc'}}});
  const bar={getBoundingClientRect(){counts.layouts++;return {left:100,top:50,width:800,height:10};},
    contains(x){return x===bar||nodes.includes(x);},querySelectorAll(){return nodes;},getAttribute(){return null;},
    dispatchEvent(e){counts.events++;window.emit(e.type,{...e,target:bar});return true;},closest(){return bar;}};
  let marker,metadataVersion=false;
  function metadata(version){
    metadataVersion=version;
    const chapters=fixture.starts.map((t,i)=>({chapterRenderer:{timeRangeStartMillis:String(t*1000),title:{simpleText:'Chapter '+i+(version?' updated':'')}}}));
    marker={playerOverlays:{playerOverlayRenderer:{decoratedPlayerBarRenderer:{decoratedPlayerBarRenderer:{playerBar:{multiMarkersPlayerBarRenderer:{markersMap:[{key:'DESCRIPTION_CHAPTERS',value:{chapters}}]}}}}}}};
    window.ytInitialData=sparse?{}:marker;
  }
  metadata(false);
  const player={classList:{contains(){return false;}},contains:x=>x===bar||nodes.includes(x),
    getVideoData(){counts.playerReads++;return {video_id:'abc'};},
    getPlayerResponse(){counts.playerReads++;return null;},getWatchNextResponse(){counts.playerReads++;return null;},
    querySelector(s){counts.queries++;if(s==='video.html5-main-video')return video;if(s==='.ytp-progress-bar')return bar;if(s==='.ytp-chapter-title-content')return sparse?null:{textContent:'Chapter '+Math.max(0,fixture.starts.findLastIndex(t=>t<=video.currentTime))+(metadataVersion?' updated':'')};return null;},
    querySelectorAll(s){counts.queries++;return !sparse&&s==='.ytp-chapters-container'?[container]:[];}};
  const document=on({visibilityState:'visible',hasFocus:()=>true,elementFromPoint:()=>bar,
    querySelector(s){counts.queries++;return s==='video.html5-main-video'?video:s==='#movie_player'?player:null;}});
  const location={hostname:'www.youtube.com',pathname:'/watch',href:'https://www.youtube.com/watch?v=abc'};
  class MouseEvent{constructor(type,init){Object.assign(this,init,{type,isTrusted:false});}}
  const ctx=vm.createContext({window,document,location,URL,MouseEvent,Date:{now:()=>ms},setTimeout:()=>1,clearTimeout(){}});
  scripts.session.runInContext(ctx)('owner');window.__chapterBarDocumentToken='doc';
  const reader=scripts.state.runInContext(ctx),combined=scripts.combined.runInContext(ctx),command=scripts.scrub.runInContext(ctx);
  let known='',lastFull=-Infinity,revision=0;
  const payload={initialBytes:0,metadataChanges:0,fullMetadataReplies:0};
  let seenToken='';
  function poll(i){
    ms=10000+i*1000/60;
    if(kind==='playing')video.currentTime=42+i/60;
    if(kind==='changed'&&i===120)metadata(true);
    if(kind==='changed'&&i===240)metadata(false);
    if(kind==='browser-drag'||kind==='native-drag')video.currentTime=42;
    const x=150+650*((i%120)/120);
    const event={isTrusted:true,isPrimary:true,button:0,buttons:1,pointerId:1,pointerType:'mouse',clientX:x,target:bar};
    if(kind==='browser-drag'){
      if(i===1)window.emit('pointerdown',event);
      else if(i>1)window.emit('pointermove',event);
    }
    const fast=ms-lastFull<1000;
    if(!fast)lastFull=ms;
    let raw,obj;
    if(kind==='native-drag'&&i>0){
      raw=combined(command,reader,['scrubPreview','abc',(x-100)/800*video.duration,'drag'], '',false,'doc',true,revision,known,false);
      obj=JSON.parse(raw).state;
    }else{
      // Match the resident route guard around the reader. Old scripts
      // accept the same arguments and produce an intermediate JSON string.
      const value=reader('',fast,known,true);
      const state=typeof value==='string'?JSON.parse(value):value;
      state.documentToken='doc';state.fullscreenTarget=false;state.pageFocused=true;
      raw=JSON.stringify(state);obj=JSON.parse(raw);
    }
    if(!obj?.active||obj.id!=='abc'||!obj.metadataToken)throw Error('Missing active test state');
    if(obj){
      if(obj.metadataToken&&seenToken&&seenToken!==obj.metadataToken)payload.metadataChanges++;
      if(obj.metadataToken)seenToken=obj.metadataToken;
      if(obj.chapters){
        if(!sparse&&obj.chapters.length!==fixture.starts.length)throw Error('Chapter count changed');
        payload.fullMetadataReplies++;
      }
      known=obj.metadataToken||known;revision=obj.presentationRevision;
    }
    if(!payload.initialBytes)payload.initialBytes=Buffer.byteLength(raw);
    return Buffer.byteLength(raw);
  }
  return {poll,counts,payload};
}
const n=Math.max(30,Math.min(1200,Number(process.argv[2])||300)),rounds=Math.max(1,Math.min(3,Number(process.argv[3])||2));
for(const sparse of [false,true])for(const kind of ['paused','playing','changed','browser-drag','native-drag']){
  const results=[];
  for(let r=0;r<rounds;r++){
    const env=environment(kind,sparse);
    for(let i=-30;i<0;i++)env.poll(i);
    for(const k of Object.keys(env.counts))env.counts[k]=0;
    env.payload.metadataChanges=0;env.payload.fullMetadataReplies=0;
    let bytes=0;const start=performance.now();
    for(let i=0;i<n;i++)bytes+=env.poll(i);
    const elapsed=performance.now()-start;
    results.push({msPerSample:+(elapsed/n).toFixed(3),bytesPerSample:Math.round(bytes/n),...env.counts,...env.payload});
  }
  console.log(JSON.stringify({kind,sparse,chapters:sparse?0:fixture.starts.length,samples:n,rounds:results}));
}
