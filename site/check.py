"""Run in the Pages build with the runner's Chrome. Never publish the test harness."""
from pathlib import Path
from html import escape
from tempfile import TemporaryDirectory
import subprocess

html = Path("site/index.html").read_text()
test = """
function check(condition, name) { if (!condition) throw Error(name); }
try {
  check(innerWidth === WIDTH, 'viewport width');
  let ms=performance.now();
  Object.defineProperty(performance,'now',{value:()=>ms});
  function step(seconds){ms+=seconds*1000;paint()}
  function settle(){for(let i=0;i<70;i++)step(.016)}
  // Synthetic pointers have no OS capture, but follow the same event handlers.
  $bar.setPointerCapture=()=>{};
  function touch(type,x){
    const rect=$bar.getBoundingClientRect();
    $bar.dispatchEvent(new PointerEvent('pointer'+type,{isPrimary:true,pointerId:7,
      button:0,clientX:rect.left+(left+x)*rect.width/width}));
  }
  function tap(x,s=.05){touch('down',x);step(s);touch('up',x)}
  function change(i){
    modes[i].click();settle();
    check(modes[i].getAttribute('aria-pressed')==='true','mode '+i);
    check(document.documentElement.scrollWidth<=innerWidth,'page overflow');
    check($('.strip').scrollWidth<=$('.strip').clientWidth+1,'strip overflow');
    const bounds=q=>$(q).getBoundingClientRect();
    check(bounds('.modes').top>=bounds('.deck').bottom && bounds('.modes').top<bounds('.keys').bottom,'mode position');
    check(bounds('.sample').top>=bounds('#hint').bottom-1,'sample placement');
    check(viewport>80&&$bar.height>=58,'track width and density');
  }
  let cursor,config;
  window.YT={Player:class {
    constructor(id,c){config=c;cursor=c.playerVars.start}
    playVideo(){config.events.onStateChange({data:1})}
    pauseVideo(){config.events.onStateChange({data:2})}
    seekTo(t){cursor=t}
    getCurrentTime(){return cursor}
  }};
  check(time===1163&&active()===8,'sample');
  for(const lang of ['ko','en']){
    ko=lang==='ko';language();
    check(document.documentElement.lang===lang,'locale');
    change(0);
    check($('.keys').children.length===14&&$('.lower').children.length===14,'physical key layout');
    check(!$('.screen')&&!$('#ytPlay'),'no preview');
    fitVideo();
    if(innerWidth>=1000)check(bounds('.sample').bottom+scrollY<=innerHeight && bounds('.sample').bottom+scrollY>=innerHeight-22,'first screen');
    check(bounds('.sample').top>=bounds('.laptop').bottom+19,'keyboard clearance');
    seek(1163);openVideo();
    check(config.videoId==='eMlx5fFNoYc'&&slot.clientHeight>=200,'embed');
    config.events.onReady();check(!playing,"no autoplay");toggle();check(playing&&cursor===1163,'video playback');
    step(2.1);cursor=900;session.player.pauseVideo();check(!playing&&time===900,'player sync');
    check(track.x===3&&track.span===area-3,'timeline layout');
    tap(track.x+track.span*.25);check(time===269&&cursor===269,'chapter snap');
    check(active()===2,'sync');
    tap(track.x+track.span*.25,.22);check(Math.abs(time-duration*.25)<.1,'hold');
    touch('down',track.x+track.span*.6);touch('move',track.x+track.span*.4);
    touch('up',track.x+track.span*.4);check(Math.abs(time-duration*.4)<.1,'scrub');
    tap(playW/2-left);check(playing,'play');step(.3);tap(playW/2-left);check(!playing,'pause');
    seek(1163);settle();change(1);
    check(track.x>3&&track.span<area-3,'wide layout');
    tap(area-20);step(.25);check(clockText()==='−06:46','remaining');
    $('#long').checked=true;$('#long').onchange({target:$('#long')});settle();step(3.5);
    const anchor=titlePan.x;
    check(anchor<0,'marquee');
    touch('down',10);step(.025);touch('move',-24);touch('up',-24);
    check(titlePan.x<anchor,'title drag');
    step(2);step(1.62);step(.45);check(Math.abs(titlePan.x-anchor)<.1,'title restore');
    seek(1163);settle();change(2);
    check(remaining,'shared time');tap(area-20);step(.25);check(clockText()==='19:23','elapsed');
    let mid=pan.x+cards[8].x+cards[8].w/2;
    tap(mid);check(time===1159,'carousel tap');settle();
    touch('down',mid);step(.2);touch('move',viewport*.75);step(.25);
    check(expanded?.i===8&&Math.abs(time-1291.75)<.1,'expanded seek');
    touch('up',viewport*.75);settle();check(!expanded,'collapse');
    const home=pan.x;
    touch('down',mid);step(.04);touch('move',mid-40);touch('up',mid-40);
    check(Math.abs(time-1291.75)<.1,'swipe must not seek');
    step(.05);check(pan.x<home-40,'inertia');
    step(2);step(1.65);step(.5);check(Math.abs(pan.x-home)<.1,'recenter');
    change(0);seek(1163);
    $bar.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight'}));
    check(time===1168&&cursor===1168,'keyboard');
    config.events.onAutoplayBlocked();check(session&&notice.textContent,'manual play');
    config.events.onError({data:153});check(notice.textContent.includes('153'),'error detail');check(!session&&!$('#retry').hidden,'retry');
    $('#retry').click();config.events.onReady();closeVideo();
    check(!session&&!playing,'close');
    check($('#command').textContent.includes('https://dltkddnr04.github.io/ChapterBar/i'),'installer');
    check($('.primary').hash==='#install' && $('#install'),'install link');
  }
  document.body.dataset.check='CHECK_OK';
} catch(e) {document.body.dataset.check='CHECK_FAILED '+String(e);}
"""
with TemporaryDirectory() as tmp:
    page = Path(tmp) / "preview.html"
    for width in (320, 390, 768, 1152, 1280, 1440, 1680, 1792, 1920):
        content = html.replace("\nopenVideo();","").replace("})();\n</script>",test.replace("WIDTH",str(width))+"})();\n</script>")
        content = content.replace("<script>", "<script>window.onerror=(msg,src,line)=>document.body.dataset.check||='JS_ERROR '+msg+' at '+line;</script><script>",1)
        page.write_text(f'<!doctype html><body><iframe onload="document.body.textContent=this.contentDocument.body.dataset.check" width="{width}" height="{width*5//8 if width>=1000 else 900}" srcdoc="{escape(content,quote=True)}"></iframe></body>')
        result = subprocess.run(["google-chrome","--headless","--disable-gpu",
            "--no-sandbox","--disable-dev-shm-usage","--user-data-dir="+tmp+"/profile",
            "--window-size=1600,1000","--dump-dom",page.as_uri()],
            capture_output=True,text=True,timeout=45,check=True)
        if result.stdout.partition("<body>")[2].partition("</body>")[0].strip() != "CHECK_OK":
            raise RuntimeError(f"{width}px: {result.stdout[-250:]} {result.stderr[-300:]}")
        print(f"PASS {width}px")
