import { EventBus } from '../src/core/Events';
import { Battle } from '../src/combat/Battle';
import { RYUJIN } from '../src/fighters/Ryujin';
import { SHIRO } from '../src/fighters/Shiro';
import { BTN } from '../src/input/InputFrame';
const empty={held:0,pressed:0,dirX:0,dirY:0};
const hold=(b:number)=>({held:b,pressed:0,dirX:b&BTN.Right?1:0,dirY:0});
const press=(b:number,h=0)=>({held:h|b,pressed:b,dirX:h&BTN.Right?1:0,dirY:0});
const battle=new Battle(new EventBus(),{seed:4242});
battle.startMatch(RYUJIN,SHIRO);
for(let i=0;i<110;i++) battle.update(empty,empty);
console.log('phase',battle.phase,'gap',battle.fighters[0].x,battle.fighters[1].x);
for(let i=0;i<100;i++){ battle.update(hold(BTN.Right),empty); if(i%20===0) console.log(i,'p1',battle.fighters[0].state,battle.fighters[0].x,battle.fighters[0].vx,'p2',battle.fighters[1].state,battle.fighters[1].x); }
console.log('after approach gap',battle.fighters[0].x,battle.fighters[1].x, 'facing', battle.fighters[0].facing);
battle.update(press(BTN.Light),empty);
for(let i=0;i<30;i++){ battle.update(empty,empty); const p=battle.fighters[0]; console.log(i,p.state,p.move?.id,p.moveTick,p.x,'opp',battle.fighters[1].state,battle.fighters[1].health); }
