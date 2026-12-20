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
for(let i=0;i<90;i++){ battle.update(hold(BTN.Right),hold(BTN.Block)); }
console.log('pre attack p1',battle.fighters[0].x,battle.fighters[0].state,'p2',battle.fighters[1].x,battle.fighters[1].state,'blockTicks',battle.fighters[1].blockTicks, 'health',battle.fighters[1].health);
battle.update(press(BTN.Light),hold(BTN.Block));
for(let i=0;i<12;i++){ battle.update(empty,hold(BTN.Block)); const a=battle.fighters[0],d=battle.fighters[1]; console.log(i,'a',a.state,a.move?.id,a.moveTick,a.x,'d',d.state,'bt',d.blockTicks,'guard',d.guard.toFixed(1),'hp',d.health,'hitstop',battle.hitstopTicks); }
