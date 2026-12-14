(() => {
 const v=document.querySelector('video'); if(!v||!Number.isFinite(v.duration)||v.duration<6)throw Error('먼저 영상 재생');
 document.querySelectorAll('track[data-touchbar-probe]').forEach(e=>e.remove());
 const el=document.createElement('track');el.kind='chapters';el.label='Touch Bar Probe';el.srclang='en';el.dataset.touchbarProbe='1';v.append(el);el.track.mode='hidden';
 for(let i=0;i<3;i++)el.track.addCue(new VTTCue(v.duration*i/3,v.duration*(i+1)/3,`Probe ${i+1}`));
 return {kind:el.track.kind,mode:el.track.mode,count:el.track.cues.length};
})()
