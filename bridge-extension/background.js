// Only the native messaging port may configure the loopback endpoint.
// Page/content messages can never choose an address, port, or credential.
let socket=null,config=null,native=null,reconnect=null,selected=null;
const tabs=new Set();
function closeSocket(){if(socket){socket.onclose=null;socket.close();socket=null;}selected=null;clearTimeout(reconnect);}
function connect(){
  if(!config||socket)return;
  const ws=new WebSocket('ws://127.0.0.1:'+config.port);
  socket=ws;
  ws.onopen=()=>{if(socket===ws)ws.send(JSON.stringify({type:'hello',protocol:2,token:config.token}));};
  ws.onmessage=e=>{
    if(socket!==ws)return;
    let m;try{m=JSON.parse(e.data);}catch{return;}
    if(m.type==='ready'){for(const p of tabs)p.postMessage({type:'refresh'});return;}
    if(['command','ping'].includes(m.type)&&m.documentToken===config.documentToken&&selected)selected.postMessage(m);
  };
  ws.onclose=()=>{if(socket!==ws)return;socket=null;selected=null;reconnect=setTimeout(connect,1000);};
  ws.onerror=()=>ws.close();
}
function configure(message){
  const x=message?.userInfo??message?.messageInfo??message;
  if(!x||x.protocol!==2||!Number.isInteger(x.port)||x.port<1024||x.port>65535||typeof x.token!=='string'||x.token.length<64||typeof x.documentToken!=='string')return;
  const changed=!config||x.port!==config.port||x.token!==config.token;
  const changedDocument=x.documentToken!==config?.documentToken;
  config={port:x.port,token:x.token,documentToken:x.documentToken};
  if(changed)closeSocket();
  if(changedDocument){selected=null;for(const p of tabs)p.postMessage({type:'refresh'});}
  connect();
}
function nativeConnect(){
  try{
    native=browser.runtime.connectNative('local.touchbarchapters.transportlab');
    native.onMessage.addListener(configure);
    native.onDisconnect.addListener(()=>{native=null;setTimeout(nativeConnect,1000);});
  }catch{setTimeout(nativeConnect,2000);}
}
nativeConnect();
browser.runtime.onConnect.addListener(p=>{
  if(p.name!=='chapterbar-page'||!p.sender?.url?.startsWith('https://www.youtube.com/'))return;
  tabs.add(p);
  p.onDisconnect.addListener(()=>{tabs.delete(p);if(selected===p)selected=null;});
  p.onMessage.addListener(m=>{
    if(!config||!m||m.documentToken!==config.documentToken||!['snapshot','state','inactive','ack','pong'].includes(m.type)||socket?.readyState!==WebSocket.OPEN)return;
    // Reject duplicate document owners; the native token was assigned to a
    // verified document by the existing Safari selection path.
    if(selected&&selected!==p)return;
    selected=p;
    // Drop only intermediate live updates if backpressured; snapshots,
    // release state, inactive transitions and command replies are reliable.
    if(m.type==='state'&&m.scrubbing&&socket.bufferedAmount>65536)return;
    socket.send(JSON.stringify(m));
    if(m.type==='inactive')selected=null;
  });
  p.postMessage({type:'refresh'});
});
