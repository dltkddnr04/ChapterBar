(() => {
  if (location.hostname !== 'www.youtube.com' || location.pathname !== '/watch') return JSON.stringify({active:false});
  const v = document.querySelector('video.html5-main-video');
  const p = document.querySelector('#movie_player');
  if (!v || !p || p.classList.contains('ad-showing') || !Number.isFinite(v.duration) || v.duration <= 0) return JSON.stringify({active:false});
  const id = new URL(location.href).searchParams.get('v');
  if (!id) return JSON.stringify({active:false});
  const flexy=document.querySelector('ytd-watch-flexy');
  if(flexy?.getAttribute('video-id') && flexy.getAttribute('video-id')!==id)return JSON.stringify({active:false});
  const parseTime = s => { const a = String(s).trim().split(':'); return a.length >= 2 && a.length <= 3 && a.every(x=>/^\d+$/.test(x)) ? a.reduce((n,x)=>n*60+Number(x),0) : NaN; };
  const normalize = arr => {
    const map = new Map();
    for(const x of arr) if(Number.isFinite(x.start) && x.start>=0 && x.start<v.duration && x.title && !map.has(x.start)) map.set(x.start,{start:x.start,title:String(x.title).trim().slice(0,160)});
    const out = [...map.values()].sort((a,b)=>a.start-b.start);
    return out.length >= 2 && out[0].start === 0 ? out : [];
  };
  let chapters=[]; let source='none';
  try {
    const playerResponse=window.ytInitialPlayerResponse;
    const r=window.ytInitialData;
    const currentFlexy=document.querySelector('ytd-watch-flexy');
    if (playerResponse?.videoDetails?.videoId===id && (!currentFlexy || currentFlexy.getAttribute('video-id')===id)) {
      const maps=r?.playerOverlays?.playerOverlayRenderer?.decoratedPlayerBarRenderer?.decoratedPlayerBarRenderer?.playerBar?.multiMarkersPlayerBarRenderer?.markersMap || [];
      for (const m of maps) { const c=normalize((m.value?.chapters||[]).map(x=>({start:Number(x.chapterRenderer?.timeRangeStartMillis)/1000,title:x.chapterRenderer?.title?.simpleText || x.chapterRenderer?.title?.runs?.map(y=>y.text).join('')}))); if(c.length){chapters=c; source='player-response';break;} }
    }
  } catch(e) {}
  if (!chapters.length) {
    const els = [...document.querySelectorAll('ytd-macro-markers-list-item-renderer')];
    const c=normalize(els.map(e=>({start:parseTime(e.querySelector('#time')?.textContent),title:e.querySelector('#title')?.textContent})));
    if(c.length){chapters=c;source='chapter-panel';}
  }
  if (!chapters.length) {
    const desc=document.querySelector('ytd-watch-metadata #description-inline-expander, ytd-watch-metadata #description');
    const out=[];
    for (const a of desc?.querySelectorAll('a[href]')||[]) {
      const start=parseTime(a.textContent); if(!Number.isFinite(start))continue;
      let title=''; for(let n=a.nextSibling;n;n=n.nextSibling){if(n.nodeName==='BR')break;title+=n.textContent||'';if(title.includes('\n'))break;}
      title=title.split('\n')[0].trim().replace(/^[-–—: ]+/,'');out.push({start,title});
    }
    const c=normalize(out);if(c.length){chapters=c;source='description';}
  }
  return JSON.stringify({active:true,id,time:v.currentTime,duration:v.duration,paused:v.paused,rate:v.playbackRate,chapters,source});
})()
