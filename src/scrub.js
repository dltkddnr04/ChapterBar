// Drive YouTube's own progress bar, not repeated media seeks.
// Mouse events are intentionally synthetic: the page may reject them.
((op,id,t,gesture,bounds=null) => {
  const shorts=location.pathname.startsWith('/shorts/');
  const player=()=>document.querySelector(shorts?'#shorts-player':'#movie_player');
  const p=player(),video=()=>p?.querySelector('video.html5-main-video'),v=video();
  const same=()=>{
    const route=shorts?location.pathname.match(/^\/shorts\/([a-zA-Z0-9_-]+)\/?$/)?.[1]:
      location.pathname==='/watch'&&new URL(location.href).searchParams.get('v');
    if(location.hostname!=='www.youtube.com'||route!==id||video()!==v||player()!==p||p?.classList.contains('ad-showing'))return false;
    const playerID=p?.getVideoData?.()?.video_id,flexID=shorts?null:document.querySelector('ytd-watch-flexy')?.getAttribute('video-id');
    return ((!shorts&&!playerID)||playerID===id)&&(!flexID||flexID===id);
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
      s={version:2,id,shorts,video:v,player:p,bar,gesture,initialTime:v.currentTime,wasPlaying:!v.paused&&!v.ended,timer:null,frame:null,lastTarget:null,point:null,down:false};
      const session=s;
      const fullscreen=()=>document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||v.webkitDisplayingFullscreen;
      const focused=()=>typeof document.hasFocus!=='function'||document.hasFocus();
      // WebKit truncates MouseEvent coordinates to whole CSS pixels. A
      // PointerEvent can carry fractional coordinates to the same mouse
      // listeners, so slow movement on a narrow track stays continuous.
      let MouseInput=MouseEvent;
      if(!fullscreen()&&typeof window.PointerEvent==='function'){
        try{if(new window.PointerEvent('mousemove',{clientX:.5}).clientX===.5)MouseInput=window.PointerEvent;}catch{}
      }
      // YouTube gives each chapter its own pixel range, with fixed gaps
      // between ranges. A single linear projection can miss by many seconds.
      // Discover the nodes once per gesture, then read only the target rect
      // alongside the bar rect so a resize does not invalidate the mapping.
      const snapshot=window.__chapterBarStateSnapshot;
      const chapters=snapshot?.id===id&&snapshot.duration===v.duration?snapshot.chapters:null;
      const nodes=chapters?.length>1?bar.querySelectorAll?.('.ytp-chapter-hover-container'):null;
      const chapterX=(position,r)=>{
        if(!nodes||nodes.length!==chapters.length||snapshot.duration!==v.duration)return null;
        let lo=0,hi=chapters.length;
        while(lo+1<hi){const mid=(lo+hi)>>1;if(chapters[mid].start<=position)lo=mid;else hi=mid;}
        const a=chapters[lo].start,b=chapters[lo+1]?.start??v.duration,node=nodes[lo];
        if(!(a<=position&&position<=b&&b>a)||!bar.contains(node))return null;
        const c=node.getBoundingClientRect();
        if(!(c.width>0&&c.left>=r.left-1&&c.left+c.width<=r.left+r.width+1))return null;
        const x=c.left+(position-a)/(b-a)*c.width;
        if(MouseInput!==MouseEvent){
          const inset=Math.min(.01,c.width/2);
          return Math.max(c.left+(lo?inset:0),Math.min(c.left+c.width-(lo+1<chapters.length?inset:0),x));
        }
        // Integer-only events need the closest representable pixel.
        const pixel=Math.round(x);
        // Stay out of inter-chapter gaps on both sides, including when
        // fractional layout coordinates round to an adjacent segment.
        const left=lo?Math.floor(c.left)+1:Math.ceil(c.left);
        const right=lo+1<chapters.length?Math.ceil(c.left+c.width)-1:Math.floor(c.left+c.width);
        return left<=right?Math.max(left,Math.min(right,pixel)):null;
      };
      s.emit=(type,position,buttons,over=false)=>{
        if(!same()||!p.contains(session.bar)||!Number.isFinite(v.duration)||v.duration<=0)return false;
        const r=session.bar.getBoundingClientRect();
        if(!r||!Number.isFinite(r.left)||!Number.isFinite(r.top)||!Number.isFinite(r.width)||!Number.isFinite(r.height)||r.width<=0||r.height<=0)return false;
        const x=chapterX(position,r)??(r.left+Math.max(0,Math.min(1,position/v.duration))*r.width),y=r.top+r.height/2;
        const target=document.elementFromPoint?.(Math.max(r.left+.01,Math.min(r.left+r.width-.01,x)),y);
        const receiver=target&&session.bar.contains?.(target)?target:session.bar;
        receiver.dispatchEvent(new MouseInput(type,{pointerType:'mouse',pointerId:1,isPrimary:true,bubbles:true,cancelable:true,composed:true,view:window,clientX:x,clientY:y,button:0,buttons,relatedTarget:over?null:undefined}));
        session.point=position;return true;
      };
      // In an ordinary window several replies can fit between paints. Keep
      // only the last two positions and do YouTube's drag work once per paint.
      // The initial down/held move and the final release stay synchronous.
      if(!fullscreen()&&focused()&&typeof window.requestAnimationFrame==='function'&&typeof window.cancelAnimationFrame==='function'){
        const owner=window.__chapterBarOwner,token=window.__chapterBarDocumentToken;
        const revision=window.__chapterBarPresentationV1?.value;
        const sampleMs=1000/60;
        let previous=t,received=performance.now(),direction=0,blend=false;
        const schedule=()=>{
          if(session.frame===null)session.frame=window.requestAnimationFrame(flush);
        };
        s.enqueue=position=>{
          const now=performance.now(),elapsed=now-received;
          previous=session.lastTarget;
          const dir=Math.sign(position-previous);
          blend=dir===direction&&elapsed>0&&elapsed<4*sampleMs;
          direction=dir;received=now;session.lastTarget=position;
          schedule();
        };
        const flush=()=>{
          session.frame=null;
          if(window.__chapterBarNativeScrubV1!==session)return;
          if(window.__chapterBarOwner!==owner||window.__chapterBarDocumentToken!==token||window.__chapterBarBrowserScrubV1?.active){
            session.release(false);return;
          }
          if(document.hidden||document.visibilityState==='hidden'||!focused()||fullscreen()||window.__chapterBarPresentationV1?.value!==revision){
            session.release('cancel');return;
          }
          // A sample just before paint can be followed by an empty frame.
          // Spread at most half a step over that frame, never extrapolating.
          // A reversal, pause or older sample uses the exact target.
          const target=session.lastTarget;
          const weight=blend ? .5*Math.max(0,1-(performance.now()-received)/sampleMs) : 0;
          const next=target+(previous-target)*weight;
          blend=false;
          if(next!==session.point&&!session.emit('mousemove',next,1)){session.release('cancel');return;}
          if(next!==target&&window.__chapterBarNativeScrubV1===session)schedule();
        };
      }
      s.release=(mode)=>{
        clearTimeout(session.timer);
        if(session.frame!==null){window.cancelAnimationFrame(session.frame);session.frame=null;}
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
      // Focus can move between descendants of the player during mouse-down.
      s.lost=e=>{if(e.type!=='blur'||!e.target||e.target===window)session.release('cancel');};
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
    if(!ending&&s.enqueue&&s.lastTarget!==t){
      s.enqueue(t);
    }else if(ending?s.point!==t:s.lastTarget!==t){
      // The final target may already be queued but not yet dispatched.
      if(!s.emit('mousemove',t,1)){s.release('cancel');return unavailable();}
      s.lastTarget=t;
    }else if(ending===false&&s.down&&s.point===t){
      // The first held move lets handlers enter drag mode even without displacement.
      if(!s.sentHeldMove){s.emit('mousemove',t,1);s.sentHeldMove=true;}
    }
    if(!ending&&s.point!==t){
      // The player still reflects the previous frame. Don't read its
      // slider as evidence for a move that hasn't been dispatched yet.
      window.__chapterBarCommandEvidence={op,gesture,target:t,queued:true,delivered:false,observed:false,confirmed:false};
      return 'ok';
    }
    const evidence=()=>{
      const bar=s.bar,raw=bar?.getAttribute?.('aria-valuenow'),max=bar?.getAttribute?.('aria-valuemax');
      const slider=raw!=null&&raw!==''&&max!=null&&Math.abs(Number(max)-v.duration)<=Math.max(1,v.duration*.001)?Number(raw):NaN;
      const target=Math.max(0,Math.min(v.duration,t));
      const near=x=>Number.isFinite(x)&&Math.abs(x-target)<=.75;
      return {media:near(v.currentTime),slider:near(slider),seeking:!!v.seeking,playerScrubbing:!!p.classList.contains('ytp-scrubbing')};
    };
    if(ending){
      const delivered=s.release('commit');
      const after=evidence();
      // A pending seek can itself be for the wrong pixel. Correct it only
      // on release, allowing small media-clock rounding errors.
      if(bounded||!delivered||!Number.isFinite(v.currentTime)||Math.abs(v.currentTime-t)>.01)return commitDirect();
      window.__chapterBarCommandEvidence={op,gesture,target:t,delivered,observed:after.media||after.slider||after.seeking,confirmed:delivered&&after.media&&!v.seeking};
      return delivered?'ok':'scrub-ui-unavailable';
    }
    const before=evidence();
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
