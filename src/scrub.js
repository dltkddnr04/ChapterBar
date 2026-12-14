// Invoked only in the verified watch document by the native bridge.
((op,id,t,gesture) => {
  const v=document.querySelector('video.html5-main-video'),p=document.querySelector('#movie_player');
  const same=()=>location.hostname==='www.youtube.com'&&location.pathname==='/watch'&&new URL(location.href).searchParams.get('v')===id&&document.querySelector('video.html5-main-video')===v&&document.querySelector('#movie_player')===p&&!p?.classList.contains('ad-showing')&&(!p?.getVideoData?.()?.video_id||p.getVideoData().video_id===id)&&(!document.querySelector('ytd-watch-flexy')?.getAttribute('video-id')||document.querySelector('ytd-watch-flexy').getAttribute('video-id')===id);
  if(!v||!p||!same()||!Number.isFinite(v.duration)||v.duration<=0)return 'stale';
  const browser=window.__chapterBarBrowserScrubV1;
  let s=window.__chapterBarNativeScrubV1;
  if(s&&(s.id!==id||s.video!==v)){s.release(false);s=null;}
  const seek=()=>{const target=Math.max(0,Math.min(v.duration,t));if(typeof p.seekTo==='function')p.seekTo(target,true);else v.currentTime=target;};
  if(op==='scrubCancel'){
    if(s&&s.gesture===gesture)s.release(true);
    return 'ok';
  }
  if(browser?.active&&browser.id===id){
    if(s)s.release(true);
    return 'browser-owned';
  }
  if(op==='scrubPreview'){
    if(!gesture||!Number.isFinite(t))return 'invalid';
    if(s&&s.gesture!==gesture){s.release(true);s=null;}
    if(!s){
      s={id,video:v,gesture,wasPlaying:!v.paused&&!v.ended,timer:null,lastTarget:null};
      const session=s;
      s.release=(restore)=>{
        clearTimeout(session.timer);
        window.removeEventListener('pagehide',session.lost,true);
        window.removeEventListener('blur',session.lost,true);
        document.removeEventListener('visibilitychange',session.visibility,true);
        if(window.__chapterBarNativeScrubV1!==session)return;
        delete window.__chapterBarNativeScrubV1;
        if(restore&&same()){
          if(session.wasPlaying&&!v.ended){if(v.paused)Promise.resolve(v.play()).catch(()=>{});}
          else if(!v.paused)v.pause();
        }
      };
      s.lost=()=>s.release(true);
      s.visibility=()=>{if(document.visibilityState==='hidden')s.release(true);};
      window.__chapterBarNativeScrubV1=s;
      window.addEventListener('pagehide',s.lost,true);
      window.addEventListener('blur',s.lost,true);
      document.addEventListener('visibilitychange',s.visibility,true);
    }
    // Refresh even when stationary; do not re-seek an unchanged target.
    clearTimeout(s.timer);
    const session=s;
    s.timer=setTimeout(()=>session.release(true),2000);
    if(!v.paused)v.pause();
    if(s.lastTarget!==t){seek();s.lastTarget=t;}
    if(!v.paused)v.pause();
    return 'ok';
  }
  if(op==='scrubEnd'){
    if(!gesture||!Number.isFinite(t))return 'invalid';
    if(s&&s.gesture!==gesture)return 'stale';
    try{seek();}finally{if(s)s.release(true);}
    return 'ok';
  }
  if(s)s.release(true);
  if(op==='seek'&&Number.isFinite(t)){seek();return 'ok';}
  if(op==='toggle'){if(v.paused)Promise.resolve(v.play()).catch(()=>{});else v.pause();return v.paused?'paused':'playing';}
  return 'invalid';
})
