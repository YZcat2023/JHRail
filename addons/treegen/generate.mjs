import {createTree,speciesCatalog} from './src/index.js'
import {enginePack} from './editor/engine-pack.js'
import {writeFileSync} from 'node:fs'
const [path,species,seed,height,radius] = process.argv.slice(2)
if(path === '--list'){ console.log(speciesCatalog.filter(s=>s.kind==='tree').map(s=>s.name).join('\n')); process.exit(0) }
const tree = createTree({species,seed:+seed,height:+height,radius:+radius,resolution:256})
const bytes = enginePack(tree,{profile:'mobile',count:3,system:'none',collision:'branches'},{flutterHz:3})
writeFileSync(path,bytes,{flag:'wx'})


