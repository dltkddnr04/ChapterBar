const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const load=file=>fs.readFileSync(require('node:path').join(__dirname,'../src/'+file+'.js'),'utf8');
const location={hostname:'www.youtube.com',pathname:'/shorts/abc',href:'https://www.youtube.com/shorts/abc'};
const media=()=>({duration:28,currentTime:2,paused:true,playbackRate:1,play(){this.paused=false},pause(){this.paused=true}});
const stale=media(),active=media();
let id='abc',ad=false;
const player={getVideoData:()=>({video_id:id}),classList:{contains:k=>ad&&k==='ad-showing'},
 querySelector:s=>s==='video.html5-main-video'?active:null,
 getPlayerResponse:()=>({videoDetails:{videoId:id,shortDescription:'0:00 Old\n0:10 Titles'}})};
const document={querySelector:s=>s==='#shorts-player'?player:s==='video.html5-main-video'?stale:s==='ytd-watch-flexy'?{getAttribute:()=> 'old'}:null};
const ctx=vm.createContext({window:{},location,document,URL});
const read=()=>JSON.parse(vm.runInContext(load('state'),ctx));
const send=vm.runInContext(load('scrub'),ctx);
const start=read();
assert.equal(start.active,true);assert.deepEqual(start.chapters,[]);assert.equal(start.heatSource,'none');
assert.equal(send('toggle','abc',0,'a'),'ok');assert.equal(active.paused,false);assert.equal(stale.paused,true);
assert.equal(send('scrubPreview','abc',10,'g'),'scrub-ui-unavailable');assert.equal(active.currentTime,2);
assert.equal(send('scrubEnd','abc',10,'g'),'ok');assert.equal(active.currentTime,10);assert.equal(stale.currentTime,2);
location.pathname='/shorts/xyz';
assert.equal(read().active,false);assert.equal(send('seek','abc',19),'stale');
id='xyz';assert.equal(read().id,'xyz');assert.equal(send('toggle','abc',0),'stale');
ad=true;assert.equal(read().active,false);assert.equal(send('toggle','xyz',0),'stale');
ad=false;id='';assert.equal(read().active,false);
id='xyz';location.pathname+='/other';assert.equal(read().active,false);
// A watch page can retain the preceding Short earlier in the document.
location.pathname='/watch';location.href='https://www.youtube.com/watch?v=abc';id='abc';
document.querySelector=q=>q==='#movie_player'?player:q==='video.html5-main-video'?stale:null;
assert.equal(read().time,10);
assert.equal(send('scrubEnd','abc',14,'watch'),'ok');
assert.equal(active.currentTime,14);assert.equal(stale.currentTime,2);
console.log('PASS: Shorts isolates preloaded players, navigation, ads, transport and seek release');
