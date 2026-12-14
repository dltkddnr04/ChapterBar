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
const evalGuard=(js,{focused=false,visible=true,fullscreen=false,token='doc',host='www.youtube.com',path='/watch'}={})=>vm.runInNewContext(js,{
    fsFlag:fullscreen,document:{hasFocus:()=>focused,visibilityState:visible?'visible':'hidden'},
    window:{__chapterBarDocumentToken:token},location:{hostname:host,pathname:path}
});
const direct=(fullscreen=false)=>format('guard','fsFlag',String(fullscreen),'["doc"]','false',miss,'42');
assert.equal(evalGuard(direct()),42);
assert.equal(evalGuard(direct(),{focused:true}),42);
assert.equal(evalGuard(direct(),{visible:false}),miss);
assert.equal(evalGuard(direct(),{token:'other'}),miss);
assert.equal(evalGuard(direct(),{fullscreen:true,focused:true}),miss);
assert.equal(evalGuard(direct(true),{fullscreen:true}),miss);
assert.equal(evalGuard(direct(true),{fullscreen:true,focused:true}),42);
const ordinary=format('ordinary','fsFlag',miss,'42');
assert.equal(evalGuard(ordinary),42);
assert.equal(evalGuard(ordinary,{visible:false}),miss);
assert.equal(evalGuard(ordinary,{fullscreen:true,focused:true}),miss);
assert.equal(evalGuard(ordinary,{host:'example.com'}),miss);
assert.equal(evalGuard(ordinary,{path:'/feed'}),miss);
const prefix=format('prefix','fsFlag','false');
assert.equal(evalGuard(prefix+'return 42;})()'),42);
assert.equal(evalGuard(prefix+'return 42;})()',{fullscreen:true}), '');
assert.equal(evalGuard(prefix+'return 42;})()',{visible:false}), '');
assert.match(source,/if\(\(fs&&!focused\)\|\|window\.__chapterBarDocumentToken/);
console.log('PASS: visible selected tab needs no keyboard focus; hidden, stale and unfocused fullscreen routes rejected');
