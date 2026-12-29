#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
static void near(double a,double b){assert(fabs(a-b)<1e-8);}
int main(void){
 TBChapterFade f={0}; TBChapterKey a={0,11},b={1,22},c={2,33},renamed={1,44},none={-1,0};
 assert(!tb_chapter_step(&f,a,0));near(f.alpha,1);near(tb_chapter_bottom_alpha(f,0),0);near(tb_chapter_bottom_alpha(f,1),1);
 assert(tb_chapter_step(&f,b,10));assert(f.phase==TB_CHAPTER_OUT);near(f.alpha,1);
 assert(tb_chapter_step(&f,b,10.100));near(f.alpha,.5);near(tb_chapter_bottom_alpha(f,1),.5);near(tb_chapter_bottom_alpha(f,0),0);near(tb_chapter_bottom_alpha(f,2),1);
 assert(tb_chapter_step(&f,b,10.2001));assert(f.phase==TB_CHAPTER_IN);assert(tb_chapter_equal(f.shown,b));near(f.alpha,0);near(tb_chapter_bottom_alpha(f,0),0);near(tb_chapter_bottom_alpha(f,1),0);
 assert(tb_chapter_step(&f,b,10.3001));near(f.alpha,.5);near(tb_chapter_bottom_alpha(f,0),.5);near(tb_chapter_bottom_alpha(f,1),0);
 assert(!tb_chapter_step(&f,b,10.401));near(f.alpha,1);near(tb_chapter_bottom_alpha(f,0),1);near(tb_chapter_bottom_alpha(f,1),0);
 // New name of the same chapter: no lower duplicate, swap at zero.
 assert(tb_chapter_step(&f,renamed,11));assert(tb_chapter_step(&f,renamed,11.201));assert(tb_chapter_equal(f.shown,renamed));near(f.alpha,0);near(tb_chapter_bottom_alpha(f,1),0);assert(!tb_chapter_step(&f,renamed,11.402));
 // Fast seeks replace a pending target, even on the zero-opacity frame.
 assert(tb_chapter_step(&f,a,12));assert(tb_chapter_step(&f,b,12.08));assert(tb_chapter_equal(f.other,b));
 assert(tb_chapter_step(&f,c,12.21));assert(tb_chapter_equal(f.shown,c));near(f.alpha,0);
 assert(tb_chapter_step(&f,c,12.235));near(f.alpha,.125);
 assert(tb_chapter_step(&f,a,12.26));assert(f.phase==TB_CHAPTER_OUT);near(f.alpha,.25);
 assert(tb_chapter_step(&f,c,12.28));assert(f.phase==TB_CHAPTER_IN);near(f.alpha,.15);
 assert(!tb_chapter_step(&f,c,12.5));assert(tb_chapter_equal(f.shown,c));near(f.alpha,1);
 assert(tb_chapter_step(&f,none,13.1));assert(tb_chapter_step(&f,none,13.31));assert(tb_chapter_equal(f.shown,none));near(tb_chapter_bottom_alpha(f,2),0);assert(!tb_chapter_step(&f,none,13.52));near(tb_chapter_bottom_alpha(f,2),1);
 tb_chapter_reset(&f);assert(!tb_chapter_step(&f,b,14));near(f.alpha,1);
 // Replacing an unseen title must not reveal it, even after a missed frame.
 TBChapterFade pending={0};assert(!tb_chapter_step(&pending,a,0));
 assert(tb_chapter_step(&pending,b,1));assert(tb_chapter_step(&pending,b,1.2));near(pending.alpha,0);
 assert(tb_chapter_step(&pending,c,1.42));near(pending.alpha,0);
 assert(tb_chapter_equal(pending.shown,c)&&tb_chapter_equal(pending.other,b));
 assert(tb_chapter_step(&pending,c,1.52));near(pending.alpha,.5);
 // Upper text is centered on the head, only constrained by the actual timeline edges.
 for(int i=0;i<=513;i++){double head=3+i;TBOverlayLayout o=tb_overlay_layout(3,513,head,80,62,6);assert(o.titleX>=3&&o.titleX+o.titleWidth<=516);near(o.titleX,tb_clamp(head-40,3,436));}
 // Repeated rapid changes: role switch only at zero; both participants share opacity.
 for(int i=1;i<=5000;i++){TBChapterKey old=f.shown;TBChapterKey want={(i/7)%14,(unsigned long)((i/7)%14+1)};tb_chapter_step(&f,want,14+i/60.0);assert(f.alpha>=0&&f.alpha<=1);if(!tb_chapter_equal(old,f.shown)){near(f.alpha,0);assert(tb_chapter_equal(f.shown,want));}near(tb_chapter_bottom_alpha(f,f.shown.index),0);if(f.phase!=TB_CHAPTER_STABLE&&f.other.index!=f.shown.index)near(tb_chapter_bottom_alpha(f,f.other.index),f.alpha);}
 puts("PASS: synchronized upper/lower exchange, rename, rapid seek, no chapters, reset, 514 head positions, 5000 frames");
}
