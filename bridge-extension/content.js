// Isolated world relay. No endpoint credentials ever enter the webpage.
let port=null;
function connect(){
  port=browser.runtime.connect({name:'chapterbar-page'});
  port.onMessage.addListener(m=>window.postMessage({chapterbar:'toPage',message:m},location.origin));
  port.onDisconnect.addListener(()=>{port=null;setTimeout(connect,500);});
  window.postMessage({chapterbar:'toPage',message:{type:'refresh'}},location.origin);
}
window.addEventListener('message',e=>{
  if(e.source!==window||e.origin!==location.origin||e.data?.chapterbar!=='toExtension'||!port)return;
  const m=e.data.message;
  if(m&&['snapshot','state','inactive','ack','pong'].includes(m.type))port.postMessage(m);
});
connect();
