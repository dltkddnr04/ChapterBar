const vm=require('node:vm'),fs=require('node:fs'),assert=require('node:assert/strict');
const code=fs.readFileSync(require('node:path').join(__dirname,'../src/state.js'),'utf8');
const video={duration:300,currentTime:42,paused:false,playbackRate:1};
const mark=(key,entries)=>({key,value:{chapters:entries.map(([start,title])=>({chapterRenderer:{timeRangeStartMillis:String(start*1000),title:{simpleText:title}}}))}});
const overlay=(markers,other={})=>({...other,playerOverlays:{playerOverlayRenderer:{decoratedPlayerBarRenderer:{decoratedPlayerBarRenderer:{playerBar:{multiMarkersPlayerBarRenderer:{markersMap:markers}}}}}}});
const manual=mark('DESCRIPTION_CHAPTERS',[[0,'1부'],[120,'2부'],[240,'3부']]);
const auto=mark('AUTO_CHAPTERS',[[0,'Intro'],[30,'열대'],[70,'조훈'],[200,'2부']]);
function run({hostname='www.youtube.com',pathname='/watch',v=video,playerID='abc',videoID='abc',ad=false,data={},initialID='abc',flexy=null,activeTitle='',fractions=null,nextResponse=null,playerResponse=null,windowState=null,svgPath=null,canvas=null,Path2DImpl=null,progressRect=null,chapterNodes=null,rawRects=null,knownHeatToken="",presentationEvents=null,fast=false,knownMetadataToken="",detailed=true,now=Date.now()}={}){
 const span=1000;
 const container=rawRects?{getBoundingClientRect:()=>({width:972}),querySelectorAll:()=>rawRects.map(r=>({getBoundingClientRect:()=>r}))}:fractions?{getBoundingClientRect:()=>({width:span}),querySelectorAll:()=>fractions.map((f,i)=>({getBoundingClientRect:()=>({left:f*span,right:(fractions[i+1]??1)*span-(i+1<fractions.length?2:0),top:0})}))}:null;
 const p={classList:{contains:()=>ad},getVideoData:()=>({video_id:playerID}),getPlayerResponse:()=>playerResponse,getWatchNextResponse:()=>nextResponse,querySelector:s=>s==='video.html5-main-video'?v:s==='.ytp-progress-bar'?{getBoundingClientRect:()=>progressRect}:({textContent:activeTitle}),querySelectorAll:s=>s==='.ytp-heat-map-chapter'?(chapterNodes||[]):s.startsWith('svg.')?(svgPath?[svgPath]:[]):container?[container]:[]};
 return JSON.parse(vm.runInNewContext(code.replace('/*CHAPTERBAR_DIAGNOSTICS*/ true',JSON.stringify(detailed)).replace('/*CHAPTERBAR_HEAT_TOKEN*/ ""',JSON.stringify(knownHeatToken)).replace("/*CHAPTERBAR_FAST*/ false",JSON.stringify(fast)).replace('/*CHAPTERBAR_METADATA_TOKEN*/ ""',JSON.stringify(knownMetadataToken)),{URL,Date:{now:()=>now},location:{hostname,pathname,href:`https://${hostname}${pathname}?v=${videoID}`},Path2D:Path2DImpl,window:Object.assign(windowState||{},{ytInitialPlayerResponse:{videoDetails:{videoId:initialID}},ytInitialData:data}),document:{...(presentationEvents?{addEventListener:(name,fn)=>presentationEvents[name]=fn}:{}),createElement:()=>canvas,querySelector:s=>s==='video.html5-main-video'?v:s==='#movie_player'||s==='#shorts-player'?p:s==='ytd-watch-flexy'?flexy:null}}));
}
assert.equal(run().active,true);
assert.equal(run({pathname:'/'}).active,false);
assert.equal(run({hostname:'example.com'}).active,false);
assert.equal(run({v:{...video,duration:Infinity}}).active,false);
assert.equal(run({ad:true}).active,false);
assert.equal(run({playerID:'other'}).active,false);
assert.equal(run({flexy:{getAttribute:()=> 'other'}}).active,false);
assert.equal(run({data:overlay([auto,manual])}).source,'initial-data:DESCRIPTION_CHAPTERS');
assert.equal(run({data:overlay([auto,manual]),activeTitle:'1부',fractions:[0,.4,.8]}).chapters[1].start,120);
assert.equal(run({data:overlay([manual,auto]),activeTitle:'열대',fractions:[0,.1,70/300,200/300]}).source,'initial-data:AUTO_CHAPTERS');
assert.equal(run({data:overlay([manual]),activeTitle:'wrong',fractions:[0,.4,.8]}).source,'player-dom-approximate');
assert.equal(run({data:overlay([auto]),activeTitle:'1부',fractions:[0,.4,.8]}).chapters.length,3);
assert.deepEqual(run({data:overlay([auto]),activeTitle:'1부',fractions:[0,.4,.8]}).chapters.map(x=>x.title),['1부','','']);
assert.equal(run({data:overlay([auto]),activeTitle:'1부',fractions:[0,.4,.8]}).approximate,true);
assert.equal(run({data:overlay([mark('KEY_MOMENTS',[[0,'wrong'],[10,'wrong']])])}).chapters.length,0);
assert.equal(run({data:{engagementPanels:[{macroMarkersListRenderer:{contents:[{macroMarkersListItemRenderer:{title:'wrong'}}]}}]}}).chapters.length,0);
assert.equal(run({data:overlay([manual]),initialID:'old'}).chapters.length,0);
assert.equal(run({data:overlay([manual],{currentVideoEndpoint:{watchEndpoint:{videoId:'old'}}})}).chapters.length,0);
assert.equal(run({data:overlay([auto]),flexy:{getAttribute:()=> 'abc',data:{response:overlay([manual]),playerResponse:{videoDetails:{videoId:'abc'}}}}}).source,'watch-data:DESCRIPTION_CHAPTERS');
assert.equal(run({data:overlay([manual]),v:{...video,currentTime:119.5},activeTitle:'2부',fractions:[0,.4,.8]}).source,'initial-data:DESCRIPTION_CHAPTERS');
assert.equal(run({data:overlay([manual]),fractions:[0]}).chapters.length,0);
assert.equal(run({data:overlay([mark('DESCRIPTION_CHAPTERS',[[0,'a'],[0,'b']])])}).chapters.length,0);
console.log('PASS: 22 assertions for video identity, strict markers, competing chapter sets, geometry, current title, boundary transition, approximate fallback and irrelevant marker exclusion');

