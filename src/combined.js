// One transaction: execute exactly one command, then read authoritative state.
// A read failure after a side effect must not trigger command replay.
((command, read, args, known, fullscreen, token) => {
  let result='error', state=null;
  try {result=command(...args);} catch {}
  try {
    const s=JSON.parse(read(known,true));
    if(s.active&&s.id===args[1]&&window.__chapterBarDocumentToken===token){
      s.documentToken=token;s.fullscreenTarget=!!fullscreen;state=s;
    }
  } catch {}
  return JSON.stringify({result,state});
})
