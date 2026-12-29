import fs from 'node:fs'
import path from 'node:path'
import {spawnSync} from 'node:child_process'
import {createInterface} from 'node:readline'
import {randomUUID} from 'node:crypto'

const base = import.meta.dirname, root = path.resolve(base,'../..')
const dir = path.join(base,'drafts')
const check = (ok,msg) => { if (!ok) throw Error(msg) }
const num = (minimum,maximum,type='number') => ({type,minimum,maximum})
const int = (a,b) => num(a,b,'integer')
const arr = (items,maxItems=512,minItems=0) => ({type:'array',items,maxItems,minItems})
const obj = (properties,required=[]) => ({type:'object',properties,required,additionalProperties:false})
const id = int(-999999,-2), coord = num(-100000,100000), height = num(-1000,10000)
const edge = arr(id,2,2)
const edits = {
  rail_datum:height,
  nodes:arr(obj({id,x:coord,z:coord,height:{...height,type:['number','null']}},['id','x','z'])),
  add_links:arr(edge), remove_links:arr(edge), remove_nodes:arr(id)
}
const tool = (name,description,props={},required=[]) => ({name,description,
  inputSchema:obj({draft:{type:'string',pattern:'^[a-z0-9_-]{1,48}$'},...props},['draft',...required])})
const tools = [
  tool('route_read','Read saved independent rail draft, coordinates in metres.'),
  tool('route_apply','Create or patch atomically. Upsert nodes by negative ID <= -2; height omitted keeps override, null clears. Remove links before nodes; explicitly unlink incident edges. Replace a link via remove + add.',edits),
  tool('route_validate','Check saved draft or proposed patch without saving. Reports length, grades and isolated nodes.',edits),
  tool('route_preview','Render local oblique PNG around an existing link, t from first endpoint, yaw in degrees.',{link:edge,t:num(0,1),yaw:num(-180,180)},['link'])
]

function validate(s,v,k='arguments'){
  if(v===null && Array.isArray(s.type)) return
  if(s.type==='object'){
    check(v && typeof v==='object' && !Array.isArray(v),k)
    for(const p of s.required) check(Object.hasOwn(v,p),'missing '+k+'.'+p)
    for(const [p,x] of Object.entries(v)){
      check(Object.hasOwn(s.properties,p),'unknown '+k+'.'+p)
      validate(s.properties[p],x,k+'.'+p)
    }
  } else if(s.type==='array'){
    check(Array.isArray(v)&&v.length>=s.minItems&&v.length<=s.maxItems,k+' size')
    v.forEach((x,i)=>validate(s.items,x,k+'['+i+']'))
  } else if(s.type==='string'){
    check(typeof v==='string' && new RegExp(s.pattern).test(v),k+' invalid')
  } else check(Number.isFinite(v)&&v>=s.minimum&&v<=s.maximum&&
    (s.type!=='integer'||Number.isInteger(v)),k+' out of range')
}

const key = ([a,b]) => [Math.min(a,b),Math.max(a,b)].join(':')
function patch(d,a){
  const nodes = new Map(), links = new Map(), heights = {}
  validate(obj({rail_nodes:arr(arr(num(-999999,100000),3,3)),rail_links:arr(edge),rail_datum:height,
    rail_heights:{type:'object',properties:{},required:[]}},['rail_nodes','rail_links','rail_datum']),
    {rail_nodes:d.rail_nodes,rail_links:d.rail_links,rail_datum:d.rail_datum})
  for(const row of d.rail_nodes){
    validate(id,row[0]); validate(coord,row[1]); validate(coord,row[2])
    check(!nodes.has(row[0]),'duplicate ID')
    nodes.set(row[0],row)
  }
  for(const [p,h] of Object.entries(d.rail_heights)){
    check(nodes.has(+p)&&String(+p)===p,'invalid height ID')
    validate(height,h)
    heights[p]=h
  }
  for(const e of d.rail_links){
    check(!links.has(key(e)),'duplicate link')
    links.set(key(e),e)
  }
  for(const e of a.remove_links??[]) check(links.delete(key(e)),'missing link '+e)
  const touched = new Set()
  for(const i of a.remove_nodes??[]){
    check(nodes.delete(i),'missing node '+i)
    touched.add(i)
    delete heights[i]
  }
  for(const n of a.nodes??[]){
    check(!touched.has(n.id),'conflicting edits '+n.id)
    touched.add(n.id)
    nodes.set(n.id,[n.id,n.x,n.z])
    if(n.height===null) delete heights[n.id]
    else if(n.height!==undefined) heights[n.id]=n.height
  }
  for(const e of a.add_links??[]){
    check(!links.has(key(e)),'duplicate link '+e)
    links.set(key(e),e)
  }
  check(nodes.size<=512&&links.size<=512,'draft exceeds 512 nodes or links')
  const datum = a.rail_datum??d.rail_datum
  const degree = new Map()
  let length_m=0, max_grade_permille=0
  for(const [i,j] of links.values()){
    const u=nodes.get(i), v=nodes.get(j)
    check(u&&v&&i!==j,'invalid endpoints '+[i,j])
    const l=Math.hypot(Math.fround(u[1])-Math.fround(v[1]),Math.fround(u[2])-Math.fround(v[2]))
    const m=degree.get(i)??0, n=degree.get(j)??0
    check(m<3&&n<3,'degree exceeds 3: '+[i,j])
    const min=1+20*(m===2)+20*(n===2)
    check(l>=min&&l<=1000,'link '+[i,j]+' requires '+min+'..1000 m')
    degree.set(i,m+1)
    degree.set(j,n+1)
    const dy=Math.abs((heights[i]??datum)-(heights[j]??datum))
    length_m+=Math.hypot(l,dy)
    max_grade_permille=Math.max(max_grade_permille,1000*dy/l)
  }
  return {doc:{rail_nodes:[...nodes.values()],rail_links:[...links.values()],rail_datum:datum,rail_heights:heights},
    stats:{nodes:nodes.size,links:links.size,length_m,max_grade_permille,isolated:[...nodes.keys()].filter(i=>!degree.has(i))}}
}