const direct={playerOverlays:{playerOverlayRenderer:{decoratedPlayerBarRenderer:{playerBar:{chapteredPlayerBarRenderer:{chapters:manual.value.chapters}}}}}};
assert.equal(run({data:direct,activeTitle:'1부',fractions:[0,.4,.8]}).chapters[2].title,'3부');
const pr={videoDetails:{videoId:'abc',shortDescription:'0:00 1부\n2:00 2부\n4:00 3부'}};
assert.equal(run({playerResponse:pr,activeTitle:'1부',fractions:[0,.4,.8]}).source,'player-description');
assert.equal(run({playerResponse:{videoDetails:{...pr.videoDetails,videoId:'old'}},activeTitle:'1부',fractions:[0,.4,.8]}).source,'player-dom-approximate');
const win={};
run({windowState:win,activeTitle:'1부',fractions:[0,.4,.8]});
let learned=run({windowState:win,activeTitle:'2부',v:{...video,currentTime:150},fractions:[0,.4001,.8]});
assert.deepEqual(learned.chapters.map(x=>x.title),['1부','2부','']);
assert.equal(learned.diagnostics.namedCount,2);
const marker={key:'HEATSEEKER',value:{heatmap:{heatmapRenderer:{heatMarkers:[{heatMarkerRenderer:{timeRangeStartMillis:0,markerDurationMillis:150000,heatMarkerIntensityScoreNormalized:.2}},{heatMarkerRenderer:{timeRangeStartMillis:150000,markerDurationMillis:150000,heatMarkerIntensityScoreNormalized:.8}}]}}}};
const heated=run({data:overlay([manual,marker])});
assert.equal(heated.heatSource,'none');
assert.equal(heated.diagnostics.heatMetadataCandidates,1);
assert.equal(run({data:overlay([marker]),initialID:'old'}).heatImage,'');
assert.equal(run().heatSource,'none');
const path={getAttribute:name=>name==='d'?'M0 100C25 25 75 25 100 100Z':null,ownerSVGElement:{viewBox:{baseVal:{x:0,y:0,width:100,height:100}}}};
const calls=[]; const rasterPixels=(w,h)=>{const pixels=new Uint8ClampedArray(w*h*4);for(let x=0;x<w;x++)pixels[((h-10)*w+x)*4+3]=255;return pixels;};
class PathMock{constructor(d){this.d=d;}}
const canvas={getContext:()=>({setTransform:(...a)=>calls.push(['scale',...a]),save(){},restore(){},beginPath(){},rect:(...a)=>calls.push(['clipRect',...a]),clip(){},transform:(...a)=>calls.push(['matrix',...a]),fill:(p,r)=>calls.push(['fill',p.d,r]),getImageData:(_x,_y,w,h)=>({data:rasterPixels(w,h)})}),toDataURL:()=> 'data:image/png;base64,TEST'};
const win2={};const raster=run({svgPath:path,canvas,Path2DImpl:PathMock,windowState:win2});
assert.equal(raster.heatSource,'none');
assert.equal(raster.heatImage,'');
assert.equal(raster.diagnostics.heatCount,0);
assert.equal(calls.length,0);
assert.equal(run({svgPath:path,canvas,Path2DImpl:PathMock,windowState:win2}).heatImage,'');
assert.equal(run({svgPath:{...path,getAttribute:()=>''},canvas,Path2DImpl:PathMock}).heatSource,'none');
assert.equal(run({v:{...video,seeking:true}}).seeking,true);
console.log('PASS: 18 additional assertions for chapter cache, metadata rejection, actual SVG path rendering contract, cache, and seek state');

