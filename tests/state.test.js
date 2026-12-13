const vm=require('node:vm'), fs=require('node:fs'), assert=require('node:assert/strict');
const code=fs.readFileSync(require('node:path').join(__dirname,'../src/state.js'),'utf8');
const video={duration:300,currentTime:42,paused:false,playbackRate:1};
const player={classList:{contains:()=>false}};
const entries=[['0:00','Intro'],['1:15','Second'],['3:00','Third']].map(([time,title])=>({querySelector:s=>({textContent:s==='#time'?time:title})}));
function run({hostname='www.youtube.com',pathname='/watch',v=video,p=player,els=entries,data={},response={},flexy=null,desc=null}={}){
 return JSON.parse(vm.runInNewContext(code,{URL,location:{hostname,pathname,href:`https://${hostname}${pathname}?v=abc`},window:{ytInitialPlayerResponse:response,ytInitialData:data},document:{querySelector:s=>s==='video.html5-main-video'?v:s==='#movie_player'?p:s==='ytd-watch-flexy'?flexy:s.includes('description')?desc:null,querySelectorAll:()=>els}}));
}
assert.equal(run().active,true);assert.equal(run().chapters[1].start,75);assert.equal(run().source,'chapter-panel');
assert.equal(run({pathname:'/'}).active,false);assert.equal(run({hostname:'example.com'}).active,false);assert.equal(run({v:{...video,duration:Infinity}}).active,false);assert.equal(run({p:{classList:{contains:()=>true}}}).active,false);assert.equal(run({els:[]}).chapters.length,0);assert.equal(run({flexy:{getAttribute:()=> 'other'}}).active,false);
const chapters=[0,120].map(t=>({chapterRenderer:{timeRangeStartMillis:String(t*1000),title:{simpleText:'chapter '+t}}}));
const data={playerOverlays:{playerOverlayRenderer:{decoratedPlayerBarRenderer:{decoratedPlayerBarRenderer:{playerBar:{multiMarkersPlayerBarRenderer:{markersMap:[{value:{chapters}}]}}}}}}};
assert.equal(run({data,response:{videoDetails:{videoId:'abc'}}}).source,'player-response');
assert.equal(run({data,response:{videoDetails:{videoId:'stale'}}}).source,'chapter-panel');
console.log('PASS: 10 assertions for active video, chapter parsing, stale navigation, ad/live exclusions and fallback');

const macro={engagementPanels:[{engagementPanelSectionListRenderer:{content:{macroMarkersListRenderer:{contents:[0,90,180].map(t=>({macroMarkersListItemRenderer:{title:{runs:[{text:'Part '+t}]},onTap:{watchEndpoint:{startTimeSeconds:t}}}}))}}}}]};
assert.equal(run({els:[],data:macro,response:{videoDetails:{videoId:'abc'}}}).chapters[1].start,90);
assert.equal(run({els:[],data:macro,response:{videoDetails:{videoId:'stale'}}}).chapters.length,0);
assert.equal(run({els:[],flexy:{getAttribute:()=> 'abc',data:{response:macro,playerResponse:{videoDetails:{videoId:'abc'}}}}}).source,'watch-data');
assert.equal(run({els:[],desc:{innerText:'0:00 Intro\n1:30 - Middle\n3:00 End'}}).source,'description-text');
assert.equal(run({els:[],desc:{innerText:'0:00 Intro\n1:30 - Middle\n3:00 End'}}).chapters[1].title,'Middle');
assert.equal(run({p:{...player,getVideoData:()=>({video_id:'stale'})}}).active,false);
console.log('PASS: 6 additional assertions for nested chapter data, SPA, description and stale video ID');
