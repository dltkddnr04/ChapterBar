"""Run in the Pages build with the runner's Chrome. Never publish the test harness."""
from pathlib import Path
from html import escape
from tempfile import TemporaryDirectory
import subprocess

html = Path("site/index.html").read_text()
test = """
<script>
function check(condition, name) { if (!condition) throw Error(name); }
try {
  check(innerWidth === WIDTH, 'viewport width');
  for(const lang of ['ko','en']){
    ko=lang==='ko';
    language();
    check(document.documentElement.lang===lang,'locale');
    for (const i of [1,2,0]) {
      modes[i].click();
      check(modes[i].getAttribute('aria-pressed')==='true','switch mode');
      check(document.documentElement.scrollWidth<=innerWidth,'page overflow');
      check($('.strip').scrollWidth<=$('.strip').clientWidth+1,'strip overflow');
      check($('#slider').clientWidth>70,'track width');
      if(i===0){
        const bar=$('#bar').getBoundingClientRect();
        for(const label of [$('#clock'),$('#now')]){
          const r=label.getBoundingClientRect();
          check(r.top>=bar.top-1 && r.right<=bar.right+1 && r.left>=bar.left-1,'label placement');
        }
      }
      $(i===2?'#cards button:nth-child(4)':'#segments button:nth-child(4)').click();
      check(time===360,'seek');
    }
    graph.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight'}));
    check(time===365,'keyboard');
    play.click();check(playing,'play');play.click();check(!playing,'pause');
    clock.click();check(clock.textContent.includes('3:55'),'remaining');clock.click();
    check($('#command').textContent.includes('https://dltkddnr04.github.io/ChapterBar/i'),'installer');
    check($('.primary').hash==='#install' && $('#install'),'install link');
  }
  document.body.textContent='CHECK_OK';
} catch(e) {document.body.textContent='CHECK_FAILED '+String(e);}
</script>
"""
with TemporaryDirectory() as tmp:
    page = Path(tmp) / "preview.html"
    for width in (320, 390, 768, 1440):
        content = html.replace("</body>",test.replace("WIDTH",str(width))+"</body>")
        page.write_text(f'<!doctype html><body><iframe onload="document.body.textContent=this.contentDocument.body.textContent.trim()" width="{width}" height="900" srcdoc="{escape(content,quote=True)}"></iframe></body>')
        result = subprocess.run(["google-chrome","--headless","--disable-gpu",
            "--no-sandbox","--disable-dev-shm-usage","--user-data-dir="+tmp+"/profile",
            "--window-size=1600,1000","--dump-dom",page.as_uri()],
            capture_output=True,text=True,timeout=45,check=True)
        if result.stdout.partition("<body>")[2].partition("</body>")[0].strip() != "CHECK_OK":
            raise RuntimeError(f"{width}px: {result.stdout[-250:]} {result.stderr[-300:]}")
        print(f"PASS {width}px")