const screenPath={...path,ownerSVGElement:{...path.ownerSVGElement,getBoundingClientRect:()=>({left:120,top:50,width:800,height:40})},getScreenCTM:()=>({a:8,b:0,c:0,d:.4,e:120,f:50})};
calls.length=0;
const screenRaster=run({svgPath:screenPath,canvas,Path2DImpl:PathMock,progressRect:{left:100,top:90,width:1000,height:5}});
assert.equal(screenRaster.diagnostics.heatGeometry.mode,'screen-ctm');
assert.equal(screenRaster.diagnostics.heatGeometry.width,1000);
assert.deepEqual(calls[0],['scale',1.2,0,0,2.5,-120,-125]);
assert.deepEqual(calls[1],['clipRect',120,50,800,40]);
assert.deepEqual(calls[2],['matrix',8,0,0,.4,120,50]);
const calibrated={};run({svgPath:screenPath,canvas,Path2DImpl:PathMock,windowState:calibrated,progressRect:{left:100,top:90,width:1000,height:5}});
assert.equal(run({svgPath:path,canvas,Path2DImpl:PathMock,windowState:calibrated}).diagnostics.heatGeometry.mode,'screen-ctm');
console.log('PASS: 6 screen-coordinate alignment and hidden-overlay cache assertions');

const noChapter=run({activeTitle:'동영상 정보',fractions:[0],svgPath:screenPath,canvas,Path2DImpl:PathMock,progressRect:{left:100,top:90,width:1000,height:5}});
assert.equal(noChapter.chapters.length,0);
assert.equal(noChapter.diagnostics.activeIndex,null);
assert.equal(noChapter.heatSource,'player-svg-raster');
assert.equal(run({svgPath:screenPath,canvas,Path2DImpl:PathMock}).heatSource,'none');
const singular={...screenPath,getScreenCTM:()=>({a:0,b:0,c:0,d:0,e:0,f:0})};
assert.equal(run({svgPath:singular,canvas,Path2DImpl:PathMock,progressRect:{left:100,top:90,width:1000,height:5}}).heatSource,'none');
console.log('PASS: chapterless payload, no-axis and singular-transform regression checks');

