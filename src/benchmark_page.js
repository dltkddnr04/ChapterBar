// Lab-only resident endpoint. All four methods execute the same command and
// state reader; only transport and packing differ. Do not install in production.
((command, reader, token, id, nonce, known) => {
  const video=document.querySelector('video.html5-main-video');
  const player=document.querySelector('#movie_player');
  const valid=()=>location.hostname==='www.youtube.com'&&location.pathname==='/watch'&&new URL(location.href).searchParams.get('v')===id&&window.__chapterBarDocumentToken===token&&document.visibilityState==='visible'&&document.hasFocus()&&!document.fullscreenElement&&!document.webkitFullscreenElement&&!document.webkitIsFullScreen&&!video?.webkitDisplayingFullscreen&&document.querySelector('video.html5-main-video')===video&&document.querySelector('#movie_player')===player&&!!video&&!!player&&!player.classList.contains('ad-showing')&&!window.__chapterBarBrowserScrubV1?.active;
  if(!valid()||!video.paused||!Number.isFinite(video.duration)||video.duration<10)return JSON.stringify({ok:false,error:'Use a paused, loaded YouTube video (>=10s) in a normal Safari window'});
  if(window.__cbTransportBench?.cleanup)window.__cbTransportBench.cleanup();
  const original=video.currentTime;
  let gesture=null,cleaned=false;
  const restore=()=>{
    if(cleaned)return;cleaned=true;
    if(gesture)command('scrubCancel',id,0,gesture);
    if(valid()){video.pause();if(typeof player.seekTo==='function')player.seekTo(original,true);else video.currentTime=original;}
    window.removeEventListener('pagehide',restore);window.removeEventListener('blur',restore);
  };
  const endpoint={nonce,cleanup:restore,run(op,t,g){
    if(!valid()||cleaned)return JSON.stringify({ok:false,error:'document changed, user interacted, or focus lost'});
    const out={ok:true},start=performance.now();
    try{
      if(op==='command'||op==='combined'){
        gesture=g;
        out.result=command('scrubPreview',id,t,g);
        if(out.result!=='ok')out.ok=false;
      }
      if(op==='state'||op==='combined'){
        const s=JSON.parse(reader(known,true));
        if(!s.active||s.id!==id)throw Error('invalid state');
        out.state=s;
      }
      if(op==='end'){if(gesture)command('scrubCancel',id,0,gesture);gesture=null;video.pause();if(typeof player.seekTo==='function')player.seekTo(original,true);else video.currentTime=original;}
      if(op==='finish')restore();
      if(op==='probe')out.probe=nonce;
    }catch(e){out.ok=false;out.error=String(e);}
    out.jsMs=performance.now()-start;
    return JSON.stringify(out);
  }};
  window.__cbTransportBench=endpoint;
  window.addEventListener('pagehide',restore);window.addEventListener('blur',restore);
  return JSON.stringify({ok:true,duration:video.duration,position:original});
})
