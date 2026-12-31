// From project root: node tools/treegen_preview.cjs <empty directory>
const fs=require('node:fs'), path=require('node:path')
const dir=process.argv[2]
const groups={
tree:'Siberian Elm|White Poplar|Black Locust|Golden Ash|Scots Pine|Ginkgo|Chinese Pistache|Japanese Zelkova|White Willow|Dawn Redwood',
shrub:'Japanese Spirea|Japanese Kerria|Japanese Beautyberry|Japanese Holly|Golden Bell|Sea Buckthorn|Goji|Goumi|Autumn Olive|Common Cotoneaster',
grass:'Fountain Grass|Chinese Silver Grass|Tufted Hairgrass|Sheep Fescue|Quaking Grass|False Brome|Chinese Feather Grass|June Grass|Meadow Foxtail|Common Bent'}
const source=fs.readFileSync('addons/treegen/core.cjs','utf8')
const end=source.lastIndexOf('var aI=require')
// TreeGen 2.33.1: disable the mobile reducer's enlargement of surviving foliage.
const grow='Math.min(J?1.24:2.52,O**-.43)'
if(end<0||source.split(grow).length!==2)throw Error('Review TreeGen bundle version')
const {gen,pack,list}=new Function('require',source.slice(0,end).replace(grow,'1')+';return {gen:nO,pack:eI,list:jp}')(require)
// Recipe scale, not metres. Calibrated on the 10 m near meshes; shrubs use their native scale.
const nearScale={
 'Siberian Elm':.042,'White Poplar':.068,'Black Locust':.095,'Golden Ash':.18,
 'Scots Pine':.115,'Ginkgo':.072,'Chinese Pistache':.19,'Japanese Zelkova':.073,
 'White Willow':.083,'Dawn Redwood':.11
}
const east=process.argv.includes('--east-asia')
if(east){
 let seed=20270101
 const rand=()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296)
 delete groups.grass
 for(const kind of Object.keys(groups)){
   const pool=list.filter(a=>a.kind===kind&&a.regions.some(r=>['china','japan','korea','taiwan'].includes(r))&&!groups[kind].split('|').includes(a.name)&&/^[A-Za-z ]+$/.test(a.name)&&a.height>=.5&&a.height<=30)
   const picked=[]
   for(let i=0;i<10;i++)picked.push(pool.splice(Math.floor(rand()*pool.length),1)[0].name)
   groups[kind]=picked.join('|')
 }
}
const manifest={}
for(const [kind,names] of Object.entries(groups))for(const species of names.split('|')){
 try{
 const item=list.find(a=>a.name===species&&a.kind===kind)
 if(!item)throw Error('missing')
 const recipe={species,seed:413,resolution:256}
 if(east) console.log(item.botanicalName,item.regions.join(','))
 if(kind==='tree')Object.assign(recipe,{height:10,radius:.18,branchCards:'crossed',cardLeaves:39,leafSize:.075})
 if(kind==='shrub')Object.assign(recipe,{height:1.55,branchCards:'crossed',cardLeaves:21})
 if(east){
   recipe.height=Math.min(item.height,kind==='tree'?11:2.6)
   if(kind==='tree')recipe.radius=recipe.height*.017
 }
 // Separate near atlas: individual leaves must not sample the branch-card texture.
 if(kind!=='grass'){
   const near={...recipe,branchCards:'off'}
   delete near.cardLeaves
   if(kind==='tree'){
     near.leafSize=east?(species==='Korean Pine'?.11:.075):nearScale[species]
     near.density=1.65
   }
   const bytes=Buffer.from(pack(gen(near),{profile:'game',count:1,system:'none',collision:'none'},{flutterHz:3}))
   fs.writeFileSync(path.join(dir,species+'-near.treegen'),bytes,{flag:'wx'})
 }
 const tree=gen(recipe)
 let b=Buffer.from(pack(tree,{profile:'mobile',count:3,system:'none',collision:'none'},{flutterHz:3}))
 // Cutout grasses: use TreeGen's three, two and one plane meshes.
 if(kind==='grass'){
   const full=Buffer.from(pack(tree,{profile:'full',count:1,system:'none',collision:'none'},{flutterHz:3}))
   const split=buf=>{
     const end=8+buf.readUInt32LE(4), header=JSON.parse(buf.slice(8,end))
     const start=end+header.materials.flatMap(m=>m.maps).reduce((n,t)=>n+4*t.width*t.height,0)
     return {header,start,end}
   }
   const m=split(b),f=split(full)
   if(!b.subarray(m.end,m.start).equals(full.subarray(f.end,f.start)))throw Error('grass atlas mismatch')
   const bytes=m.header.levels[0].parts.reduce((n,p)=>n+48*p.n+4*p.i,0)
   m.header.levels[0].parts=f.header.levels[0].parts
   const json=Buffer.from(JSON.stringify(m.header))
   b.writeUInt32LE(json.length,4)
   b=Buffer.concat([b.subarray(0,8),json,full.subarray(f.end),b.subarray(m.start+bytes)])
 }
 const h=JSON.parse(b.slice(8,8+b.readUInt32LE(4)))
 const counts=h.levels.map(l=>l.parts.reduce((n,p)=>n+p.i/3,0))
 console.log(species,h.height.toFixed(2),counts.join('/'),h.materials.map(m=>m.name).join(','))
 if(!(counts[0]>counts[1]&&counts[1]>counts[2]&&counts[2]>0))throw Error('invalid LOD')
 fs.writeFileSync(path.join(dir,species+'-413.treegen'),b,{flag:'wx'})
 manifest[species]=kind
 }catch(e){console.log(species,e.message);process.exitCode=1}
}
fs.writeFileSync(path.join(dir,'manifest.json'),JSON.stringify(manifest))