const fixture=require('./heatmap-fixture.json');
const nodes=fixture.segments.map(seg=>{const svg={viewBox:{baseVal:{x:0,y:0,width:1000,height:100}}};const path={parentElement:svg,getAttribute:k=>k==='d'?seg.d:null};svg.querySelector=()=>path;return {querySelector:()=>svg};});
const actualVideo={...video,duration:fixture.duration,currentTime:892};
const actualMarker=mark('DESCRIPTION_CHAPTERS',fixture.starts.map((t,i)=>[t,`chapter ${i}`]));
calls.length=0;
const real=run({data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',chapterNodes:nodes,canvas,Path2DImpl:PathMock});
assert.equal(real.chapters.length,14);
assert.deepEqual(real.chapters.map(c=>c.start),fixture.starts);
assert.equal(real.diagnostics.heatGeometry.mode,'chapter-local');
assert.equal(real.diagnostics.heatCount,14);
assert.equal(calls.filter(c=>c[0]==='fill').length,14);
assert.equal(calls.filter(c=>c[0]==='matrix').length,14);
assert.equal(calls.filter(c=>c[0]==='clipRect').length,14);
assert.deepEqual(calls.filter(c=>c[0]==='fill').map(c=>c[1]),fixture.segments.map(s=>s.d));
assert.ok(Math.abs(calls.filter(c=>c[0]==='matrix')[6][5]-2400*806/fixture.duration)<1e-8);
assert.equal(run({data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',chapterNodes:nodes.slice(0,13),canvas,Path2DImpl:PathMock}).heatSource,'none');
const trusted={};run({data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',windowState:trusted});
assert.equal(run({data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 5',windowState:trusted}).chapters[6].title,'chapter 6');
console.log('PASS: 11 dump-derived chapter-local and transient label assertions');

// Final review: malformed video fields, end/seek state and temporary DOM loss.
assert.equal(run({v:{...video,currentTime:NaN}}).active,false);
assert.equal(run({v:{...video,playbackRate:Infinity}}).active,false);
assert.equal(run({v:{...video,currentTime:-.1}}).time,0);
assert.equal(run({v:{...video,currentTime:301}}).time,300);
assert.equal(run({v:{...video,ended:true}}).paused,true);
const cacheReview={};
const seed=run({windowState:cacheReview,data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',chapterNodes:nodes,canvas,Path2DImpl:PathMock});
const hidden=run({windowState:cacheReview,v:actualVideo});
assert.deepEqual(hidden.chapters,seed.chapters);
assert.equal(hidden.heatImage,seed.heatImage);
assert.equal(hidden.diagnostics.heatGeometry.mode,'chapter-local');
assert.equal(run({windowState:cacheReview,v:actualVideo,fractions:[0]}).chapters.length,0);
assert.equal(run({windowState:cacheReview,v:actualVideo,fractions:[0]}).heatSource,'none');
assert.equal(run({windowState:cacheReview,v:actualVideo,chapterNodes:nodes.slice(0,13),canvas,Path2DImpl:PathMock}).heatToken,seed.heatToken);
const switched=run({windowState:cacheReview,v:actualVideo,videoID:'new',playerID:'new',initialID:'new'});
assert.equal(switched.chapters.length,0);
assert.equal(switched.heatImage,'');
assert.equal(run({windowState:cacheReview,v:actualVideo}).chapters.length,0);
const durationCache={};run({windowState:durationCache,data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',chapterNodes:nodes,canvas,Path2DImpl:PathMock});
const changedDuration=run({windowState:durationCache,v:{...actualVideo,duration:actualVideo.duration+1}});
assert.equal(changedDuration.chapters.length,0);assert.equal(changedDuration.heatImage,'');
console.log('PASS: 16 final-review assertions (invalid state, ended, DOM loss, mismatched SVG, SPA identity and duration changes)');

 // Transfer a raster once per native acknowledgement, with full recovery on reset.
const deltaCache={};
const deltaArgs={windowState:deltaCache,data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',chapterNodes:nodes,canvas,Path2DImpl:PathMock};
const firstDelta=run(deltaArgs);
assert.ok(firstDelta.heatToken&&firstDelta.heatImage);
const acknowledged=run({...deltaArgs,knownHeatToken:firstDelta.heatToken});
assert.equal(acknowledged.heatToken,firstDelta.heatToken);
assert.equal(Object.hasOwn(acknowledged,'heatImage'),false);
assert.equal(run(deltaArgs).heatImage,firstDelta.heatImage);
assert.equal(run({...deltaArgs,knownHeatToken:'incorrect'}).heatImage,firstDelta.heatImage);
const hiddenDelta=run({windowState:deltaCache,v:actualVideo,knownHeatToken:firstDelta.heatToken});
assert.equal(hiddenDelta.heatToken,firstDelta.heatToken);
assert.equal(Object.hasOwn(hiddenDelta,'heatImage'),false);
const lostDelta=run({windowState:deltaCache,v:actualVideo,chapterNodes:nodes.slice(0,13),canvas,Path2DImpl:PathMock,knownHeatToken:firstDelta.heatToken});
assert.equal(Object.hasOwn(lostDelta,'heatImage'),false);assert.equal(lostDelta.heatToken,firstDelta.heatToken);assert.equal(lostDelta.diagnostics.heatRetained,true);
const otherTab=run({...deltaArgs,windowState:{},knownHeatToken:firstDelta.heatToken});
assert.notEqual(otherTab.heatToken,firstDelta.heatToken);
assert.equal(otherTab.heatImage,firstDelta.heatImage);
const newVideo=run({windowState:deltaCache,v:actualVideo,videoID:'new',playerID:'new',initialID:'new',knownHeatToken:firstDelta.heatToken});
assert.equal(newVideo.heatImage,'');assert.equal(newVideo.heatToken,'');
console.log('PASS: heat raster acknowledgement, cache loss, reset, wrong token, new tab and video');

const pageEvents={},pageWindow={addEventListener:(name,fn)=>pageEvents[name]=fn};
const page={windowState:pageWindow};
assert.equal(run(page).presentationRevision,0);
pageEvents.pageshow({persisted:false});
assert.equal(run(page).presentationRevision,0);
pageEvents.pageshow({persisted:true});
assert.equal(run(page).presentationRevision,1);
const lifecycleWindow={},presentationEvents={};
const lifecycle={windowState:lifecycleWindow,presentationEvents};
assert.equal(run(lifecycle).presentationRevision,0);
presentationEvents.fullscreenchange();
assert.equal(run(lifecycle).presentationRevision,1);
presentationEvents.webkitendfullscreen();
presentationEvents.visibilitychange();
presentationEvents.visibilitychange();
assert.equal(run(lifecycle).presentationRevision,4);
assert.equal(run(lifecycle).presentationRevision,4);
console.log('PASS: document presentation revision across fullscreen and tab leave/return');

// Use the same diagnostics switch as the application. A compact full scan
// still verifies candidate geometry and preserves the active-label fallback.
{
  const env={},opts={data:overlay([auto,manual]),fractions:[0,.4,.8],activeTitle:'1부'};
  const full=run(opts);
  assert.equal(full.diagnostics.candidates.length,2);
  assert.equal(full.diagnostics.dom.starts.length,3);
  const compact=run({...opts,windowState:env,detailed:false});
  assert.deepEqual(compact.chapters,full.chapters);
  assert.deepEqual(compact.diagnostics,{activeIndex:0,activeTitle:'1부'});
  for(const fast of [false,true]){
    const delta=env.__chapterBarStateReaderV5('',fast,compact.metadataToken,true);
    assert.equal(Object.hasOwn(delta,'chapters'),false);
    assert.deepEqual({...delta.diagnostics},compact.diagnostics);
    assert.deepEqual(Object.keys(env.__chapterBarStateSnapshot.diagnostics).sort(),['activeIndex','activeTitle']);
  }
  const heat=run({data:overlay([actualMarker]),v:actualVideo,rawRects:fixture.rects,activeTitle:'chapter 6',
    chapterNodes:nodes,canvas,Path2DImpl:PathMock,detailed:false});
  assert.deepEqual(heat.chapters,real.chapters);
  assert.equal(heat.heatImage,real.heatImage);
  assert.deepEqual(heat.diagnostics,{activeIndex:6,activeTitle:'chapter 6'});
}
console.log('PASS: compact full and delta diagnostics keep title, chapter selection and heat raster');

{
  const ranges=pairs=>({length:pairs.length,start:i=>pairs[i][0],end:i=>pairs[i][1]});
  const env={},v={...video,paused:true,buffered:ranges([[-1,73.25],[140.5,200],[289,310]])};
  const initial=run({v,windowState:env,detailed:false,data:overlay([manual])});
  assert.deepEqual(initial.buffered,[0,73.25,140.5,200,289,300]);
  const sample=fast=>{
    const result=env.__chapterBarStateReaderV5('',fast,initial.metadataToken,true);
    assert.equal(Object.hasOwn(result,'chapters'),false);
    return Array.from(result.buffered);
  };
  v.buffered=ranges([[42,45.25],[250,269]]);
  assert.deepEqual(sample(true),[42,45.25,250,269]);
  v.buffered=ranges([]);
  assert.deepEqual(sample(true),[]);
  v.buffered=ranges([[NaN,10],[10,Infinity],[20,20],[35,25],[48,72]]);
  assert.deepEqual(sample(false),[48,72]);
  v.buffered=ranges(Array.from({length:2049},(_,i)=>[i/10,(i+.5)/10]));
  assert.equal(sample(true).length,2*2048);
  v.buffered={length:2,start:i=>i*10,end:i=>{if(i)throw Error('detached');return 5;}};
  assert.deepEqual(sample(true),[]);
  delete v.buffered;
  assert.deepEqual(sample(true),[]);
  Object.defineProperty(v,'buffered',{get(){throw Error('unavailable');}});
  assert.deepEqual(sample(true),[]);
}
console.log('PASS: full and fast reads preserve buffered gaps, eviction and unavailable media while paused');

const metaWindow={},metaOpts={windowState:metaWindow,data:overlay([manual])};
const metaFull=run(metaOpts);
assert.ok(metaFull.metadataToken&&metaFull.chapters.length);
const metaDelta=run({...metaOpts,fast:true,knownMetadataToken:metaFull.metadataToken});
assert.equal(Object.hasOwn(metaDelta,'chapters'),false);
assert.equal(metaDelta.metadataToken,metaFull.metadataToken);
assert.equal(run({...metaOpts,fast:true,knownMetadataToken:'wrong'}).chapters.length,metaFull.chapters.length);
assert.equal(run({...metaOpts,fast:false,knownMetadataToken:metaFull.metadataToken}).chapters.length,metaFull.chapters.length);
// A resident read is wrapped once at the transport boundary. A full scan
// still refreshes the snapshot, including when its new token is unchanged.
const resident=metaWindow.__chapterBarStateReaderV5;
const refreshed=resident('',false,metaFull.metadataToken,true);
assert.equal(typeof refreshed,'object');
assert.equal(Object.hasOwn(refreshed,'chapters'),false);
assert.equal(refreshed.metadataToken,metaFull.metadataToken);
refreshed.documentToken='guarded';
assert.equal(metaWindow.__chapterBarStateSnapshot.documentToken,undefined);
assert.equal(metaWindow.__chapterBarStateSnapshot.chapters.length,metaFull.chapters.length);
assert.equal(resident('',false,'',true).chapters.length,metaFull.chapters.length);
assert.equal(resident('',true,'wrong',true).chapters.length,metaFull.chapters.length);
metaWindow.ytInitialData=overlay([mark('DESCRIPTION_CHAPTERS',[[0,'Changed'],[120,'2부'],[240,'3부']])]);
const replaced=resident('',false,metaFull.metadataToken,true);
assert.notEqual(replaced.metadataToken,metaFull.metadataToken);
assert.equal(replaced.chapters[0].title,'Changed');
console.log('PASS: acknowledged metadata delta, resident full scans, changed titles and full recovery');

 // Heat recovery must work without a page refresh, including a fast-only reader.
{
  const w={};
  const args={windowState:w,canvas,Path2DImpl:PathMock,progressRect:{left:100,top:90,width:1000,height:5}};
  const missing=run({...args,now:10000});
  assert.equal(missing.heatSource,'none');
  assert.equal(run({...args,fast:true,svgPath:screenPath,now:10100}).heatSource,'none');
  const recovered=run({...args,fast:true,svgPath:screenPath,now:12000});
  assert.equal(recovered.heatSource,'player-svg-raster');
  assert.ok(recovered.heatToken);
  const hidden=run({...args,fast:true,now:14000,knownHeatToken:recovered.heatToken});
  assert.equal(hidden.heatToken,recovered.heatToken);
  assert.equal(hidden.diagnostics.heatRetained,true);
  assert.equal(Object.hasOwn(hidden,'heatImage'),false);
  const resent=run({...args,fast:true,now:14500,knownHeatToken:''});
  assert.equal(resent.heatImage,recovered.heatImage);
  // Emulate a new native generation: live state disappears; immutable raster survives.
  delete w.__touchBarVideoSession;delete w.__chapterBarStateSnapshot;
  assert.equal(run({...args,now:15000}).heatToken,recovered.heatToken);
  const other=run({...args,now:16000,videoID:'new',playerID:'new',initialID:'new'});
  assert.equal(other.heatToken,'');assert.equal(other.heatSource,'none');
}
{
  const w={};
  const args={...deltaArgs,windowState:w,now:10000};
  const before=run(args);
  const modifiedNodes=nodes.map((node,i)=>i===0?{querySelector:()=>({viewBox:{baseVal:{x:0,y:0,width:1000,height:100}},querySelector:()=>({getAttribute:k=>k==='d'?'M0 100 L500 10 L1000 100 Z':null})})}:node);
  const changed=run({...args,chapterNodes:modifiedNodes,fast:true,now:12000,knownHeatToken:before.heatToken});
  assert.notEqual(changed.heatToken,before.heatToken);
  assert.equal(changed.heatSource,'player-svg-raster');
  assert.ok(changed.heatImage);
}
console.log('PASS: periodic heat retry, retained calibrated graph, resend, restart and new-video isolation');

// Regression: verified raster survives hidden controls on the same video.
{
  const w={};const args={windowState:w,canvas,Path2DImpl:PathMock,progressRect:{left:100,top:90,width:1000,height:5}};
  assert.ok(run({...args,svgPath:screenPath,now:10000}).heatToken);
  assert.equal(run({...args,now:311000}).heatSource,'player-svg-raster');
}
// Fast reader must follow chapter transitions without waiting for a full scan.
{
 const w={};run({windowState:w,data:overlay([manual]),now:10000});
 const fast=run({windowState:w,v:{...video,currentTime:150},fast:true,now:10100});
 assert.equal(fast.diagnostics.activeIndex,1);assert.equal(fast.diagnostics.activeTitle,'2부');
}


// Controlled clocks, player geometry and canvas output. No synthetic hover.
{
  const w={},args={...deltaArgs,windowState:w,now:1000};
  const first=run(args);
  for(const elapsed of [300001,1800000,7200000]){
    for(const drift of [-.001,.001]){
      const state=run({windowState:w,v:{...actualVideo,duration:actualVideo.duration+drift},now:1000+elapsed});
      assert.equal(state.heatToken,first.heatToken);
      assert.ok(state.diagnostics.heatRetained);
    }
  }
  assert.equal(run({...args,chapterNodes:[],v:{...actualVideo,duration:actualVideo.duration+1}}).heatToken,'');
}
{
  const args={...deltaArgs,windowState:{},now:1000};
  const partial=nodes.map((node,i)=>i===5?{querySelector:()=>null}:node);
  const part=run({...args,chapterNodes:partial});
  assert.equal(part.heatSource,'player-svg-partial');
  assert.equal(part.diagnostics.heatCount,13);
  const complete=run({...args,fast:true,now:1300});
  assert.equal(complete.heatSource,'player-svg-raster');
  assert.notEqual(complete.heatToken,part.heatToken);
  assert.equal(run({...args,chapterNodes:partial,now:2300}).heatToken,complete.heatToken);
  assert.equal(run({...args,chapterNodes:[...nodes,nodes[0]],windowState:{}}).heatToken,'');
  const next={...args,initialID:'abc',videoID:'xyz',playerID:'xyz'};
  assert.equal(run(next).diagnostics.heatReason,'previous-video-paths');
  assert.equal(run({...next,ad:true}).active,false);
  assert.equal(run({...next,playerID:'abc'}).active,false);
}
{
  const bare=mark('DESCRIPTION_CHAPTERS',fixture.starts.map(t=>[t,'']));
  const args={...deltaArgs,rawRects:null,activeTitle:'',data:overlay([bare]),windowState:{}};
  const state=run(args);
  assert.equal(state.chapters.length,0);
  assert.equal(state.heatSource,'player-svg-raster');
  const changed=mark('DESCRIPTION_CHAPTERS',fixture.starts.map((t,i)=>[i===1?t+1:t,'']));
  assert.equal(run({...args,data:overlay([changed]),chapterNodes:[]}).heatToken,'');
  const watch={...args,initialID:'old',windowState:{},nextResponse:overlay([bare],{currentVideoEndpoint:{watchEndpoint:{videoId:'abc'}}})};
  assert.equal(run(watch).heatSource,'player-svg-raster');
  const boxes=nodes.map((n,i)=>({...n,getBoundingClientRect:()=>({left:i*10,right:i*10+10})}));
  const rects={...args,initialID:'old',windowState:{},chapterNodes:boxes,progressRect:{left:0,width:boxes.length*10}};
  assert.equal(run(rects).diagnostics.heatBoundarySource,'heat-rects');
  assert.equal(run({...rects,windowState:{},chapterNodes:[...boxes].reverse()}).heatSource,'none');
}
{
  const ctx={...canvas.getContext(),moveTo(){},lineTo(){},closePath(){},fill(){}};
  const args={data:overlay([marker]),windowState:{},canvas:{...canvas,getContext:()=>ctx},Path2DImpl:PathMock,now:0};
  const short=run({...args,pathname:'/shorts/abc',windowState:{},data:overlay([manual,marker]),fractions:[0,.4,.8],activeTitle:'Old'});
  assert.equal(short.heatSource,'server-markers');
  assert.deepEqual(short.chapters,[]);
  assert.equal(short.diagnostics.activeTitle,null);
  const estimate=run(args);
  assert.equal(estimate.heatSource,'server-markers');
  assert.equal(run({...args,knownHeatToken:estimate.heatToken}).heatImage,undefined);
  const full=run({...args,svgPath:screenPath,progressRect:{left:100,top:90,width:1000,height:5},now:3000});
  assert.equal(full.heatSource,'player-svg-raster');
  assert.notEqual(full.heatToken,estimate.heatToken);
  assert.equal(run({...args,now:4000}).heatToken,full.heatToken);
  assert.equal(run({...args,initialID:'other',windowState:{}}).heatSource,'none');
  for(const value of [null,NaN,-.1,2,'']){
    const broken=structuredClone(marker);
    broken.value.heatmap.heatmapRenderer.heatMarkers[0].heatMarkerRenderer.heatMarkerIntensityScoreNormalized=value;
    assert.equal(run({...args,data:overlay([broken]),windowState:{}}).heatSource,'none');
  }
}
for(const delay of [1000,5000,30000]){
  const w={};let recovered=false;
  for(let now=0;now<delay+3000;now+=250){
    const state=run({...deltaArgs,windowState:w,now,fast:true,chapterNodes:now>=delay?nodes:[]});
    if(state.heatToken){assert.ok(now>=delay);recovered=true;break;}
  }
  assert.ok(recovered);
}
for(const fraction of [0,.49]){
  const c={...canvas,getContext:()=>({...canvas.getContext(),getImageData:(_x,_y,w,h)=>({data:new Uint8Array(w*h*4).fill(255,0,Math.floor(w*fraction)*4)})})};
  assert.equal(run({...deltaArgs,windowState:{},canvas:c}).heatSource,fraction?'player-svg-raster':'none');
}
console.log('PASS: heat recovery, SPA isolation, partial curves, verified markers, sparse coverage and two-hour retention');
