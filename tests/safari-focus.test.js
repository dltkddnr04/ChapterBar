// Exercise the JavaScript guards actually embedded in the native transport.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync(require('node:path').join(__dirname,'../src/safari_transport.m'),'utf8');
function format(name,...args){
    const match=source.match(new RegExp('NSString \\*'+name+'=\\[NSString stringWithFormat:@"([^"]*)"'));
    assert.ok(match,name);
    let i=0;
    const js=match[1].replace(/%@/g,()=>args[i++]);
    assert.equal(i,args.length,name);
    return js;
}
const miss='__chapterbar_route_miss__';
const evalGuard=(js,{focused=false,visible=true,hidden=false,fullscreen=false,token='doc',host='www.youtube.com',path='/watch'}={})=>vm.runInNewContext(js,{
    fsFlag:fullscreen,document:{hasFocus:()=>focused,hidden,visibilityState:visible?'visible':'hidden'},
    window:{__chapterBarDocumentToken:token},location:{hostname:host,pathname:path}
});
const direct=(fullscreen=false,witness=false)=>format('guard','fsFlag',String(fullscreen),String(witness),'["doc"]','false',miss,'42');
assert.equal(evalGuard(direct()),42);
assert.equal(evalGuard(direct(),{focused:true}),42);
assert.equal(evalGuard(direct(),{visible:false}),miss);
assert.equal(evalGuard(direct(),{token:'other'}),miss);
assert.equal(evalGuard(direct(),{fullscreen:true,focused:true}),miss);
assert.equal(evalGuard(direct(true),{fullscreen:true}),miss);
assert.equal(evalGuard(direct(true),{fullscreen:true,focused:true}),42);
// Reproduction: fullscreen -> another selected Safari tab -> same fullscreen,
// visible again but no DOM keyboard focus. The native witness enables recovery.
assert.equal(evalGuard(direct(true,true),{fullscreen:true}),42);
assert.equal(evalGuard(direct(true,true),{fullscreen:true,visible:false}),miss);
// Captured Safari inconsistency: visibilityState visible, hidden true.
assert.equal(evalGuard(direct(true,true),{fullscreen:true,hidden:true}),miss);
assert.equal(evalGuard(direct(),{hidden:true}),miss);
assert.equal(evalGuard(direct(true,true),{fullscreen:true,token:'other'}),miss);
assert.equal(evalGuard(direct(true,true),{fullscreen:false}),miss);
const ordinary=format('ordinary','fsFlag',miss,'42');
assert.equal(evalGuard(ordinary),42);
assert.equal(evalGuard(ordinary,{visible:false}),miss);
assert.equal(evalGuard(ordinary,{hidden:true}),miss);
assert.equal(evalGuard(ordinary,{fullscreen:true,focused:true}),miss);
assert.equal(evalGuard(ordinary,{host:'example.com'}),miss);
assert.equal(evalGuard(ordinary,{path:'/feed'}),miss);
const prefix=format('prefix','fsFlag','false','false');
assert.equal(evalGuard(prefix+'return 42;})()'),42);
assert.equal(evalGuard(prefix+'return 42;})()',{fullscreen:true}), '');
assert.equal(evalGuard(prefix+'return 42;})()',{visible:false}), '');
const fullscreenPrefix=format('prefix','fsFlag','true','true');
assert.equal(evalGuard(fullscreenPrefix+'return 42;})()',{fullscreen:true}),42);
assert.equal(evalGuard(fullscreenPrefix+'return 42;})()',{fullscreen:true,visible:false}),'');
assert.equal(evalGuard(fullscreenPrefix+'return 42;})()',{fullscreen:true,hidden:true}),'');
assert.equal(evalGuard(fullscreenPrefix+'return 42;})()',{fullscreen:false}),'');
const probe=(witness)=>format('probe','fsFlag',String(witness));
assert.equal(evalGuard(probe(false),{fullscreen:true}),'other');
assert.equal(evalGuard(probe(true),{fullscreen:true}),'visible');
assert.equal(evalGuard(probe(false),{fullscreen:true,focused:true}),'focused');
assert.equal(evalGuard(probe(true),{fullscreen:true,visible:false}),'other');
assert.equal(evalGuard(probe(true),{fullscreen:true,hidden:true}),'other');
assert.equal(evalGuard(probe(true),{fullscreen:true,host:'example.com'}),'other');
assert.equal(evalGuard(probe(true),{fullscreen:false}),'other');
// The fallback must reject ambiguity, revalidate commands, and never route
// a fullscreen command through the selected ordinary tab.
assert.ok(source.includes('if visibleCount > 1 then return'));
assert.ok(source.includes('if visibleCount is 1 then'));
assert.ok(source.includes('fullscreen&&!expectedDocument&&cbFullscreenUnfocused&&CBOnscreenSafariFullscreen()'));
assert.ok(source.includes('(fullscreenOnly||(expectedDocument&&fullscreen))?@"true":@"false"'));
assert.ok(source.includes('if(!expectedDocument&&!fullscreenOnly)'));
assert.ok(source.includes('(!fullscreenOnly||(fullscreen&&!expectedDocument))'));
assert.ok(source.includes('finderFront||count==1'));
assert.ok(source.includes('com.apple.finder'));
assert.ok(source.includes('kCGWindowListOptionOnScreenOnly'));
assert.ok(source.includes('if(window.__chapterBarDocumentToken!==%@ [0])'));
console.log('PASS: focusless fullscreen recovery requires native witness and unique visible target; hidden/stale/mismatched routes rejected');

const idleGuard=source.match(/NSString \*idleGuard=@"([^"]+)";/)?.[1];
assert.ok(idleGuard);
assert.equal(evalGuard(idleGuard,{host:'example.com'}),'idle');
assert.equal(evalGuard(idleGuard,{hidden:true}),'idle');
assert.equal(evalGuard(idleGuard,{visible:false}),'idle');
assert.equal(evalGuard(idleGuard,{focused:false}),'busy');
assert.equal(evalGuard(idleGuard,{fullscreen:true}),'busy');
assert.ok(source.includes('return !err&&[reply.stringValue isEqualToString:@"idle"]&&CBCurrentSafariContext()==expected;'));
console.log('PASS: final update proof ignores hidden watch tabs and fails closed on ambiguous transport');

assert.ok(source.includes('!expectedDocument&&[NSProcessInfo.processInfo.arguments containsObject:@"--experimental-raw-fullscreen"]'));
assert.ok(source.includes('if(compiled){'));
assert.ok(source.includes('executeAppleEvent:event error:error'));
console.log('PASS: experimental transport is gated and ambiguous command execution is not replayed');
