(() => {
  if (location.hostname !== 'www.youtube.com' || location.pathname !== '/watch') return JSON.stringify({active:false});
  const v=document.querySelector('video.html5-main-video'), p=document.querySelector('#movie_player');
  if(!v||!p||p.classList.contains('ad-showing')||!Number.isFinite(v.duration)||v.duration<=0)return JSON.stringify({active:false});
  const id=new URL(location.href).searchParams.get('v'); if(!id)return JSON.stringify({active:false});
  const flexy=document.querySelector('ytd-watch-flexy');
  const flexID=flexy?.getAttribute('video-id'); if(flexID&&flexID!==id)return JSON.stringify({active:false});
  const playerID=p.getVideoData?.()?.video_id; if(playerID&&playerID!==id)return JSON.stringify({active:false});
  const parseTime=s=>{const a=String(s??'').trim().split(':');return a.length>=2&&a.length<=3&&a.every(x=>/^\d+$/.test(x))?a.reduce((n,x)=>n*60+Number(x),0):NaN;};
  const text=o=>typeof o==='string'?o:o?.simpleText||o?.runs?.map(x=>x.text).join('')||o?.content||'';
  const normalize=arr=>{const map=new Map();for(const x of arr){const title=String(x.title??'').trim();if(Number.isFinite(x.start)&&x.start>=0&&x.start<v.duration&&title&&!map.has(x.start))map.set(x.start,{start:x.start,title:title.slice(0,160)});}const out=[...map.values()].sort((a,b)=>a.start-b.start);return out.length>=2&&out[0].start===0?out:[];};
  const fromChapter=x=>({start:Number(x?.timeRangeStartMillis??NaN)/1000,title:text(x?.title)});
  const fromMacro=x=>({start:Number(x?.onTap?.watchEndpoint?.startTimeSeconds??x?.navigationEndpoint?.watchEndpoint?.startTimeSeconds??parseTime(text(x?.timeDescription))),title:text(x?.title)});
  let chapters=[],source='none';const diagnostics={playerID:playerID||null,flexID:flexID||null,roots:[],panelItems:0,descriptionLines:0};
  function accept(items,name){const out=normalize(items);if(out.length&&!chapters.length){chapters=out;source=name;}return out.length;}
  function scan(root,name){
    if(!root||typeof root!=='object'||chapters.length)return;
    const seen=new WeakSet(), stack=[root];let count=0;const lists=[];let macro=[];
    while(stack.length&&count++<40000){const x=stack.pop();if(!x||typeof x!=='object'||seen.has(x))continue;seen.add(x);
      if(Array.isArray(x.chapters)){const c=x.chapters.filter(y=>y?.chapterRenderer).map(y=>fromChapter(y.chapterRenderer));if(c.length)lists.push(c);}
      if(x.macroMarkersListRenderer?.contents){const c=x.macroMarkersListRenderer.contents.filter(y=>y?.macroMarkersListItemRenderer).map(y=>fromMacro(y.macroMarkersListItemRenderer));if(c.length)lists.push(c);}
      // Inspect renderer data only; do not walk DOM nodes.
      for(const k of Object.keys(x)){const y=x[k];if(y&&typeof y==='object'&&!y.nodeType)stack.push(y);}
    }
    diagnostics.roots.push({name,nodes:count,candidates:lists.length});
    for(const list of lists)if(accept(list,name))break;
  }
  // SPA watch data is preferred to initial HTML data, which may refer to an earlier video.
  try{
    const wd=flexy?.data;const response=wd?.response||wd?.watchNextResponse;
    const responseID=wd?.playerResponse?.videoDetails?.videoId||response?.currentVideoEndpoint?.watchEndpoint?.videoId;
    if(responseID===id||(flexID===id&&!responseID))scan(response,'watch-data');
    const initial=window.ytInitialData;const initialID=initial?.currentVideoEndpoint?.watchEndpoint?.videoId||window.ytInitialPlayerResponse?.videoDetails?.videoId;
    if(initialID===id)scan(initial,'player-response');
  }catch(e){diagnostics.scanError=String(e);}
  if(!chapters.length){
    const els=[...document.querySelectorAll('ytd-macro-markers-list-item-renderer')];diagnostics.panelItems=els.length;
    const out=els.filter(e=>{const panel=e.closest?.('ytd-engagement-panel-section-list-renderer');const target=panel?.getAttribute('target-id');return !target||/chapter|macro-marker/i.test(target);}).map(e=>{
      const item=e.data?.macroMarkersListItemRenderer||e.data;
      const parsed=fromMacro(item);
      return {start:Number.isFinite(parsed.start)?parsed.start:parseTime(e.querySelector('#time')?.textContent??e.querySelector('#time-description')?.textContent),title:parsed.title||e.querySelector('#title')?.textContent};
    });accept(out,'chapter-panel');
  }
  if(!chapters.length){
    const desc=document.querySelector('ytd-watch-metadata #description-inline-expander, ytd-watch-metadata #description, #description-inline-expander');
    const raw=desc?.innerText||desc?.textContent||'';const lines=raw.split(/\r?\n/);diagnostics.descriptionLines=lines.length;
    const out=[];for(const l of lines){const m=l.match(/^\s*(?:\(?)(\d{1,3}:\d{2}(?::\d{2})?)(?:\)?)\s*[-–—:|]?\s+(.+?)\s*$/);if(m)out.push({start:parseTime(m[1]),title:m[2]});}
    if(!accept(out,'description-text')){const links=[];for(const a of desc?.querySelectorAll('a[href]')||[]){const start=parseTime(a.textContent);if(!Number.isFinite(start))continue;let title='';for(let n=a.nextSibling;n;n=n.nextSibling){if(n.nodeName==='BR')break;title+=n.textContent||'';if(title.includes('\n'))break;}links.push({start,title:title.split('\n')[0].trim().replace(/^[-–—: ]+/,'')});}accept(links,'description-links');}
  }
  return JSON.stringify({active:true,id,time:v.currentTime,duration:v.duration,paused:v.paused,rate:v.playbackRate,chapters,source,diagnostics});
})()
