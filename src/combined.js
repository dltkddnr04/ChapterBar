// One transaction: execute exactly one command, then read authoritative state.
// A read failure after a side effect must not trigger command replay.
((command, read, args, known, fullscreen, token, fast=true, revision=null, knownMetadata="", expectedFullscreen=null) => {
  if((expectedFullscreen!==null&&!!fullscreen!==!!expectedFullscreen)||window.__chapterBarDocumentToken!==token||(revision!==null&&window.__chapterBarPresentationV1?.value!==revision))return JSON.stringify({result:'stale',state:null});
  let result='error', state=null,evidence=null;
  window.__chapterBarCommandEvidence=null;
  try {result=command(...args);evidence=window.__chapterBarCommandEvidence||null;} catch {}
  try {
    const s=JSON.parse(read(known,fast,knownMetadata));
    if(s.active&&s.id===args[1]&&window.__chapterBarDocumentToken===token){
      s.documentToken=token;s.fullscreenTarget=!!fullscreen;state=s;
    }
  } catch {}
  return JSON.stringify({result,state,evidence});
})
