// Drive YouTube's own progress bar, not repeated media seeks.
// Mouse events are intentionally synthetic: the page may reject them.
((op,id,t,gesture,bounds=null) => {
  const v=document.querySelector('video.html5-main-video'),p=document.querySelector('#movie_player');
  const same=()=>{
    if(location.hostname!=='www.youtube.com'||location.pathname!=='/watch'||new URL(location.href).searchParams.get('v')!==id||
       document.querySelector('video.html5-main-video')!==v||document.querySelector('#movie_player')!==p||p?.classList.contains('ad-showing'))return false;
    const playerID=p?.getVideoData?.()?.video_id,flexID=document.querySelector('ytd-watch-flexy')?.getAttribute('video-id');
    return (!playerID||playerID===id)&&(!flexID||flexID===id);
  };
  if(!v||!p||!same()||!Number.isFinite(v.duration)||v.duration<=0)return 'stale';
  const browser=window.__chapterBarBrowserScrubV1;
  let s=window.__chapterBarNativeScrubV1;
  if(s&&(s.id!==id||s.video!==v||s.player!==p)){s.release(false);s=null;}
  if(s&&!p.contains(s.bar)){s.release('cancel');s=null;}
  const seek=()=>{const target=Math.max(0,Math.min(v.duration,t));if(typeof p.seekTo==='function')p.seekTo(target,true);else v.currentTime=target;};
  if(op==='scrubCancel'){
    if(s&&s.gesture===gesture)s.release('cancel');
    return 'ok';
  }
  if(browser?.active&&browser.id===id){
    if(s)s.release('cancel');
    return 'browser-owned';
  }
  const preview=op==='scrubPreview',ending=op==='scrubEnd';
  if(preview||ending){
    if(!gesture||!Number.isFinite(t))return 'invalid';
    if(browser&&!browser.active&&browser.id===id)browser.settle=null;
    const bounded=bounds!==null;
    if(bounded&&(!Array.isArray(bounds)||bounds.length!==2||!bounds.every(Number.isFinite)||bounds[0]<0||bounds[1]<bounds[0]||bounds[1]>v.duration))return 'invalid';
    if(bounded)t=Math.max(bounds[0],Math.min(bounds[1],t));
    else t=Math.max(0,Math.min(v.duration,t));
    // A hidden/replaced bar is not a reason to lose the user's final seek.
    // Never use media writes for preview; only a verified release can commit.
    const commitDirect=()=>{
      if(!same()||(browser?.active&&browser.id===id))return 'stale';
      try{v.currentTime=t;}catch{return 'error';}
      const near=Math.abs(v.currentTime-t)<=.75;
      window.__chapterBarCommandEvidence={op,gesture,target:t,delivered:true,observed:near||!!v.seeking,confirmed:near&&!v.seeking,fallback:true};
      return 'ok';
    };
    const unavailable=()=>ending?commitDirect():'scrub-ui-unavailable';
    if(s&&s.gesture!==gesture){if(ending)return 'stale';s.release('cancel');s=null;}
    if(!s){
      const bar=p.querySelector('.ytp-progress-bar');
      if(!bar||!p.contains(bar)||typeof MouseEvent!=='function')return unavailable();
      s={version:2,id,video:v,player:p,bar,gesture,initialTime:v.currentTime,wasPlaying:!v.paused&&!v.ended,timer:null,lastTarget:null,point:null,down:false};
      const session=s;
      s.emit=(type,position,buttons,over=false)=>{
        if(!same()||!p.contains(session.bar))return false;
        const r=session.bar.getBoundingClientRect();
        if(!r||!Number.isFinite(r.left)||!Number.isFinite(r.top)||!Number.isFinite(r.width)||!Number.isFinite(r.height)||r.width<=0||r.height<=0)return false;
        const x=r.left+Math.max(0,Math.min(1,position/v.duration))*r.width,y=r.top+r.height/2;
        const target=document.elementFromPoint?.(Math.max(r.left+.01,Math.min(r.left+r.width-.01,x)),y);
        const receiver=target&&session.bar.contains?.(target)?target:session.bar;
        receiver.dispatchEvent(new MouseEvent(type,{bubbles:true,cancelable:true,composed:true,view:window,clientX:x,clientY:y,button:0,buttons,relatedTarget:over?null:undefined}));
        session.point=position;return true;
      };
      s.release=(mode)=>{
        clearTimeout(session.timer);
        window.removeEventListener('pagehide',session.lost,true);
        window.removeEventListener('blur',session.lost,true);
        document.removeEventListener('visibilitychange',session.visibility,true);
        if(window.__chapterBarNativeScrubV1!==session)return false;
        delete window.__chapterBarNativeScrubV1;
        let released=false;
        if(mode&&same()){
          // A genuine resume during the gesture is newer than the initial
          // playback snapshot. Do not undo it when a synthetic mouse-up
          // happens to restore a paused state.
          const resumedDuringGesture=!v.paused;
          // No public cancel primitive: release at origin, not preview, and
          // restore media only while the exact original player is current.
          const cancel=mode!=='commit';
          const point=cancel?session.initialTime:session.point;
          if(session.down&&Number.isFinite(point)){
            released=session.emit('mouseup',point,0);
            session.emit('mouseout',point,0,true);
          }
          if(cancel&&Number.isFinite(session.initialTime)&&Math.abs(v.currentTime-session.initialTime)>.25){
            try{const original=Math.max(0,Math.min(v.duration,session.initialTime));if(typeof p.seekTo==='function')p.seekTo(original,true);else v.currentTime=original;}catch{}
          }
          if((session.wasPlaying||resumedDuringGesture)&&!v.ended){if(v.paused)Promise.resolve(v.play()).catch(()=>{});}
          else if(!v.paused)v.pause();
        }
        return released;
      };
      s.lost=()=>session.release('cancel');
      s.visibility=()=>{if(document.visibilityState==='hidden')session.release('cancel');};
      window.__chapterBarNativeScrubV1=s;
      window.addEventListener('pagehide',s.lost,true);
      window.addEventListener('blur',s.lost,true);
      document.addEventListener('visibilitychange',s.visibility,true);
      // Prime hover at the requested point so YouTube reveals its own controls.
      if(!s.emit('mouseover',t,0,true)||!s.emit('mousemove',t,0)||!s.emit('mousedown',t,1)){s.release('cancel');return unavailable();}
      s.down=true;
      s.lastTarget=t;
    }
    clearTimeout(s.timer);
    const session=s;
    s.timer=setTimeout(()=>session.release('cancel'),2000);
    // No seekTo/currentTime writes during preview. Only YouTube's gesture handlers
    // may update its preview, thumbnail, progress bar, or media position.
    if(s.lastTarget!==t){
      if(!s.emit('mousemove',t,1)){s.release('cancel');return unavailable();}
      s.lastTarget=t;
    }else if(ending===false&&s.down&&s.point===t){
      // The first held move lets handlers enter drag mode even without displacement.
      if(!s.sentHeldMove){s.emit('mousemove',t,1);s.sentHeldMove=true;}
    }
    const evidence=()=>{
      const bar=s.bar,raw=bar?.getAttribute?.('aria-valuenow'),max=bar?.getAttribute?.('aria-valuemax');
      const slider=raw!=null&&raw!==''&&max!=null&&Math.abs(Number(max)-v.duration)<=Math.max(1,v.duration*.001)?Number(raw):NaN;
      const target=Math.max(0,Math.min(v.duration,t));
      const near=x=>Number.isFinite(x)&&Math.abs(x-target)<=.75;
      return {media:near(v.currentTime),slider:near(slider),seeking:!!v.seeking,playerScrubbing:!!p.classList.contains('ytp-scrubbing')};
    };
    const before=evidence();
    if(ending){
      const delivered=s.release('commit');
      // The synthetic pointer is quantized to the full YouTube progress bar.
      // A chapter-local commit must preserve its exact bounded target even
      // when that pointer rounds into an adjacent chapter. Only the final
      // commit uses the media clock; previews remain native UI gestures.
      const after=evidence();
      // Dispatch success is not proof of a seek: synthetic mouse-up can be
      // ignored or the progress UI can disappear during a native gesture.
      // A pending real media seek is allowed to settle for unbounded scrubs.
      if(bounded||!delivered||(!after.media&&!after.seeking))return commitDirect();
      window.__chapterBarCommandEvidence={op,gesture,target:t,delivered,observed:after.media||after.slider||after.seeking,confirmed:delivered&&after.media&&!v.seeking};
      return delivered?'ok':'scrub-ui-unavailable';
    }
    window.__chapterBarCommandEvidence={op,gesture,target:t,delivered:true,observed:before.media||before.slider||before.seeking||before.playerScrubbing,confirmed:false};
    return 'ok';
  }
  if(s)s.release('cancel');
  if(op==='seek'&&Number.isFinite(t)){seek();return 'ok';}
  if(op==='toggle'){
    const desiredPaused=!v.paused;
    const request={request:gesture||'',id,video:v,player:p,desiredPaused,status:'pending'};
    window.__chapterBarPlaybackV2=request;
    const settle=status=>{if(window.__chapterBarPlaybackV2===request&&same())request.status=status;};
    try{
      if(desiredPaused){v.pause();settle('delivered');}
      else Promise.resolve(v.play()).then(()=>settle('delivered'),()=>settle('rejected'));
    }catch{settle('rejected');}
    window.__chapterBarCommandEvidence={op,request:request.request,desiredPaused,status:request.status};
    return request.status==='rejected'?'error':'ok';
  }
  return 'invalid';
})