function render(doc,a){
  const focus=doc.rail_links.findIndex(e=>key(e)===key(a.link))
  check(focus>=0,'missing preview link')
  const t=a.t??0.5
  const payload={...doc,focus,t:doc.rail_links[focus][0]===a.link[0]?t:1-t,yaw:a.yaw??38}
  const temp=fs.mkdtempSync('D:/TempFiles/jhrail-mcp-')
  const out=path.join(temp,'preview.png'), input=path.join(temp,'input.json')
  fs.writeFileSync(input,JSON.stringify(payload))
  const env={...process.env,JH_PREVIEW:input,JH_OUTPUT:out}
  for(const k of ['TEMP','TMP','USERPROFILE','HOME','APPDATA','LOCALAPPDATA']) env[k]=temp
  const r=spawnSync(path.join(root,'godot.exe'),['--path',root,'--resolution','640x360',
    '--audio-driver','Dummy','--log-file',path.join(temp,'engine.log'),'--script','res://tools/route_mcp/preview.gd'],
    {cwd:root,env,windowsHide:true,encoding:'utf8',timeout:60000,maxBuffer:2000000})
  check(r.status===0&&fs.existsSync(out)&&!/SCRIPT ERROR/.test(r.stderr),
    'Godot failed: '+temp+' '+(r.error??r.stderr?.slice(0,700)))
  const png=fs.readFileSync(out)
  check(png.readUInt32BE(16)===640&&png.readUInt32BE(20)===360,'unexpected dimensions')
  return {content:[message({path:out,link:a.link}),{type:'image',mimeType:'image/png',data:png.toString('base64')}]}
}

const message = x=>({type:'text',text:JSON.stringify(x)})
function call({name,arguments:a}){
  const spec=tools.find(t=>t.name===name)
  check(spec,'unknown tool')
  validate(spec.inputSchema,a)
  fs.mkdirSync(dir,{recursive:true})
  check(fs.realpathSync.native(dir)===dir,'unsafe directory')
  const file=path.join(dir,'rail-'+a.draft+'.json')
  const stat=fs.lstatSync(file,{throwIfNoEntry:false})
  let d={rail_nodes:[],rail_links:[],rail_datum:0.77,rail_heights:{}}
  if(stat){
    check(stat.isFile()&&stat.nlink===1&&stat.size<262144,'unsafe draft')
    d=JSON.parse(fs.readFileSync(file,'utf8'))
  } else check(name==='route_apply'||(name==='route_validate'&&Object.keys(a).length>1),'draft not found')
  const {doc,stats}=patch(d,a)
  if(name==='route_preview') return render(doc,a)
  if(name==='route_apply'){
    const tmp=path.join(dir,randomUUID()+'.part')
    fs.writeFileSync(tmp,JSON.stringify(doc),{flag:'wx'})
    fs.renameSync(tmp,file)
  }
  return {content:[message(name==='route_read'?doc:stats)]}
}

const versions=['2025-11-25','2025-06-18','2025-03-26','2024-11-05']
for await(const line of createInterface({input:process.stdin,crlfDelay:Infinity})){
  let request
  const send=x=>process.stdout.write(JSON.stringify({jsonrpc:'2.0',id:request?.id??null,...x})+'\n')
  try {request=JSON.parse(line)} catch {send({error:{code:-32700,message:'Parse error'}});continue}
  if(request?.jsonrpc!=='2.0'||typeof request.method!=='string'){
    send({error:{code:-32600,message:'Invalid request'}});continue
  }
  if(!Object.hasOwn(request,'id')) continue
  const {method,params}=request
  if(method==='initialize') send({result:{protocolVersion:versions.includes(params?.protocolVersion)?params.protocolVersion:versions[0],
    capabilities:{tools:{}},serverInfo:{name:'jhrail-route',version:'1.0.0'}}})
  else if(method==='ping') send({result:{}})
  else if(method==='tools/list') send({result:{tools}})
  else if(method==='tools/call'){
    try {send({result:call(params)})}
    catch(e){send({result:{isError:true,content:[message(e.message)]}})}
  } else send({error:{code:-32601,message:'Method not found'}})
}
