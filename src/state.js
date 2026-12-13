(() => {
  if (location.hostname !== 'www.youtube.com' || location.pathname !== '/watch') return JSON.stringify({active:false});
  const v=document.querySelector('video.html5-main-video'), p=document.querySelector('#movie_player');
  if(!v||!p||p.classList.contains('ad-showing')||!Number.isFinite(v.duration)||v.duration<=0)return JSON.stringify({active:false});
  const id=new URL(location.href).searchParams.get('v'); if(!id)return JSON.stringify({active:false});
  const flexy=document.querySelector('ytd-watch-flexy');
  const flexID=flexy?.getAttribute('video-id'); if(flexID&&flexID!==id)return JSON.stringify({active:false});
  const playerID=p.getVideoData?.()?.video_id; if(playerID&&playerID!==id)return JSON.stringify({active:false});
  const text=o=>typeof o==='string'?o:o?.simpleText||o?.runs?.map(x=>x.text).join('')||o?.content||'';
  const clean=s=>String(s??'').trim().replace(/\s+/g,' ');
  const norm=arr=>{if(!Array.isArray(arr)||arr.length<2)return [];const out=arr.map(x=>({start:Number(x?.chapterRenderer?.timeRangeStartMillis??NaN)/1000,title:clean(text(x?.chapterRenderer?.title))}));return out.every((x,i)=>Number.isFinite(x.start)&&x.start>=0&&x.start<v.duration&&x.title&&(i===0?x.start===0:x.start>out[i-1].start))?out:[];};
  const diag={playerID:playerID||null,flexID:flexID||null,candidates:[],dom:null,activeTitle:null,activeIndex:null};
  const titleEl=p.querySelector?.('.ytp-chapter-title-content');
  const activeTitle=clean(titleEl?.textContent);diag.activeTitle=activeTitle||null;
  // Read only actual player's chapter containers, not panels, recommendations or transcripts.
  // Geometry is an approximate cross-check; native metadata supplies exact timestamps.
  let dom=null;
  try {
    const containers=[...(p.querySelectorAll?.('.ytp-chapters-container')||[])];
    for(const container of containers){
      const es=[...(container.querySelectorAll?.('.ytp-chapter-hover-container')||[])];
      if(es.length<1)continue;
      const r=es.map(e=>e.getBoundingClientRect());
      if(r.some(x=>!Number.isFinite(x.left)||!Number.isFinite(x.right)||x.right<=x.left))continue;
      const left=r[0].left,span=r[r.length-1].right-left;
      if(span<100||r.some((x,i)=>i>0&&(x.left<r[i-1].right-1||x.left-r[i-1].right>Math.max(12,span*.03)||Math.abs(x.top-r[0].top)>4)))continue;
      const parent=container.getBoundingClientRect?.();
      if(parent?.width>0&&(span/parent.width<.85||span/parent.width>1.1))continue;
      dom={span,fractions:r.map(x=>(x.left-left)/span)};break;
    }
  }catch(e){diag.geometryError=String(e);}
  diag.dom=dom?{count:dom.fractions.length,starts:dom.fractions.map(f=>Math.round(f*v.duration*100)/100)}:null;
  const indexAt=(arr,t)=>{let i=0;while(i+1<arr.length&&arr[i+1].start<=t)i++;return i;};
  const candidates=[];
  function collect(root,name){
    if(!root||typeof root!=='object')return;
    const overlay=root.playerOverlays?.playerOverlayRenderer;
    const decorated=overlay?.decoratedPlayerBarRenderer?.decoratedPlayerBarRenderer||overlay?.decoratedPlayerBarRenderer;
    const bar=decorated?.playerBar;
    for(const renderer of [bar?.multiMarkersPlayerBarRenderer,bar?.chapterMarkersRenderer]){
      for(const marker of Array.isArray(renderer?.markersMap)?renderer.markersMap:[]){
        if(!['DESCRIPTION_CHAPTERS','AUTO_CHAPTERS'].includes(marker?.key))continue;
        const chapters=norm(marker.value?.chapters);if(chapters.length)candidates.push({chapters,source:`${name}:${marker.key}`,key:marker.key});
      }
    }
  }
  try{
    const wd=flexy?.data;
    for(const response of [wd?.response,wd?.watchNextResponse]){
      const rid=response?.currentVideoEndpoint?.watchEndpoint?.videoId;
      const wid=wd?.playerResponse?.videoDetails?.videoId;
      if((rid||wid||flexID)===id&&(!rid||rid===id)&&(!wid||wid===id))collect(response,'watch-data');
    }
    const initial=window.ytInitialData;
    const iid=initial?.currentVideoEndpoint?.watchEndpoint?.videoId;
    const ipid=window.ytInitialPlayerResponse?.videoDetails?.videoId;
    // On SPA navigation, never pair initial data with a conflicting ID.
    if((iid||ipid)===id&&(!iid||iid===id)&&(!ipid||ipid===id))collect(initial,'initial-data');
  }catch(e){diag.scanError=String(e);}
  // A visible active label may update slightly before/after currentTime at a boundary.
  const titleMatches=(arr)=>!activeTitle||[-2,0,2].some(delta=>clean(arr[indexAt(arr,Math.max(0,v.currentTime+delta))]?.title)===activeTitle);
  const geometryMatches=(arr)=>!dom||(arr.length===dom.fractions.length&&arr.every((x,i)=>Math.abs(x.start/v.duration-dom.fractions[i])<=Math.max(.008,4/dom.span)));
  candidates.sort((a,b)=>(a.source.startsWith('watch-data')?0:2)+(a.key==='DESCRIPTION_CHAPTERS'?0:1)-((b.source.startsWith('watch-data')?0:2)+(b.key==='DESCRIPTION_CHAPTERS'?0:1)));
  let chosen=null;
  for(const c of candidates){const geometryOK=geometryMatches(c.chapters),titleOK=titleMatches(c.chapters);diag.candidates.push({source:c.source,count:c.chapters.length,starts:c.chapters.map(x=>x.start),titles:c.chapters.map(x=>x.title),geometryOK,titleOK});if(!chosen&&geometryOK&&titleOK)chosen=c;}
  let chapters=chosen?.chapters||[],source=chosen?.source||'none',approximate=false;
  // If no trustworthy metadata matches, reproduce the visible geometry without inventing titles.
  // All unknown titles remain blank. Never import unrelated key moments or description timestamps.
  if(!chosen&&dom&&dom.fractions.length>=2){
    approximate=true;source='player-dom-approximate';chapters=dom.fractions.map(f=>({start:f*v.duration,title:''}));
    const i=indexAt(chapters,v.currentTime);if(activeTitle)chapters[i].title=activeTitle;
  }
  if(chapters.length)diag.activeIndex=indexAt(chapters,v.currentTime);
  return JSON.stringify({active:true,id,time:v.currentTime,duration:v.duration,paused:v.paused,rate:v.playbackRate,chapters,source,approximate,diagnostics:diag});
})()
