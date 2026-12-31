// Run from the project root: node tools/treegen_preview.cjs output-directory
const fs=require('node:fs')
const path=require('node:path')
// TreeGen 2.33.1 bundles the catalogue and engine exporter inside its CLI.
const source=fs.readFileSync('addons/treegen/core.cjs','utf8')
const end=source.lastIndexOf('var aI=require')
if(end<0) throw Error('Review TreeGen bundle version')
const {gen,pack}=new Function('require',source.slice(0,end)+';return {gen:nO,pack:eI}')(require)
const current=['Siberian Elm','White Poplar','Black Locust','Golden Ash','Scots Pine']
function model(species){
  const route=current.includes(species)
  const recipe={species,seed:413,resolution:256}
  if(route) Object.assign(recipe,{height:10,radius:.18})
  if(route) Object.assign(recipe,{branchCards:'crossed',cardLeaves:39,leafSize:.075})
  return Buffer.from(pack(gen(recipe),{profile:'mobile',count:3,system:'none',collision:'branches'},{flutterHz:3}))
}
if(process.argv[2]){
  for(const name of current) fs.writeFileSync(path.join(process.argv[2],name+'-413.treegen'),model(name),{flag:'wx'})
}else throw Error('Specify a new output directory')
