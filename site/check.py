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
  const bounds=q=>$(q).getBoundingClientRect();
  function change(i){
    modes[i].click();settle();
    check(modes[i].getAttribute('aria-pressed')==='true','mode '+i);
    check(document.documentElement.scrollWidth<=innerWidth,'page overflow');
    check($('.strip').scrollWidth<=$('.strip').clientWidth+1,'strip overflow');
    check(viewport>80&&$bar.height>=58,'track width and density');
  }
  check(time===1163&&active()===8,'sample');
  for(const lang of ['ko','en']){
    ko=lang==='ko';language();
    check(document.documentElement.lang===lang,'locale');
    change(0);
    check($('.keys').children.length===14&&$('.lower').children.length===14,'physical key layout');
    check(!document.querySelector('iframe')&&!window.YT,'no embedded video');
    check(bounds('.sample').top>=bounds('.laptop').bottom+19,'keyboard clearance');
    check(bounds('.modes').top>=bounds('.deck').bottom&&bounds('.modes').top<bounds('.keys').bottom,'mode position');
    if(innerWidth>=1000){
      const mac=innerWidth*10===innerHeight*16;
      const w=Math.min(innerWidth,innerHeight*16/9), h=mac?innerHeight:w*9/16;
      const bottom=bounds('.sample').bottom+scrollY;
      check(Math.abs(bottom-h+14)<2,'caption '+bottom+' expected '+(h-14));
      const stage=bounds('.stage'),pageWidth=document.documentElement.clientWidth;
      const frameWidth=Math.min(pageWidth,innerHeight*16/9);
      check(Math.abs(stage.left*2+stage.width-pageWidth)<2,'centered');
      check(Math.abs(stage.width-(mac?Math.min(frameWidth*.98,Math.max(1320,w*.85)):frameWidth*.85))<2,'frame width');
      if(innerHeight>h+200)check(bounds('#install h2').top<innerHeight,'next section visible');
    }
    check(graph.clientWidth>0&&ranges.length===chapters.length,'player segments');
    check(Math.abs($('#ytTrack').scrollWidth-graph.clientWidth)<=1,'timeline alignment');
    check($('.yt').scrollWidth<=$('.yt').clientWidth+1,'YouTube overflow');
    ytPlay.click();check(playing,'video playback');step(.2);ytPlay.click();check(!playing,'video pause');
    check(track.x===3&&track.span===area-3,'timeline layout');
    tap(track.x+track.span*.25);check(time===269,'chapter snap');
    check(ytClock.textContent==='04:29 / 26:09'&&ytName.textContent===chapters[2][1],'sync');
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
    graph.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight'}));
    check(time===1168,'keyboard');
    const space=(el,opts={})=>!el.dispatchEvent(new KeyboardEvent('keydown',
      {key:' ',code:'Space',cancelable:true,bubbles:true,...opts}));
    check(space(document.body)&&playing,'global play');
    check(space(document.body,{repeat:true})&&playing,'held space');
    check(space($bar)&&!playing,'bar pause');
    check(space(graph)&&playing,'timeline play');
    check(space(ytPlay)&&!playing,'player pause');
    check(space(modes[0])&&playing,'mode click then space');
    check(space(document.body)&&!playing,'global pause');
    for(const el of [$('#long'),$('#locale'),$('#copy'),$('summary')])
      check(!space(el)&&!playing,'native controls');
    check(!space(document.body,{metaKey:true})&&!playing,'modified space');
    document.dispatchEvent(new KeyboardEvent('keydown',{key:'Tab'}));
    check(focusMode.contains('tabFocus')&&!space(modes[1]),'tab navigation');
    document.dispatchEvent(new PointerEvent('pointerdown'));
    check(!focusMode.contains('tabFocus'),'pointer focus');
    check($('#command').textContent.includes('https://dltkddnr04.github.io/ChapterBar/i'),'installer');
    check($('.primary').hash==='#install' && $('#install'),'install link');
  }
  document.body.dataset.check='CHECK_OK';
} catch(e) {document.body.dataset.check='CHECK_FAILED '+String(e);}
"""
with TemporaryDirectory() as tmp:
    page = Path(tmp) / "preview.html"
    cases = [(w, 900) for w in (320, 390, 768)]
    cases += [(w, w*5//8) for w in (1152, 1280, 1440, 1680, 1792, 1920)]
    cases += [(1024, 576), (1280, 720), (1920, 1080), (2560, 1080), (3840, 1080),
              (1280, 1024), (1440, 1000), (1080, 1920), (1920, 1440)]
    for width, height in cases:
        content = html.replace("})();\n</script>",test.replace("WIDTH",str(width))+"})();\n</script>")
        content = content.replace("<script>", "<script>window.onerror=(msg,src,line)=>document.body.dataset.check||='JS_ERROR '+msg+' at '+line;</script><script>",1)
        page.write_text(f'<!doctype html><body><iframe onload="document.body.textContent=this.contentDocument.body.dataset.check" width="{width}" height="{height}" srcdoc="{escape(content,quote=True)}"></iframe></body>')
        result = subprocess.run(["google-chrome","--headless","--disable-gpu",
            "--no-sandbox","--disable-dev-shm-usage","--user-data-dir="+tmp+"/profile",
            "--window-size=1600,1000","--dump-dom",page.as_uri()],
            capture_output=True,text=True,timeout=45,check=True)
        if result.stdout.partition("<body>")[2].partition("</body>")[0].strip() != "CHECK_OK":
            raise RuntimeError(f"{width}x{height}: {result.stdout[-250:]} {result.stderr[-300:]}")
        print(f"PASS {width}x{height}")

