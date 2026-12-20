import { ALL_FIGHTER_SPECS } from '../src/fighters/roster';
import { buildRosterFighter, validateRosterFighter } from '../src/fighters/roster/Factory';
let failures=0;
const start=Date.now();
for (const spec of ALL_FIGHTER_SPECS) {
  try {
    const def=buildRosterFighter(spec);
    const errors=validateRosterFighter(def);
    if(errors.length){failures++;console.log('ERR',spec.id,errors.slice(0,4));}
    else console.log('OK',spec.id,def.moves.size,def.clips.size,'ult',def.moves.get(def.ultimate)?.duration);
  } catch(e) { failures++; console.log('FAIL',spec.id,(e as Error).stack?.split('\n').slice(0,3).join(' | ')); }
}
console.log('failures',failures,'ms',Date.now()-start);
