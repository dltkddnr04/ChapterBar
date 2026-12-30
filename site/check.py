"""Run in the Pages build with the runner's Chrome. Never publish the test harness."""
from pathlib import Path
import json
from tempfile import TemporaryDirectory
import os
import subprocess

html = Path("site/index.html").read_text()
test = """
function check(condition, name) { if (!condition) throw Error(name); }
try {
  check(innerWidth === WIDTH, 'viewport width');
  check(mode===1&&modes[1].getAttribute('aria-pressed')==='true','Standard is the default');
  check(all('.modes button').map(x=>x.dataset.mode).join()==='1,2,0','Standard, Chapters, Timeline');
  let ms=performance.now();
  Object.defineProperty(performance,'now',{value:()=>ms});
  function step(seconds){ms+=seconds*1000;paint()}
  function settle(){for(let i=0;i<70;i++)step(.016)}
  // Synthetic pointers have no OS capture, but follow the same event handlers.
  $bar.setPointerCapture=()=>{};
  function touch(type,x,lag=0){
    const rect=$bar.getBoundingClientRect();
    const event=new PointerEvent('pointer'+type,{isPrimary:true,pointerId:7,
      button:0,clientX:rect.left+(left+x)*rect.width/width});
    Object.defineProperty(event,'timeStamp',{value:ms-lag});
    $bar.dispatchEvent(event);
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
  // Retargeting preserves position and forward speed without overshooting.
  const m=motion(0,100,0,.38),at=.17,position=value(m,at),velocity=slope(m,at);
  const next=retarget(m,position,140,at,.38);
  check(Math.abs(value(next,at)-position)<1e-7&&Math.abs(slope(next,at)-velocity)<1e-7,'retarget continuity');
  const reverse=retarget(next,position,-10,at,.38);
  check(reverse.v===0&&value(reverse,at+.38)===-10,'monotone reversal');
  const limited=retarget(m,position,position+.1,at,.38);
  for(let n=0;n<=40;n++)check(value(limited,at+.38*n/40)<=position+.100001,'bounded tangent');
  const out=marquee(11.06,75),zero=marquee(11.12,75),inside=marquee(11.18,75);
  check(out.x===-75&&Math.abs(out.alpha-.5)<1e-7,'marquee fades out at the end');
  check(zero.alpha<1e-8&&inside.x===0&&Math.abs(inside.alpha-.5)<1e-7,'marquee comes back at the start');
  check(time===1163&&active()===8,'sample');
  function checkTrackColors(){
    const grayAt=t=>ctx.getImageData(Math.floor((left+track.x+track.span*t/duration)*$bar.width/width),
                                     Math.floor(16.5*$bar.height/30),1,1).data[0];
    check(grayAt(450)===224&&grayAt(1290)===71,'played and unloaded colors');
    // The 7 pt playhead covers the short buffer on the narrowest Wide tracks.
    if(track.span>=115)check(grayAt(1228)===148,'buffered color');
    check(grayAt(1336)===0,'chapter gap');
    seek(800);settle();
    if(track.span>=115)check(grayAt(1228)===71,'detached buffer stays dark after a backward seek');
    seek(1163);settle();
    if(track.span>=115)check(grayAt(1228)===148,'buffer returns when playhead reenters the range');
  }
  for(const lang of ['ko','en']){
    ko=lang==='ko';language();
    check(document.documentElement.lang===lang,'locale');
    change(0);
    checkTrackColors();
    check($('.keys').children.length===14&&$('.lower').children.length===14,'physical key layout');
    check(!document.querySelector('iframe')&&!window.YT,'no embedded video');
    check(bounds('.sample').top>=bounds('.laptop').bottom+19,'keyboard clearance');
    check(bounds('.modes').top>=bounds('.deck').bottom&&bounds('.modes').top<bounds('.keys').bottom,'mode position');
    check($('.stage').scrollWidth<=$('.stage').clientWidth+1,'stage overflow');
    if(innerWidth>=1000&&innerHeight>=560){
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
    seek(1163);settle();
    modes[1].click();step(.095);
    check(transition?.d===.38&&track.x>3,'timeline expands immediately');
    const partial=track.x;
    modes[0].click();
    check(Math.abs(track.x-partial)<.001,'reverse from the visible layout');
    step(.055);check(track.x<partial&&track.x>3,'continuous reversal');
    const returning=track.x;
    modes[1].click();check(Math.abs(track.x-returning)<.001,'resume from the visible layout');
    step(.095);modes[2].click();step(.05);
    const dim=transition.level,heldPhase=transition.phase;
    modes[1].click();step(.03);
    check(transition.level>dim&&transition.phase>heldPhase,'resume resize after cancelled switch');
    settle();change(1);
    checkTrackColors();
    check(track.x>3&&track.span<area-3,'wide layout');
    const gutter=left-playW,elapsedEnd=viewport;
    const checkGutter=()=>check(gutter===8&&Math.abs(area-clockW-viewport-gutter)<.01,'shared gutter');
    checkGutter();
    check(Math.abs(track.x+track.span-viewport)<.01&&Math.abs(track.x-wide-gutter)<.01,'wide spacing');
    tap(viewport+gutter/2);check(!remaining&&time===1163,'inert clock gutter');
    tap(area-20);check(wave?.direction===-1&&wave.delays[0]>0,'remaining direction');
    step(.1);check(viewport<elapsedEnd&&viewport>area-clockWidths[1]-gutter,'wide reflow in progress');
    const held=viewport,press=track.x+track.span*.6;
    touch('down',press);step(.45);touch('move',press+8);
    check(held===viewport&&Math.abs(track.x+track.span-held)<.01,'held track');
    touch('up',press+8);seek(1163);step(.34);
    checkGutter();
    check(clockText()==='−06:46'&&!wave&&viewport<held,'remaining '+clockText());
    const remainingEnd=viewport;
    const stable=new MutationObserver(()=>{});
    stable.observe($('.screen'),{subtree:true,attributes:true,childList:true});
    step(.02);check(!stable.takeRecords().length,'unchanged web preview');
    stable.disconnect();
    $('#long').checked=true;$('#long').onchange({target:$('#long')});settle();step(3.5);
    const anchor=titlePan.x;
    check(anchor<0,'marquee');
    touch('down',10);step(.025);touch('move',-24);touch('up',-24);
    check(titlePan.x<anchor,'title drag');
    step(2);step(1.62);step(.45);check(Math.abs(titlePan.x-anchor)<.1,'title restore');
    seek(1415);ko=!ko;language();check(time===1415,'locale keeps current time');
    ko=!ko;language();seek(1163);settle();
    modes[2].click();step(.06);
    check(mode===1&&Math.abs(transition.level-.5)<1e-7&&transition.clock===1,'keep the old mode and shared clock');
    modes[1].click();step(.04);
    check(mode===1&&transition.level>.5,'cancel without changing the visible content');
    modes[2].click();step(.2);
    check(mode===2&&transition.level===0&&transition.clock===1,'swap only at zero after a late frame');
    step(.06);check(transition.level>0,'incoming mode fades in');
    modes[0].click();step(.04);
    check(mode===2&&transition.level<.5&&transition.clock<1,'retarget the visible mode');
    step(.09);check(mode===0&&transition.level===0&&transition.clock===0,'clock relocation at zero');
    step(.04);change(2);check(!transition,'interrupted exchange finishes');
    check(remaining&&Math.abs(viewport-remainingEnd)<.01,'shared time and width');tap(area-20);check(wave?.direction===1,'elapsed direction');
    check(Math.abs(clockMotion.d-.2-wave.delays[0])<1e-7,'release follows the sign');
    step(.055);check(viewport>remainingEnd&&viewport<elapsedEnd,'clock release moves on the first frames');
    step(.285);check(clockText()==='19:23'&&!wave,'elapsed '+clockText());
    checkGutter();check(Math.abs(viewport-elapsedEnd)<.01,'carousel reclaimed sign space');
    seek(192);step(.1);
    const slideAt=pan.move?.at;
    tap(area-20);step(.016);
    check(slideAt!=null&&pan.move?.at===slideAt&&Math.abs(pan.x-center())>1,'clock preserves slide');
    settle();tap(area-20);settle();seek(1163);settle();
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
    // A timer ran first, but this swipe occurred before the hold threshold.
    const before=time;
    touch('down',mid);step(.22);expand(contact);
    check(contact.seek&&expanded,'late dispatch fixture');
    touch('move',mid-32,150);touch('up',mid-32,130);
    check(!expanded&&time===before&&pan.fling?.v<0,'queued swipe must not seek');
    step(.05);touch('down',mid);step(.24);touch('up',mid);
    check(!expanded&&time===before,'catching inertia never activates a chapter');
    const pulled=panDrag(0,50,400,1400);
    check(Math.abs(pulled-50*64/114)<1e-6,'edge resistance');
    check(Math.abs(panDrag(pulled,-50,400,1400))<1e-6,'spring recapture');
    const fling={origin:-10,v:600,at:0,view:400,len:1400};
    check(coast(fling,.05)>0&&coast(fling,1)===0&&!fling.running,'spring settles');
    check(coast({...fling,origin:8,v:-1200},.12)<0,'inward flick');
    const wheel=(x,y)=>!$bar.dispatchEvent(new WheelEvent('wheel',{deltaX:x,deltaY:y,cancelable:true}));
    check(!wheel(.1,50)&&wheel(20,0),'vertical page scroll and horizontal carousel');
    const wheelWidth=viewport;
    $bar.dispatchEvent(new KeyboardEvent('keydown',{key:'t'}));
    step(.04);wheel(2,0);step(.08);
    check(!remaining&&requestedRemaining&&viewport===wheelWidth,'stable wheel coordinates');
    settle();check(remaining&&viewport<wheelWidth,'wheel release reflows once');
    tap(area-20);settle();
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
    const downloads=all('a.primary');
    const zip='https://github.com/dltkddnr04/ChapterBar/releases/latest/download/ChapterBar-macOS-universal.zip';
    check(downloads.length===2&&downloads.every(a=>a.href===zip),'direct stable ZIP');
    check($('.secondary').hash==='#install'&&$('#install'),'guide link');
    check($('#openHelp').href==='https://support.apple.com/'+(ko?'ko-kr':'en-us')+'/102445','Apple help');
    const instructions=$('.firstOpen').textContent;
    check(!$('.firstOpen').closest('details')&&instructions.includes(ko?'그래도 열기':'Open Anyway')&&
      instructions.includes(ko?'개인정보 보호 및 보안':'Privacy & Security'),'first launch');
    check($('#terminal').contains($('#command'))&&!$('#terminal').open,'optional terminal');
    check(!space($('#installTitle'))&&!space($('.secondary'))&&!playing,'reading installation');
    $('#terminal').open=$('#safari').open=true;
    for(const sel of ['#install','.terminal','.firstOpen','.actions','.steps']){
      const part=$(sel);check(part.scrollWidth<=part.clientWidth+1,sel+' overflow');
    }
    $('#terminal').open=$('#safari').open=false;
  }
  document.body.dataset.check='CHECK_OK';
} catch(e) {document.body.dataset.check='CHECK_FAILED '+String(e);}
"""
with TemporaryDirectory() as tmp:
    page = Path(tmp) / "preview.html"
    cases = [(w, 900) for w in (320, 390, 768)] + [(1280, 450), (1024, 500)]
    cases += [(w, w*5//8) for w in (1152, 1280, 1440, 1680, 1792, 1920)]
    cases += [(1024, 576), (1280, 720), (1920, 1080), (2560, 1080), (3840, 1080),
              (1280, 1024), (1440, 1000), (1080, 1920), (1920, 1440)]
    content = html.replace("})();\n</script>", test.replace("WIDTH","Number(window.frameElement.width)")+"})();\n</script>")
    content = content.replace("<script>", "<script>window.onerror=(msg,src,line)=>document.body.dataset.check||='JS_ERROR '+msg+' at '+line;</script><script>",1)
    # One Chrome process runs the cases sequentially with a fresh iframe each time.
    data = json.dumps([content, cases]).replace("<", "\\u003c")
    page.write_text(f"""<!doctype html><body><script>
      const [content,cases]={data};
      let i=0, frame;
      function next(){{
        if(frame)frame.remove();
        if(i===cases.length){{document.body.textContent='CHECK_OK';return}}
        const [w,h]=cases[i++];frame=document.createElement('iframe');
        frame.width=w;frame.height=h;
        frame.onload=()=>{{
          const result=frame.contentDocument.body.dataset.check;
          if(result!=='CHECK_OK'){{document.body.textContent='FAILED '+w+'x'+h+' '+result;return}}
          next();
        }};
        frame.srcdoc=content;document.body.append(frame);
      }}
      next();
    </script></body>""")
    result = subprocess.run([os.environ.get("CHROME_BIN","google-chrome"),"--headless","--disable-gpu",
        "--no-sandbox","--disable-dev-shm-usage","--user-data-dir="+tmp+"/profile",
        "--window-size=1600,1000","--virtual-time-budget=10000","--dump-dom",page.as_uri()],
        capture_output=True,text=True,timeout=90,check=False)
    body = result.stdout.partition("<body>")[2].partition("</body>")[0].strip()
    if result.returncode or body != "CHECK_OK":
        raise RuntimeError(f"{body[:250]} {result.stderr[-500:]}")
    for width,height in cases:
        print(f"PASS {width}x{height}")
