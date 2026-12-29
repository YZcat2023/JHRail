import {spawnSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {randomUUID} from 'node:crypto'
const draft='check_'+randomUUID()
const req=(id,method,params)=>JSON.stringify({jsonrpc:'2.0',id,method,params})
const call=(id,name,args={})=>req(id,'tools/call',{name,arguments:{draft,...args}})
const input=[
  req(1,'initialize',{protocolVersion:'2025-06-18',capabilities:{},clientInfo:{name:'test',version:'1'}}),
  req(undefined,'notifications/initialized'),req(2,'tools/list'),
  call(3,'route_apply',{rail_datum:2,nodes:[{id:-2,x:0,z:0},{id:-3,x:60,z:0,height:3}],add_links:[[-2,-3]]}),
  call(4,'route_apply',{nodes:[{id:-3,x:65,z:0},{id:-4,x:30,z:0}],remove_links:[[-2,-3]],add_links:[[-2,-4],[-4,-3]]}),
  call(5,'route_validate'),call(6,'route_apply',{add_links:[[-4,-2]]}),
  call(7,'route_read',{draft:'../bad'}),call(8,'route_read'),
  call(9,'route_preview',{link:[-4,-3]})
].join('\n')+'\n'
const r=spawnSync(process.execPath,['server.mjs'],{cwd:import.meta.dirname,input,encoding:'utf8',maxBuffer:2000000})
assert.equal(r.status,0,r.stderr)
const results=r.stdout.trim().split('\n').map(s=>JSON.parse(s).result)
assert.equal(results.length,9)
const [hello,list,first,edit,stats,duplicate,traversal,read,preview]=results
assert.equal(hello.protocolVersion,'2025-06-18')
assert.equal(list.tools.length,4)
for(const item of [first,edit,stats,read,preview]) assert.ok(!item.isError,item.content[0].text)
assert.ok(duplicate.isError&&traversal.isError)
const doc=JSON.parse(read.content[0].text)
assert.deepEqual(doc.rail_links,[[-2,-4],[-4,-3]])
assert.equal(doc.rail_heights['-3'],3)
assert.equal(doc.rail_datum,2)
const png=Buffer.from(preview.content[1].data,'base64')
assert.equal(png.toString('ascii',1,4),'PNG')
assert.equal(png.readUInt32BE(16),640)
assert.equal(png.readUInt32BE(20),360)
console.log('PASS',draft,stats.content[0].text,preview.content[0].text,png.length)
