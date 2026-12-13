let installed=null;
function clear(){if(installed){installed.remove();installed=null;}}
browser.runtime.onMessage.addListener((msg)=>{
  if(msg.op==='clear'){clear();return Promise.resolve({message:'테스트 트랙 제거됨'});}
  if(msg.op!=='run')return;
  clear();const v=document.querySelector('video.html5-main-video');
  if(!v||!Number.isFinite(v.duration)||v.duration<6)return Promise.resolve({message:'재생 가능한 영상이 없습니다.'});
  const el=document.createElement('track');el.kind='chapters';el.label='Touch Bar Probe';el.srclang='en';v.append(el);installed=el;
  el.track.mode='hidden';
  for(let i=0;i<3;i++)el.track.addCue(new VTTCue(v.duration*i/3,v.duration*(i+1)/3,`Probe ${i+1}`));
  return Promise.resolve({message:`${el.track.cues?.length||0}개 테스트 챕터. 팝업을 닫고 영상에 포커스를 준 뒤 순정 Touch Bar를 확인하세요.`});
});
document.addEventListener('yt-navigate-start',clear);
