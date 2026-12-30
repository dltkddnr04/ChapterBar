(window.__chapterBarStateReaderV5 = (knownHeatToken, fast, knownMetadataToken="", resident=false) => {
  // The route guard or combined command owns the final JSON serialization.
  // Standalone discovery keeps the complete, string-valued recovery reply.
  const reply=state=>resident?state:JSON.stringify(state);
  // Standalone inspection and --verbose keep the candidate lists. Normal
  // rendering needs only the active label and index, including on a full scan.
  const detailed=/*CHAPTERBAR_DIAGNOSTICS*/ true;
  // Shorts keeps preloaded videos beside the active shared player. Never
  // choose a document-wide video or a dormant watch page on that route.
  const target=()=>{
    if(location.hostname!=='www.youtube.com')return {};
    const shortID=location.pathname.match(/^\/shorts\/([a-zA-Z0-9_-]+)\/?$/)?.[1];
    const id=shortID||(location.pathname==='/watch'&&new URL(location.href).searchParams.get('v'));
    if(!id)return {};
    const player=document.querySelector(shortID?'#shorts-player':'#movie_player');
    const video=player?.querySelector('video.html5-main-video');
    return {id,player,video,shorts:!!shortID};
  };
  const {id:urlID,player:p,video:v,shorts}=target();
  const native=window.__chapterBarNativeScrubV1;
  if(native&&(native.id!==urlID||native.video!==v||native.player!==p||p?.classList.contains('ad-showing')))native.release(false);
  else if(native&&!p?.contains(native.bar))native.release('cancel');
  const inactive=()=>{
    // An ad or an SPA navigation can swallow pointer-up, then restore the
    // same player nodes. Never resume an old gesture on the next video.
    window.__chapterBarBrowserScrubV1?.bind?.(null);
    return reply({active:false});
  };
  if(!urlID||!v||!p||p.classList.contains('ad-showing')||!Number.isFinite(v.duration)||v.duration<=0||!Number.isFinite(v.currentTime)||!Number.isFinite(v.playbackRate))return inactive();
  const id=urlID;
  const flexy=shorts?null:document.querySelector('ytd-watch-flexy');
  const flexID=flexy?.getAttribute('video-id'); if(flexID&&flexID!==id)return inactive();
  const playerID=p.getVideoData?.()?.video_id; if((shorts||playerID)&&playerID!==id)return inactive();
  // Keep a document-scoped presentation revision, including transitions that
  // happen entirely between two native polls (leave tab, then return).
  if(!window.__chapterBarPresentationV1){
    const revision={value:0};
    const changed=()=>{revision.value++;};
    window.__chapterBarPresentationV1=revision;
    const events=['visibilitychange','fullscreenchange','webkitfullscreenchange','webkitbeginfullscreen','webkitendfullscreen'];
    if(typeof document.addEventListener==='function'){
      for(const event of events)document.addEventListener(event,changed,true);
    }
    // The first pageshow may arrive after the player is already usable.
    // Only a restored document needs a new presentation generation.
    const restored=event=>{if(event.persisted)changed();};
    if(typeof window.addEventListener==='function')window.addEventListener('pageshow',restored,true);
    revision.dispose=()=>{
      for(const event of events)document.removeEventListener?.(event,changed,true);
      window.removeEventListener?.('pageshow',restored,true);
    };
  }
  // A previous video's cached paths/titles must not survive a confirmed SPA switch.
  const session=window.__touchBarVideoSession;
  const sameDuration=d=>Number.isFinite(d)&&Math.abs(d-v.duration)<=.01;
  if(!session||session.shorts!==shorts||session.id!==id||!sameDuration(session.duration)){
    delete window.__touchBarVerifiedChapters;delete window.__touchBarChapterLabels;delete window.__chapterBarStateSnapshot;delete window.__chapterBarHeatCheckedAt;
    // A raster is immutable data, not a live bridge closure. On reconnect,
    // retain it only if its recorded video ID and duration still match.
    const cached=window.__touchBarHeatCache;
    let identity=null;try{identity=JSON.parse(cached?.identity||'null');}catch{}
    if((session&&shorts!==session.shorts)||!Array.isArray(identity)||identity[0]!==id||!sameDuration(identity[1]))delete window.__touchBarHeatCache;
    // During in-page navigation the player may still contain the last video's paths.
    window.__touchBarVideoSession={id,shorts,duration:v.duration,
      stalePaths:identity?.[0]!==id?cached?.paths:null, misses:0};
  }
  // A document-scoped tracker survives fullscreen player/bar replacement.
  // Install both pointer and mouse capture: Safari fullscreen can deliver a
  // compatibility mouse sequence even when PointerEvent is available.
  let browser=window.__chapterBarBrowserScrubV1;
  if(browser&&browser.version!==9){browser.dispose();delete window.__chapterBarBrowserScrubV1;browser=null;}
  if(!browser&&typeof document.addEventListener==='function'&&typeof window.addEventListener==='function'){
    browser={version:9,id:null,player:null,video:null,active:false,time:0,pendingX:null,pointer:null,kind:null,bar:null,settle:null,preview:null,initialMedia:null,initialSlider:null,fullscreenAt:(document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||v.webkitDisplayingFullscreen)?Date.now():-Infinity};
    const b=browser;
    const clock=()=>Date.now();
    const stop=()=>{b.active=false;b.pendingX=null;b.pointer=null;b.kind=null;b.bar=null;b.settle=null;b.preview=null;b.initialMedia=null;b.initialSlider=null;};
    const current=()=>{
      const {id,player,video,shorts}=target();
      if(!id||!player||!video||player.classList.contains('ad-showing')||!Number.isFinite(video.duration)||video.duration<=0)return null;
      const playerID=player.getVideoData?.()?.video_id,flexID=shorts?null:document.querySelector('ytd-watch-flexy')?.getAttribute('video-id');
      if(((shorts||playerID)&&playerID!==id)||(flexID&&flexID!==id))return null;
      return {id,player,video};
    };
    const bind=target=>{
      if(!target){stop();return false;}
      if(b.id!==target.id||b.video!==target.video)stop();
      if(b.player!==target.player&&b.active)b.bar=null;
      Object.assign(b,target);return true;
    };
    const validBar=bar=>bar&&b.player?.contains(bar);
    const barAt=e=>{
      const candidates=[e.target,...(e.composedPath?.()||[])];
      for(const el of candidates){
        const bar=el?.closest?.('.ytp-progress-bar');
        if(validBar(bar))return bar;
      }
      if(Number.isFinite(e.clientX)&&Number.isFinite(e.clientY)){
        const bar=document.elementFromPoint?.(e.clientX,e.clientY)?.closest?.('.ytp-progress-bar');
        if(validBar(bar))return bar;
      }
      return null;
    };
    const sampleX=x=>{
      if(!validBar(b.bar)||!Number.isFinite(x))return false;
      const r=b.bar.getBoundingClientRect?.();
      if(!r||!Number.isFinite(r.left)||!Number.isFinite(r.width)||r.width<=0)return false;
      b.time=Math.max(0,Math.min(1,(x-r.left)/r.width))*b.video.duration;return true;
    };
    const sample=e=>{
      b.pendingX=null;
      if(!validBar(b.bar))b.bar=barAt(e)||b.player?.querySelector?.('.ytp-progress-bar');
      return sampleX(e.clientX);
    };
    // The pointer's x-coordinate is only a fallback: chapter gaps and
    // YouTube fine-scrubbing can use a different mapping from the visible bar.
    const slider=()=>{
      const bar=validBar(b.bar)?b.bar:b.player?.querySelector?.('.ytp-progress-bar');
      const min=bar?.getAttribute?.('aria-valuemin'),max=bar?.getAttribute?.('aria-valuemax'),now=bar?.getAttribute?.('aria-valuenow');
      if(min==null||max==null||now==null||min===''||max===''||now==='')return null;
      const a=Number(min),z=Number(max),t=Number(now);
      if(![a,z,t].every(Number.isFinite)||a!==0||Math.abs(z-b.video.duration)>Math.max(1,b.video.duration*.001)||t<a||t>z)return null;
      return Math.max(0,Math.min(b.video.duration,t));
    };
    const tooltip=()=>{
      // Current YouTube markup can put an empty .ytp-tooltip-text before
      // the actual timestamp. Avoid a layout read for empty/non-clock text.
      const el=b.player?.querySelector?.('.ytp-tooltip.ytp-preview .ytp-tooltip-progress-bar-pill-time-stamp')||
        b.player?.querySelector?.('.ytp-tooltip.ytp-preview .ytp-tooltip-text');
      if(!el)return null;
      // Only parse a standalone clock, never a title, count, or localized prose.
      const str=String(el.textContent||'').trim();
      if(!/^\d{1,3}:\d{2}(?::\d{2})?$/.test(str)||!el.getClientRects?.().length)return null;
      const parts=str.split(':').map(Number);if(parts.slice(1).some(x=>x>=60))return null;
      const t=parts.reduce((a,x)=>a*60+x,0);
      return t>=0&&t<=b.video.duration+.5?Math.min(t,b.video.duration):null;
    };
    const preview=()=>{
      // Coalesce high-rate trusted pointer events. Read the bar geometry
      // once per preview sample rather than forcing layout on each move.
      if(!validBar(b.bar))b.bar=b.player.querySelector?.('.ytp-progress-bar');
      if(b.pendingX!==null){sampleX(b.pendingX);b.pendingX=null;}
      const actual=b.video.currentTime,value=slider(),tip=tooltip();
      // Preserve YouTube's semantic preview when its mapping differs from
      // pointer geometry (fine scrub/chapter gaps). When the whole-second
      // clock agrees with a precise coordinate, retain the fractional value.
      const sliderValid=value!==null&&(b.initialSlider===null||Math.abs(value-b.initialSlider)>.01||Math.abs(value-b.time)<=1);
      if(tip!==null){
        if(sliderValid&&!Number.isInteger(value)&&Math.abs(value-tip)<1&&Math.abs(value-b.time)>.01)
          return {time:value,source:'player-slider'};
        if(Math.abs(b.time-tip)<1&&(!sliderValid||Math.abs(value-b.time)<1))
          return {time:b.time,source:'preview-clock'};
        return {time:tip,source:'preview-clock'};
      }
      if(sliderValid){
        if(Number.isInteger(value)&&Math.abs(b.time-value)<1)return {time:b.time,source:'player-slider'};
        return {time:value,source:'player-slider'};
      }
      if(Number.isFinite(actual)&&(b.video.seeking||Math.abs(actual-b.initialMedia)>.5))return {time:actual,source:'media-clock'};
      return {time:b.time,source:'pointer-fallback'};
    };
    const kind=e=>e.type?.startsWith('pointer')?'pointer':'mouse';
    const matches=e=>b.active&&b.kind===kind(e)&&(b.kind==='mouse'||e.pointerId===b.pointer);
    const begin=(e,bar)=>{
      b.settle=null;b.preview=null;b.bar=bar;b.initialMedia=b.video.currentTime;b.initialSlider=slider();if(!sample(e)){stop();return;}
      const native=window.__chapterBarNativeScrubV1;
      if(native)native.release('cancel');
      b.kind=kind(e);b.pointer=b.kind==='pointer'?e.pointerId:0;b.active=true;
    };
    const down=e=>{
      if(e.isTrusted!==true||e.button!==0||e.isPrimary===false||b.active||!bind(current()))return;
      const bar=barAt(e);if(bar)begin(e,bar);
    };
    const move=e=>{
      if(e.isTrusted!==true||e.isPrimary===false)return;
      // Reject compatibility mouse duplicates and idle hover before DOM discovery.
      if(b.active?!matches(e):!(e.buttons&1))return;
      if(b.active){
        if(e.buttons===0&&e.pointerType!=='touch'){stop();return;}
        // The reader and pointer-up both revalidate the player before
        // consuming the latest move. No DOM or player API calls per move.
        if(Number.isFinite(e.clientX))b.pendingX=e.clientX;
        return;
      }
      // A fullscreen transition can swallow the first down. Recover only from
      // a held primary button and positive progress-bar/scrubbing evidence.
      if(!(e.buttons&1))return;
      // Synthetic native scrubbing can set ytp-scrubbing itself. Only a
      // genuine browser down may preempt that active native gesture.
      if(window.__chapterBarNativeScrubV1||!bind(current()))return;
      const bar=barAt(e);
      const playerScrubbing=b.player.classList.contains('ytp-scrubbing');
      if(playerScrubbing||(bar&&clock()-b.fullscreenAt<2000)){
        const targetBar=bar||b.player.querySelector?.('.ytp-progress-bar');
        if(validBar(targetBar))begin(e,targetBar);
      }
    };
    const up=e=>{
      if(e.isTrusted!==true||!matches(e))return;
      if(e.type==='pointercancel'){stop();return;}
      if(!bind(current())||!matches(e))return;
      // Do not resample mouse-up: the player may already have changed its
      // geometry or switched out of fine scrubbing. Never pin that estimate.
      // Consume the last held move even if release beats the next bridge read.
      // Never replace a semantic preview with raw geometry after UI teardown.
      let last=b.preview;
      if(!last||b.pendingX!==null){
        const fresh=preview();
        if(!last||fresh.source!=='pointer-fallback'||last.source==='pointer-fallback')last=fresh;
      }
      const actual=b.video.currentTime,at=clock();
      stop();
      b.settle={last,actual,at,seeked:false};
    };
    const seeked=e=>{if(b.settle&&e.target===b.video)b.settle.seeked=true;};
    b.position=()=>{
      if(b.active){
        b.preview=preview();
        return {scrubbing:true,scrubSettling:false,scrubTime:b.preview.time,scrubSource:b.preview.source};
      }
      const s=b.settle;
      if(s){
        const age=clock()-s.at,video=b.video;
        // Switch to the real media clock as soon as the seek starts, and
        // disable extrapolation while it settles. Never retain a guessed
        // release coordinate for a long timeout.
        if(!video||age>=350||s.seeked&&!video.seeking){b.settle=null;}
        else {
          const actual=video.currentTime;
          const actualKnown=video.seeking||Math.abs(actual-s.actual)>.15||Math.abs(actual-s.last.time)<=.25;
          return {scrubbing:false,scrubSettling:true,scrubTime:actualKnown||age>=120?actual:s.last.time,scrubSource:actualKnown||age>=120?'media-clock':'last-preview'};
        }
      }
      return {scrubbing:false,scrubSettling:false,scrubTime:null,scrubSource:'media-clock'};
    };
    const fullscreen=()=>{b.fullscreenAt=clock();bind(current());if(b.active){b.bar=null;b.pendingX=null;}};
    // The capture listener also sees ytd-app lose focus to the slider
    // immediately after pointer-down. Only a window blur ends the gesture.
    const blur=e=>{if(!e.target||e.target===window)stop();};
    const visibility=()=>{if(document.visibilityState==='hidden')stop();else b.fullscreenAt=clock();};
    const handlers=[['pointerdown',down],['pointermove',move],['pointerup',up],['pointercancel',up],['mousedown',down],['mousemove',move],['mouseup',up],['blur',blur],['pagehide',stop]];
    for(const [name,fn] of handlers)window.addEventListener(name,fn,true);
    const docHandlers=[['seeked',seeked],['visibilitychange',visibility],['fullscreenchange',fullscreen],['webkitfullscreenchange',fullscreen],['webkitbeginfullscreen',fullscreen],['webkitendfullscreen',fullscreen]];
    for(const [name,fn] of docHandlers)document.addEventListener(name,fn,true);
    b.bind=bind;
    b.dispose=()=>{stop();for(const [name,fn] of handlers)window.removeEventListener(name,fn,true);for(const [name,fn] of docHandlers)document.removeEventListener(name,fn,true);};
    window.__chapterBarBrowserScrubV1=b;
  }
  if(browser)browser.bind({id,player:p,video:v});
  const position=browser?.position?.()||{scrubbing:false,scrubSettling:false,scrubTime:null,scrubSource:'media-clock'};
  if(position.scrubTime!==null)position.scrubTime=Math.max(0,Math.min(v.duration,position.scrubTime));
  // Fast path: preserve verified chapter metadata and raster identity; update
  // only the live fields. Full scans still run periodically and on identity changes.
  const playback=window.__chapterBarPlaybackV2;
  const playbackState=playback&&playback.id===id&&playback.video===v&&playback.player===p?{request:playback.request,desiredPaused:playback.desiredPaused,status:playback.status}:null;
  // A seek can leave separate islands, and eviction can shrink them even
  // while paused. Keep start/end seconds live on both full and delta reads.
  const buffered=[];
  try {
    const ranges=v.buffered;
    const count=Math.min(ranges?.length||0,2048);
    for(let i=0;i<count;i++){
      const a=ranges.start(i),b=ranges.end(i);
      if(!Number.isFinite(a)||!Number.isFinite(b))continue;
      const start=Math.max(0,a),end=Math.min(v.duration,b);
      if(start<end&&(!buffered.length||start>=buffered[buffered.length-1]))buffered.push(start,end);
    }
  } catch {buffered.length=0;}
  const live={playback:playbackState,presentationRevision:window.__chapterBarPresentationV1.value,time:Math.max(0,Math.min(v.duration,v.currentTime)),duration:v.duration,buffered,paused:!!(v.paused||v.ended),seeking:!!v.seeking,...position,advancing:!v.paused&&!v.ended&&!v.seeking&&(v.readyState==null||v.readyState>=3),rate:v.playbackRate};
  const snapshot=window.__chapterBarStateSnapshot;
  // Even if native polling stays on the fast path, revisit the actual SVG
  // at least every two seconds of active polling. A missing graph must not
  // become a permanent negative cache. Do not run synthetic hover events.
  const heatSession=window.__touchBarVideoSession;
  const heatNow=Date.now(),heatAge=heatNow-(window.__chapterBarHeatCheckedAt??-Infinity);
  // An ongoing gesture must not trigger SVG rasterization or chapter scans.
  // A missing/mismatched snapshot still requires the verified full path.
  // Native previews are synthetic gestures and are not browser-owned scrubs.
  const nativeGesture=window.__chapterBarNativeScrubV1;
  const deferMetadata=position.scrubbing||position.scrubSettling||
    (nativeGesture?.id===id&&nativeGesture.video===v&&nativeGesture.player===p);
  if(snapshot?.id===id&&snapshot.duration===v.duration&&
      (deferMetadata||(fast&&heatAge>=0&&heatAge<(heatSession.retryMs??2000)))){
    const diagnostic=snapshot.diagnostics||{};
    const chapters=snapshot.chapters||[];let index=chapters.length?0:null;
    if(index!==null){
      let lo=0,hi=chapters.length;
      while(lo+1<hi){const mid=lo+Math.floor((hi-lo)/2);if(chapters[mid].start<=live.time)lo=mid;else hi=mid;}
      index=lo;
    }
    const title=index===null?null:chapters[index].title||null;
    const diagnostics={activeIndex:index,activeTitle:title};
    if(detailed)Object.assign(diagnostics,{namedCount:diagnostic.namedCount,heatGeometry:diagnostic.heatGeometry,heatCalibration:diagnostic.heatCalibration,heatReason:diagnostic.heatReason});
    const result={...snapshot,...live,diagnostics};
    if(result.heatToken&&result.heatToken===knownHeatToken)delete result.heatImage;
    if(result.metadataToken&&result.metadataToken===knownMetadataToken)delete result.chapters;
    return reply(result);
  }
  const text=o=>typeof o==='string'?o:o?.simpleText||o?.runs?.map(x=>x.text).join('')||o?.content||'';
  const clean=s=>String(s??'').trim().replace(/\s+/g,' ');
  const norm=arr=>{if(!Array.isArray(arr)||arr.length<2)return [];const out=arr.map(x=>({start:Number(x?.chapterRenderer?.timeRangeStartMillis??NaN)/1000,title:clean(text(x?.chapterRenderer?.title))}));return out.every((x,i)=>Number.isFinite(x.start)&&x.start>=0&&x.start<v.duration&&x.title&&(i===0?x.start===0:x.start>out[i-1].start))?out:[];};
  const diag={playerID:playerID||null,flexID:flexID||null,candidates:[],dom:null,activeTitle:null,activeIndex:null};
  const titleEl=shorts?null:p.querySelector?.('.ytp-chapter-title-content');
  const activeTitle=clean(titleEl?.textContent);diag.activeTitle=activeTitle||null;
  // Read only actual player's chapter containers, not panels, recommendations or transcripts.
  // Geometry is an approximate cross-check; native metadata supplies exact timestamps.
  let dom=null;
  try {
    const containers=shorts?[]:[...(p.querySelectorAll?.('.ytp-chapters-container')||[])];
    for(const container of containers){
      const es=[...(container.querySelectorAll?.('.ytp-chapter-hover-container')||[])];
      if(es.length<1)continue;
      const r=es.map(e=>e.getBoundingClientRect());
      if(r.some(x=>!Number.isFinite(x.left)||!Number.isFinite(x.right)||x.right<=x.left))continue;
      const left=r[0].left,span=r[r.length-1].right-left;
      if(span<100||r.some((x,i)=>i>0&&(x.left<r[i-1].right-1||x.left-r[i-1].right>Math.max(12,span*.03)||Math.abs(x.top-r[0].top)>4)))continue;
      const parent=container.getBoundingClientRect?.();
      if(parent?.width>0&&(span/parent.width<.85||span/parent.width>1.1))continue;
      // YouTube inserts fixed pixel gaps between chapters. Remove them before converting pixels to seconds.
      const widths=r.map(x=>x.right-x.left), contentWidth=widths.reduce((a,b)=>a+b,0);
      let offset=0;const timeFractions=widths.map(w=>{const f=offset/contentWidth;offset+=w;return f;});
      dom={left,span,fractions:timeFractions,visualFractions:r.map(x=>(x.left-left)/span),rects:r};break;
    }
  }catch(e){diag.geometryError=String(e);}
  if(detailed&&dom)diag.dom={count:dom.fractions.length,starts:dom.fractions.map(f=>Math.round(f*v.duration*100)/100)};
  const indexAt=(arr,t)=>{let i=0;while(i+1<arr.length&&arr[i+1].start<=t)i++;return i;};
  const candidates=[], heatCandidates=[], boundarySets=[];
  const parseTime=s=>{const t=clean(s);if(!/^\d{1,3}:\d{2}(?::\d{2})?$/.test(t))return NaN;const parts=t.split(':').map(Number);if(parts.slice(1).some(n=>n>=60))return NaN;return parts.reduce((a,b)=>a*60+b,0);};
  const valid=arr=>Array.isArray(arr)&&arr.length>=2&&arr.every((x,i)=>Number.isFinite(x.start)&&x.start>=0&&x.start<v.duration&&x.title&&(i===0?x.start===0:x.start>arr[i-1].start));
  function add(arr,source,key){if(valid(arr))candidates.push({chapters:arr,source,key});}
  function panelItems(items,source,key){
    const arr=[];
    for(const item of items||[]){const m=item?.macroMarkersListItemRenderer;if(!m)continue;const ep=m.onTap?.watchEndpoint;if(ep?.videoId&&ep.videoId!==id)return;arr.push({start:ep?.startTimeSeconds!=null?Number(ep.startTimeSeconds):parseTime(text(m.timeDescription)),title:clean(text(m.title))});}
    add(arr,source,key);
  }
  function collectDescription(desc,source){
    if(shorts||typeof desc!=='string')return;
    const arr=[];
    for(const line of desc.split(/\r?\n/)){const m=line.match(/^\s*(?:[-•*]\s*)?(\d{1,3}:\d{2}(?::\d{2})?)\s+[-–—]?\s*(.+?)\s*$/);if(m)arr.push({start:parseTime(m[1]),title:clean(m[2])});}
    // A description is only trusted when matched against the actual player geometry.
    if(dom&&activeTitle)add(arr,source,'DESCRIPTION_CHAPTERS');
  }
  function collectHeat(markers,source){
    if(markers.length>1000||markers.some(x=>{
      const h=x?.heatMarkerRenderer||x;
      return [h?.timeRangeStartMillis,h?.markerDurationMillis,h?.heatMarkerIntensityScoreNormalized].some(n=>
        typeof n!=='number'&&(typeof n!=='string'||!n.trim()));
    }))return;
    const arr=(markers||[]).map(x=>{const h=x?.heatMarkerRenderer||x;return {start:Number(h?.timeRangeStartMillis)/1000,end:(Number(h?.timeRangeStartMillis)+Number(h?.markerDurationMillis))/1000,value:Number(h?.heatMarkerIntensityScoreNormalized)};});
    if(arr.length<2||arr.length>1000||!arr.every((h,i)=>Number.isFinite(h.start)&&Number.isFinite(h.end)&&Number.isFinite(h.value)&&h.start>=0&&h.start<h.end&&h.value>=0&&h.value<=1&&(!i||h.start>=arr[i-1].start)))return;
    if(!arr.some(h=>h.value>0)||arr.some((h,i)=>i&&Math.abs(h.start-arr[i-1].end)>.1))return;
    if(arr[0].start>v.duration*.03||Math.abs(arr.at(-1).end-v.duration)>v.duration*.04)return;
    heatCandidates.push({source,points:arr.map(h=>({x:Math.min(1,(h.start+h.end)/2/v.duration),y:h.value}))});
  }
  function collectPanel(root,name){
    for(const entry of root?.engagementPanels||[]){const panel=entry?.engagementPanelSectionListRenderer;const key=panel?.panelIdentifier==='engagement-panel-macro-markers-description-chapters'?'DESCRIPTION_CHAPTERS':panel?.panelIdentifier==='engagement-panel-macro-markers-auto-chapters'?'AUTO_CHAPTERS':null;if(!key)continue;const items=panel.content?.macroMarkersListRenderer?.contents;panelItems(items,`${name}:panel:${key}`,key);}
  }

  function collect(root,name,verified=true){
    if(!root||typeof root!=='object')return;
    if(!shorts)collectPanel(root,name);
    const overlay=root.playerOverlays?.playerOverlayRenderer;
    const decorated=overlay?.decoratedPlayerBarRenderer?.decoratedPlayerBarRenderer||overlay?.decoratedPlayerBarRenderer;
    const bar=decorated?.playerBar;
    const direct=shorts?[]:norm(bar?.chapteredPlayerBarRenderer?.chapters);if(direct.length)candidates.push({chapters:direct,source:`${name}:chapteredPlayerBarRenderer`,key:'DESCRIPTION_CHAPTERS'});
    for(const renderer of [bar?.multiMarkersPlayerBarRenderer,bar?.chapterMarkersRenderer,bar?.chapteredPlayerBarRenderer]){
      for(const marker of Array.isArray(renderer?.markersMap)?renderer.markersMap:[]){
        if(verified&&['HEATSEEKER','HEATMAP'].includes(marker?.key)&&Array.isArray(marker?.value?.heatmap?.heatmapRenderer?.heatMarkers))collectHeat(marker.value.heatmap.heatmapRenderer.heatMarkers,`${name}:heatmap`);
        if(shorts||!['DESCRIPTION_CHAPTERS','AUTO_CHAPTERS'].includes(marker?.key))continue;
        const entries=marker.value?.chapters;
        if(verified&&Array.isArray(entries)&&entries.length>=2&&entries.length<=1000){
          const starts=entries.map(e=>Number(e?.chapterRenderer?.timeRangeStartMillis??NaN)/1000);
          if(starts.every((t,i)=>Number.isFinite(t)&&t<v.duration&&(i?t>starts[i-1]:t===0)))
            boundarySets.push(starts);
        }
        const chapters=norm(entries);if(chapters.length)candidates.push({chapters,source:`${name}:${marker.key}`,key:marker.key});
      }
    }
  }
  try{
    const wd=flexy?.data;
    for(const response of [wd?.response,wd?.watchNextResponse]){
      const rid=response?.currentVideoEndpoint?.watchEndpoint?.videoId;
      const wid=wd?.playerResponse?.videoDetails?.videoId;
      if((rid||wid||flexID)===id&&(!rid||rid===id)&&(!wid||wid===id))collect(response,'watch-data',!!(rid||wid));
    }
    // Current watch flexy Polymer data may live on the element itself or in __data.
    for(const [r,name] of [[flexy?.response,'watch-element'],[flexy?.__data?.response,'watch-polymer'],[wd?.response?.response,'watch-nested'],[flexy?.__data?.data?.response,'watch-polymer-data']]){
      const rid=r?.currentVideoEndpoint?.watchEndpoint?.videoId;if(r&&flexID===id&&(!rid||rid===id))collect(r,name,rid===id);
    }
    let next;try{next=p.getWatchNextResponse?.();}catch(e){diag.nextError=String(e);}
    if(next?.currentVideoEndpoint?.watchEndpoint?.videoId===id)collect(next,'player-next');
    const pr=p.getPlayerResponse?.();
    if(pr?.videoDetails?.videoId===id){collect(pr,'player-response');collectDescription(pr.videoDetails.shortDescription,'player-description');}
    if(wd?.playerResponse?.videoDetails?.videoId===id)collectDescription(wd.playerResponse.videoDetails.shortDescription,'watch-description');
    const initial=window.ytInitialData;
    const iid=initial?.currentVideoEndpoint?.watchEndpoint?.videoId;
    const ipid=window.ytInitialPlayerResponse?.videoDetails?.videoId;
    // On SPA navigation, never pair initial data with a conflicting ID.
    if((iid||ipid)===id&&(!iid||iid===id)&&(!ipid||ipid===id))collect(initial,'initial-data');
    if(ipid===id)collectDescription(window.ytInitialPlayerResponse.videoDetails.shortDescription,'initial-description');
    if(flexID===id&&dom&&activeTitle){
      const desc=flexy.querySelector?.('ytd-watch-metadata #description-inline-expander #description-text, ytd-watch-metadata #description-inline-expander yt-attributed-string#content');
      if(desc){collectDescription(desc.innerText,'description-dom');collectDescription(desc.textContent,'description-dom-full');}
      const md=flexy.querySelector?.('ytd-watch-metadata');
      for(const data of [md?.data,md?.__data?.data]){
        for(const value of [data?.attributedDescription,data?.description,data?.description?.attributedDescription])collectDescription(text(value),'watch-metadata-description');
      }
    }
    // Only the two real chapter panels, never key moments or transcript panels.
    if(flexID===id&&dom&&activeTitle){for(const [suffix,key] of [['description','DESCRIPTION_CHAPTERS'],['auto','AUTO_CHAPTERS']]){
      const panel=flexy.querySelector?.(`ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-macro-markers-${suffix}-chapters"]`);
      const items=[...(panel?.querySelectorAll?.('ytd-macro-markers-list-item-renderer')||[])];
      const arr=items.map(e=>{const m=e.data||e.__data?.data;const ep=m?.onTap?.watchEndpoint;return {start:ep?.videoId&&ep.videoId!==id?NaN:ep?.startTimeSeconds!=null?Number(ep.startTimeSeconds):parseTime(e.querySelector?.('#time')?.textContent||text(m?.timeDescription)),title:clean(e.querySelector?.('#title')?.textContent||text(m?.title))};});
      add(arr,`chapter-panel-dom:${key}`,key);
    }}
  }catch(e){diag.scanError=String(e);}
  // A visible active label may update slightly before/after currentTime at a boundary.
  const titleMatches=(arr)=>!activeTitle||[-2,0,2].some(delta=>clean(arr[indexAt(arr,Math.max(0,v.currentTime+delta))]?.title)===activeTitle);
  const geometryMatches=(arr)=>!dom||(arr.length===dom.fractions.length&&arr.every((x,i)=>Math.abs(x.start/v.duration-dom.fractions[i])<=Math.max(.008,4/dom.span)));
  candidates.sort((a,b)=>(a.source.startsWith('watch-data')?0:2)+(a.key==='DESCRIPTION_CHAPTERS'?0:1)-((b.source.startsWith('watch-data')?0:2)+(b.key==='DESCRIPTION_CHAPTERS'?0:1)));
  let chosen=null;
  const previous=window.__touchBarVerifiedChapters;
  const signature=arr=>JSON.stringify(arr.map(c=>[c.start,c.title]));
  for(const c of candidates){
    const geometryOK=geometryMatches(c.chapters),titleOK=titleMatches(c.chapters);
    if(detailed)diag.candidates.push({source:c.source,count:c.chapters.length,starts:c.chapters.map(x=>x.start),titles:c.chapters.map(x=>x.title),geometryOK,titleOK});
    if(!chosen&&geometryOK&&(titleOK||(previous?.id===id&&previous.signature===signature(c.chapters))))chosen=c;
    if(chosen&&!detailed)break;
  }
  // A hidden/rebuilding controls DOM may temporarily expose no chapter data.
  // Keep previously validated metadata for the same video only when there is
  // no conflicting geometry or competing current metadata.
  // A conflicting candidate is not automatically better than a previously
  // verified set. Preserve it briefly only when current geometry agrees or
  // there is no geometry and the current label does not contradict it.
  const previousAge=Date.now()-(previous?.verifiedAt??-Infinity);
  if(!shorts&&!chosen&&previous?.id===id&&sameDuration(previous.duration)&&valid(previous.chapters)&&geometryMatches(previous.chapters)&&(!candidates.length||(previousAge>=0&&previousAge<15000&&(dom||titleMatches(previous.chapters))))){
    chosen={chapters:previous.chapters,source:previous.source,key:previous.key,retained:true};
  }
  if(chosen&&!chosen.retained)window.__touchBarVerifiedChapters={id,duration:v.duration,signature:signature(chosen.chapters),chapters:chosen.chapters,source:chosen.source,key:chosen.key,verifiedAt:Date.now()};
  let chapters=chosen?.chapters||[],source=chosen?.source||'none',approximate=false;
  // If no trustworthy metadata matches, reproduce the visible geometry without inventing titles.
  // All unknown titles remain blank. Never import unrelated key moments or description timestamps.
  if(!chosen&&dom&&dom.fractions.length>=2){
    approximate=true;source='player-dom-approximate';chapters=dom.fractions.map(f=>({start:f*v.duration,title:''}));
    const i=indexAt(chapters,v.currentTime);if(activeTitle)chapters[i].title=activeTitle;
  }
  // Learn only the active label observed from this exact video and chapter geometry.
  // This also preserves names already seen while metadata/panels are unavailable.
  if(chapters.length){
    const key=id+'|'+v.duration.toFixed(1)+'|'+chapters.length;
    let cache=window.__touchBarChapterLabels;
    if(!cache||cache.key!==key||!chapters.every((c,i)=>Math.abs(c.start-cache.starts[i])<=Math.max(1,v.duration*.004)))cache=window.__touchBarChapterLabels={key,starts:chapters.map(c=>c.start),titles:{}};
    const i=indexAt(chapters,v.currentTime);diag.activeIndex=i;
    if(approximate){
      // Avoid associating a transitioning UI label with the wrong segment.
      const next=chapters[i+1]?.start??v.duration;
      if(activeTitle&&(i===0||v.currentTime-chapters[i].start>2)&&next-v.currentTime>2)cache.titles[i]=activeTitle;
      chapters=chapters.map((c,j)=>({...c,title:cache.titles[j]||''}));
    }else chapters.forEach((c,j)=>{cache.titles[j]=c.title;});
  }
  // Heat boundaries do not require labels. Never guess equal widths for missing nodes.
  const duration=heatSession.duration;
  const boundaries=chapters.map(c=>c.start);
  if(!boundaries.length&&!dom&&boundarySets.length&&boundarySets.every(a=>JSON.stringify(a)===JSON.stringify(boundarySets[0])))
    boundaries.push(...boundarySets[0]);
  // A watch-page transition may publish the chart before chapter labels or
  // metadata. Accept ordered, non-overlapping rectangles spanning the player.
  const chapterNodes=[...(p.querySelectorAll?.('.ytp-heat-map-chapter')||[])];
  if(!boundaries.length&&!dom&&!boundarySets.length&&chapterNodes.length>1){
    const axis=p.querySelector?.('.ytp-progress-bar')?.getBoundingClientRect?.();
    const boxes=chapterNodes.map(n=>n.getBoundingClientRect?.());
    if(axis?.width>=100&&boxes.every((r,i)=>r&&Number.isFinite(r.left)&&Number.isFinite(r.right)&&
       r.right>r.left&&(i?r.left>=boxes[i-1].right-1&&r.left-boxes[i-1].right<=12:Math.abs(r.left-axis.left)<=2))&&
       Math.abs(boxes.at(-1).right-axis.left-axis.width)<=2){
      const total=boxes.reduce((sum,r)=>sum+r.right-r.left,0);
      let offset=0;
      for(const r of boxes){boundaries.push(duration*offset/total);offset+=r.right-r.left;}
      diag.heatBoundarySource='heat-rects';
    }
  }
  const starts=boundaries.map(t=>t/duration).concat(1);
  const cache=window.__touchBarHeatCache;
  const compatible=entry=>{
    if(!entry?.heat?.image)return false;
    let identity;
    try{identity=JSON.parse(entry.identity);}catch{return false;}
    if(identity?.[0]!==id||!sameDuration(identity[1]))return false;
    const g=entry.heat.geometry;
    if(g.mode!=='chapter-local')return true;
    if(!boundaries.length&&!dom&&!boundarySets.length&&!candidates.length)return true;
    return g.starts.length===starts.length&&starts.every((t,i)=>Math.abs(t-g.starts[i])*duration<=.02);
  };
  function reject(reason){diag.heatReason=reason;return null;}
  function stale(paths){
    if(heatSession.stalePaths===paths)return true;
    // Keep the guard until a complete replacement is accepted.
    return false;
  }
  // Reject empty placeholders and tiny artifacts, not real sparse peaks.
  function hasInk(ctx,canvas){
    const {width,height}=canvas;
    const pixels=ctx.getImageData(0,0,width,height).data;
    let columns=0;
    for(let x=0;x<width;x++)for(let y=0;y<height;y++){
      if(pixels[(y*width+x)*4+3]>0){columns++;break;}
    }
    diag.heatColumns=columns;
    return columns>=Math.max(4,width*.01);
  }
  function svgHeat(){
    const paths=[...(p.querySelectorAll?.('svg.ytp-heat-map-svg path.ytp-modern-heat-map, svg.ytp-heat-map-svg path.ytp-heat-map-path')||[])];
    const groups=new Map();
    for(const path of paths){const d=path.getAttribute('d')?.trim(),svg=path.ownerSVGElement;if(!d||!svg)continue;if(!groups.has(svg))groups.set(svg,[]);groups.get(svg).push({path,d});}
    // Modern YouTube: each chapter has its OWN 0..1000 SVG, including a populated
    // modern path and an empty legacy path. Compose every chapter in timeline order.
    if(chapterNodes.length>1){
      try{
        const segments=chapterNodes.map(node=>{
          const svg=node.querySelector?.('svg.ytp-heat-map-svg');
          const path=svg?.querySelector?.('path.ytp-modern-heat-map[d]:not([d=""])')||svg?.querySelector?.('path.ytp-heat-map-path[d]:not([d=""])');
          const vb=svg?.viewBox?.baseVal,d=path?.getAttribute('d')?.trim();
          if(!d||!vb||![vb.x,vb.y,vb.width,vb.height].every(Number.isFinite)||vb.width<=0||vb.height<=0)return null;
          // Dump shows no local transform on these paths. Never silently ignore a future transform.
          if(path.getAttribute('transform')||path.parentElement!==svg&&path.parentElement?.closest?.('[transform]'))return null;
          return {d,box:[vb.x,vb.y,vb.width,vb.height]};
        });
        const pathsKey=JSON.stringify(segments);
        if(stale(pathsKey))return reject('previous-video-paths');
        const identity=JSON.stringify([id,duration,segments]);
        const cached=window.__touchBarHeatCache;
        // Bind each independent path to the same chapter boundaries as the native timeline.
        // Exact time metadata is preferred; gap-corrected DOM is an approximate fallback.
        const validCount=segments.filter(Boolean).length;
        const partial=validCount<segments.length;
        if(partial)diag.heatReason='incomplete-segments';
        if(validCount&&boundaries.length===segments.length){
          if(partial&&compatible(cache)&&cache.heat.source==='player-svg-raster')return null;
          const key=JSON.stringify([identity,starts]);
          if(cached?.key===key){cached.verifiedAt=heatNow;return cached.heat;}
          const canvas=document.createElement('canvas');canvas.width=2400;canvas.height=100;
          const ctx=canvas.getContext('2d');if(!ctx)return null;
          ctx.fillStyle='#858585';
          for(let i=0;i<segments.length;i++){
            if(!segments[i])continue;
            const {d,box:[bx,by,bw,bh]}=segments[i];
            const left=starts[i]*canvas.width,width=(starts[i+1]-starts[i])*canvas.width;
            if(!(width>0))return null;
            ctx.save();ctx.beginPath();ctx.rect(left,0,width,canvas.height);ctx.clip();
            ctx.transform(width/bw,0,0,canvas.height/bh,left-bx*width/bw,-by*canvas.height/bh);
            ctx.fill(new Path2D(d),'nonzero');ctx.restore();
          }
          // Validate aggregate alpha coverage just as for the full-video SVG.
          if(!hasInk(ctx,canvas))return reject('empty-raster');
          const png=canvas.toDataURL('image/png');if(png.length<=22||!png.startsWith('data:image/png;base64,'))return null;
          const heat={source:partial?'player-svg-partial':'player-svg-raster',image:png.slice(22),count:validCount,geometry:{mode:'chapter-local',count:segments.length,starts,approximate}};
          if(heat.source==='player-svg-raster')heatSession.stalePaths=null;
          window.__touchBarHeatCache={key,identity,heat,paths:pathsKey,verifiedAt:heatNow};return heat;
        }
        diag.heatCalibration={mode:'chapter-local',segments:segments.length,valid:segments.filter(Boolean).length,chapters:chapters.length};
        return reject(validCount?'boundary-count':'empty-segments');
      }catch(e){diag.heatError=String(e);return null;}
    }
    if(groups.size>1)return reject('multiple-graphs');
    if(!groups.size)return reject('missing-path');
    if(chapterNodes.length===1&&boundaries.length>1)return reject('incomplete-chapter-list');
    for(const [svg,all] of groups){
      try{
        const vb=svg.viewBox?.baseVal;if(!vb||vb.width<=0||vb.height<=0)continue;
        const modern=all.filter(o=>o.path.classList?.contains('ytp-modern-heat-map'));
        const selected=modern.length?modern:all;
        // Use the rendered player coordinate system, not just the SVG viewBox.
        // CSS transforms, preserveAspectRatio and viewport offsets are included in screen CTM.
        const rect=svg.getBoundingClientRect?.();
        const progress=p.querySelector?.('.ytp-progress-bar')?.getBoundingClientRect?.();
        const validRect=r=>r&&[r.left,r.top,r.width,r.height].every(Number.isFinite)&&r.width>0&&r.height>0;
        const axis=validRect(progress)?{left:progress.left,width:progress.width}:dom?{left:dom.left,width:dom.span}:null;
        const screen=validRect(rect)&&axis&&selected.every(o=>{const m=o.path.getScreenCTM?.();return m&&[m.a,m.b,m.c,m.d,m.e,m.f].every(Number.isFinite)&&Math.abs(m.a*m.d-m.b*m.c)>1e-12;});
        const pathsKey=JSON.stringify(selected.map(o=>o.d));
        if(stale(pathsKey))return reject('previous-video-paths');
        const identity=JSON.stringify([id,duration,selected.map(o=>o.d)]);
        const cached=window.__touchBarHeatCache;
        if(!screen){
          diag.heatCalibration={svgRect:!!validRect(rect),axis:!!axis,ctm:!!selected.every(o=>o.path.getScreenCTM?.())};
          diag.heatReason='hidden-or-unscaled';
          continue;
        }
        const root=svg.getCTM?.();
        const shapes=selected.map(({path,d})=>{
          const local=path.getCTM?.();
          const m=screen?path.getScreenCTM():root&&local?root.inverse().multiply(local):null;
          if(!m&&(path.hasAttribute?.('transform')||path.parentElement!==svg&&path.parentElement?.closest?.('[transform]')))throw Error('heatmap transform unavailable');
          return {d,m:m?[m.a,m.b,m.c,m.d,m.e,m.f]:[1,0,0,1,0,0],rule:path.getAttribute('fill-rule')==='evenodd'?'evenodd':'nonzero'};
        });
        const geometry={mode:'screen-ctm',left:axis.left,top:rect.top,width:axis.width,height:rect.height,svgLeft:rect.left,svgWidth:rect.width};
        // If the overlay is temporarily hidden, retain the last screen-calibrated raster for this video.
        // Absolute screen translation is immaterial to the calibrated raster.
        // Express path matrices and clipping in normalized progress coordinates.
        const sx=1200/geometry.width,sy=100/geometry.height;
        const round=n=>Math.round(n*1e8)/1e8;
        const normalized=shapes.map(o=>({d:o.d,rule:o.rule,m:[o.m[0]*sx,o.m[1]*sy,o.m[2]*sx,o.m[3]*sy,(o.m[4]-geometry.left)*sx,(o.m[5]-geometry.top)*sy].map(round)}));
        const key=JSON.stringify([identity,round((rect.left-geometry.left)*sx),round(rect.width*sx),normalized]);
        if(cached?.key===key){cached.verifiedAt=heatNow;return cached.heat;}
        const canvas=document.createElement('canvas');canvas.width=1200;canvas.height=100;
        const ctx=canvas.getContext('2d',{willReadFrequently:true});if(!ctx)continue;
        ctx.setTransform(sx,0,0,sy,-geometry.left*sx,-geometry.top*sy);
        // Clip to the actual SVG viewport when it is narrower than the progress axis.
        if(screen){ctx.beginPath();ctx.rect(rect.left,rect.top,rect.width,rect.height);ctx.clip();}
        ctx.fillStyle='#858585';
        for(const shape of shapes){ctx.save();ctx.transform(...shape.m);ctx.fill(new Path2D(shape.d),shape.rule);ctx.restore();}
        if(!hasInk(ctx,canvas))return reject('empty-raster');
        const png=canvas.toDataURL('image/png');if(png.length<=22||!png.startsWith('data:image/png;base64,'))continue;
        const heat={source:'player-svg-raster',image:png.slice(22),count:shapes.length,geometry};
        heatSession.stalePaths=null;
        window.__touchBarHeatCache={key,identity,heat,paths:pathsKey,verifiedAt:heatNow};return heat;
      }catch(e){diag.heatError=String(e);}
    }
    return null;
  }
  // Use only verified, contiguous server samples. Replace the estimate as soon
  // as the player exposes its calibrated curve. Cache the image, not a canvas.
  function markerHeat(){
    const points=heatCandidates[0]?.points;
    if(!points)return null;
    const key=JSON.stringify([id,duration,points]);
    if(cache?.key===key)return cache.heat;
    try{
      const canvas=document.createElement('canvas');
      canvas.width=1200;canvas.height=100;
      const ctx=canvas.getContext('2d');
      if(!ctx)return null;
      ctx.fillStyle='#858585';ctx.beginPath();ctx.moveTo(0,100);
      ctx.lineTo(0,100*(1-points[0].y));
      for(const point of points)ctx.lineTo(1200*point.x,100*(1-point.y));
      ctx.lineTo(1200,100*(1-points.at(-1).y));ctx.lineTo(1200,100);ctx.closePath();ctx.fill();
      const png=canvas.toDataURL('image/png');
      if(!png.startsWith('data:image/png;base64,')||png.length<=22)return null;
      const heat={source:'server-markers',image:png.slice(22),count:points.length,geometry:{mode:'time'}};
      window.__touchBarHeatCache={key,identity:JSON.stringify([id,duration]),heat};
      return heat;
    }catch(e){diag.markerError=String(e);return null;}
  }
  let heat=svgHeat();
  window.__chapterBarHeatCheckedAt=heatNow;
  if(!heat){
    diag.heatReason??=diag.heatError?'render-error':'unusable-geometry';
    if(compatible(cache)&&cache.heat.source!=='server-markers'){
      heat=cache.heat;diag.heatRetained=true;
    }else heat=markerHeat()||(compatible(cache)?cache.heat:null);
  }
  heatSession.misses=heat?.source==='player-svg-raster'?0:Math.min(4,(heatSession.misses||0)+1);
  heatSession.retryMs=[2000,250,500,1000,2000][heatSession.misses];
  heat=heat||{source:'none',image:'',count:0};
  if(detailed){
    diag.heatGeometry=heat.geometry||null;diag.heatSource=heat.source;diag.heatCount=heat.count;
    diag.heatMetadataCandidates=heatCandidates.length;diag.namedCount=chapters.filter(c=>c.title).length;
  }
  // A token identifies one cached raster, not just a video or its geometry.
  // Native code acknowledges only successfully decoded images. A new tab,
  // cache loss, raster change or native reset therefore sends the full image.
  if(heat.image&&!heat.token)heat.token=window.crypto?.randomUUID?.()||Date.now().toString(36)+'-'+Math.random().toString(36).slice(2)+'-'+Math.random().toString(36).slice(2);
  const heatToken=heat.image?heat.token:'';
  const metadataSignature=JSON.stringify([id,v.duration,chapters,source,approximate]);
  const previousMetadata=window.__chapterBarMetadataV4;
  const metadataToken=previousMetadata?.signature===metadataSignature?previousMetadata.token:(window.crypto?.randomUUID?.()||Date.now().toString(36)+"-"+Math.random().toString(36).slice(2)+"-"+Math.random().toString(36).slice(2));
  window.__chapterBarMetadataV4={signature:metadataSignature,token:metadataToken};
  const diagnostics=detailed?diag:{activeIndex:diag.activeIndex,activeTitle:diag.activeTitle};
  const result={active:true,id,...live,chapters,source,approximate,metadataToken,heatImage:heat.image,heatToken,heatSource:heat.source,diagnostics};
  window.__chapterBarStateSnapshot=result;
  const omitHeat=heatToken&&knownHeatToken===heatToken;
  const omitChapters=resident&&metadataToken&&knownMetadataToken===metadataToken;
  if(!resident&&!omitHeat)return reply(result);
  // Keep the complete snapshot available after a native cache loss.
  const copy={...result};
  if(omitHeat)delete copy.heatImage;
  if(omitChapters)delete copy.chapters;
  return reply(copy);
})(/*CHAPTERBAR_HEAT_TOKEN*/ "", /*CHAPTERBAR_FAST*/ false, /*CHAPTERBAR_METADATA_TOKEN*/ "")
