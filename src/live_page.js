// Installed once in the selected main-world document by Apple Events.
((command) => {
  if(window.__chapterBarLivePageV5)return;
  if(window.__chapterBarLivePageV4&&!window.__chapterBarLivePageV4.dispose)return;
  if(window.__chapterBarLivePageV3&&!window.__chapterBarLivePageV3.dispose)return;
  if(window.__chapterBarLivePageV2&&!window.__chapterBarLivePageV2.dispose)return;
  window.__chapterBarLivePageV2?.dispose?.();
  const doc=window.__chapterBarLivePageV5={last:null,lastMeta:null,video:null,dirty:true,raf:0,lastFrame:0,lastSync:0,waiting:false};
  const token=()=>window.__chapterBarDocumentToken;
  const post=(m)=>{if(token())window.postMessage({chapterbar:'toExtension',message:{...m,documentToken:token()}},location.origin);};
  const focused=()=>document.visibilityState==='visible'&&document.hasFocus();
  const fullScreen=()=>!!(document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||document.querySelector('video.html5-main-video')?.webkitDisplayingFullscreen);
  function read(){
    const v=document.querySelector('video.html5-main-video'),p=document.querySelector('#movie_player'),id=new URL(location.href).searchParams.get('v');
    if(!focused()||location.pathname!=='/watch'||!v||!p||!id||p.classList.contains('ad-showing')||!Number.isFinite(v.duration)||v.duration<=0||!Number.isFinite(v.currentTime)||!Number.isFinite(v.playbackRate))return null;
    const playerID=p.getVideoData?.()?.video_id,flexID=document.querySelector('ytd-watch-flexy')?.getAttribute('video-id');
    if((playerID&&playerID!==id)||(flexID&&flexID!==id))return null;
    const b=window.__chapterBarBrowserScrubV1;
    if(doc.video!==v){doc.video=v;doc.waiting=false;}
    const position=b?.id===id&&b.video===v&&b.position?b.position():{scrubbing:false,scrubSettling:false,scrubTime:null,scrubSource:'media-clock'};
    if(position.scrubTime!==null)position.scrubTime=Math.max(0,Math.min(v.duration,position.scrubTime));
    return {id,active:true,time:Math.max(0,Math.min(v.duration,v.currentTime)),duration:v.duration,rate:v.playbackRate,paused:!!(v.paused||v.ended),seeking:!!v.seeking,...position,advancing:!doc.waiting&&!v.paused&&!v.ended&&!v.seeking&&(v.readyState==null||v.readyState>=3),fullscreenTarget:fullScreen()};
  }
  function emit(force=false){
    if(window.__chapterBarLiveEnabled===false)return;
    const s=read();
    if(!s){if(doc.last){post({type:'inactive'});doc.last=null;doc.lastMeta=null;}return;}
    const now=performance.now(),previous=doc.last;
    if(!previous||previous.id!==s.id||previous.duration!==s.duration||previous.fullscreenTarget!==s.fullscreenTarget||!doc.lastMeta){
      doc.dirty=true;metadata(true);return;
    }
    const changed=force||!previous||['paused','rate','seeking','scrubbing','scrubSettling','scrubTime','scrubSource','advancing'].some(k=>s[k]!==previous[k]);
    if(changed||now-doc.lastSync>=250){
      post({type:'state',...s});doc.last=s;doc.lastSync=now;
    }
  }
  function metadata(force=false){
    if(window.__chapterBarLiveEnabled===false)return;
    const s=read();if(!s){emit();return;}
    if((s.scrubbing||s.scrubSettling)&&!force)return;
    try{
      const full=JSON.parse(window.__chapterBarStateReaderV3('',false));
      if(!full.active||full.id!==s.id)return;
      const key=JSON.stringify([full.id,full.duration,full.chapters,full.heatToken,full.source,full.approximate,s.fullscreenTarget]);
      if(force||key!==doc.lastMeta){
        post({type:'snapshot',...full,...s});doc.lastMeta=key;doc.last=s;doc.lastSync=performance.now();
      }
      doc.dirty=false;
    }catch{}
  }
  const mediaEvents=['play','pause','ratechange','seeking','seeked','durationchange','loadedmetadata','ended','emptied','waiting','stalled','playing','timeupdate'];
  function onMedia(e){
    if(e.target!==document.querySelector('video.html5-main-video'))return;
    if(['durationchange','loadedmetadata','emptied'].includes(e.type))doc.dirty=true;
    if(doc.video!==e.target){doc.video=e.target;doc.waiting=false;}
    if(e.type==='waiting'||e.type==='stalled')doc.waiting=true;
    if(e.type==='playing')doc.waiting=false;
    // Coalesce intermediate media and pointer events into one frame.
    if(e.type==='timeupdate'){emit();return;}
    emit(true);
    scheduleFrame();
  }
  for(const name of mediaEvents)document.addEventListener(name,onMedia,true);
  function frame(now){
    doc.raf=0;
    // RequestAnimationFrame already paces the browser's visual updates.
    if(now-doc.lastFrame>=1000/60-1){emit();doc.lastFrame=now;}
    scheduleFrame();
  }
  function scheduleFrame(){if(window.__chapterBarLiveEnabled===false)return;const b=window.__chapterBarBrowserScrubV1;if((b?.active||b?.settle)&&!doc.raf)doc.raf=requestAnimationFrame(frame);}
  function pointer(){
    if(window.__chapterBarLiveEnabled===false)return;
    // Native player handlers must finish before reading their preview clock.
    // Only one animation callback may publish intermediate coordinates.
    if(!doc.raf)doc.raf=requestAnimationFrame(frame);
  }
  for(const name of ['pointerdown','pointermove','pointerup','pointercancel','mousedown','mousemove','mouseup'])window.addEventListener(name,pointer,true);
  for(const name of ['fullscreenchange','webkitfullscreenchange','visibilitychange','yt-navigate-finish'])document.addEventListener(name,()=>{doc.dirty=true;emit(true);},true);
  for(const name of ['focus','blur','pagehide'])window.addEventListener(name,()=>emit(true),true);
  // Keep normal playback anchored four times per second. Metadata fallback is only
  // a recovery path for undocumented YouTube DOM changes.
  setInterval(()=>{emit();if(doc.dirty)metadata();},250);
  setInterval(()=>metadata(),5000);
  window.addEventListener('message',e=>{
    if(e.source!==window||e.origin!==location.origin||e.data?.chapterbar!=='toPage')return;
    const m=e.data.message;
    if(window.__chapterBarLiveEnabled===false)return;
    if(m?.type==='ping'&&m.documentToken===token()&&focused()){post({type:'pong',request:m.request});return;}
    if(m?.type==='refresh'){metadata(true);return;}
    if(m?.type!=='command'||m.documentToken!==token()||!focused())return;
    const s=read();
    if(!s||s.id!==m.id||!['seek','toggle','scrubPreview','scrubEnd','scrubCancel'].includes(m.op)||!Number.isFinite(m.time))return;
    let result;try{result=command(m.op,m.id,m.time,m.gesture);}catch{result='error';}
    if(m.op!=='scrubPreview'||result!=='ok')post({type:'ack',request:m.request,op:m.op,result,id:s.id});
    if(m.op!=='scrubPreview')emit(true);
  });
  setTimeout(()=>metadata(true),0);
})
