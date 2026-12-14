// Joint drive, steering and trigger selection in an exposed duel.
// Evaluate the same end-of-tick pose that attemptToMove gives to fireWeapon.
function botDuel(enemy,original)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      original.pocket!=undefined || botPocketCommands.length>0 || botDecision=="avoid-crate" ||
      original.fire || botDecision=="evade" || botDecision=="pickup" || _root.tacticsShieldActive(enemy)) { return undefined; }
   var remain=_root.settingsMaxBullets-myTank.bulletsFired;
   if(remain>1) { return undefined; }
   var here=botCurrentPose();
   var s=_root.SCALE;
   var x=enemy._x-here.x;
   var y=enemy._y-here.y;
   var range=Math.sqrt(x*x+y*y)/s;
   if(range>2.65 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return undefined; }
   var loaded=remain>0 && myTank.triggerReleased && _root.weaponReady(myTank,"bullet");
   var danger=_root.weaponReady(enemy,"bullet");
   if(!danger) { return undefined; }
   var theta=(enemy._rotation-90)*Math.PI/180;
   var ux=Math.cos(theta);
   var uy=Math.sin(theta);
   var flight=Math.max(1,Math.ceil((range-0.43)*50/_root.BULLETSPEED));
   var target=botEnemyTrack(enemy,flight+1)[flight];
   var required=botSafety(botTracks,original.move,original.turn,2,7);
   if(required<1.12) { return undefined; }
   var floor=Math.max(1.12,Math.min(1.95,required)-0.04);
   var best;
   var high=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var same=move==original.move && turn==original.turn;
         var next=botDrivePose(here,move,turn);
         if(next.blocked) { continue; }
         var dx=(enemy._x-next.x)/s;
         var dy=(enemy._y-next.y)/s;
         var gap=Math.sqrt(dx*dx+dy*dy);
         var error=Math.abs(botDifference(botBearing(target.x-next.x,target.y-next.y),next.angle*180/Math.PI+90));
         var ang=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation));
         var behind=error>65 || remain==0 || remain==1 && flight>10;
         var score=(same ? 0.58 : 0)-botControlCost(move,turn)*0.76;
         score-=Math.min(120,error)*0.076;
         var cross=Math.abs(dx*uy-dy*ux);
         var exposed=ang<35 && cross<0.35;
         if(ang<55) { score+=Math.min(0.4,cross)*4.5; }
         score+=(gap-range)*(behind || exposed ? 22 : 5);
         if(gap<0.88 && (behind || exposed)) { score-=4*(0.88-gap); }
         var act={move:move,turn:turn,fire:false,direct:true};
         var shoot=loaded && (botCooldown==0 || flight<=10) && error<28;

         if(score+1+(shoot ? 14 : 0)<high) { continue; }
         if(!same && (!botHasPivot(next) || botGuardCrates(enemy,act,required,true)!=act)) { continue; }
         if(shoot && botConfirmShot(enemy,act))
         {
            act.fire=act.confirmed=true;
            score+=14;
         }
         if(score+1<high) { continue; }
         var margin=same ? required : botSafety(botTracks,move,turn,2,7,floor);
         if(margin<floor) { continue; }
         score+=Math.min(2.5,margin)*0.4;
         if(score>high) { best=act; high=score; }
      }
   }
   if(best==undefined) { return undefined; }
   if(best.move!=original.move || best.turn!=original.turn) { botManeuver=[]; }
   if(best.fire) { botDecision="attack"; }
   return best;
}


// With the final slot, require both a continuing target and a braking target
// to intersect the same shot before committing to the long reload.
function botLastRound(enemy,pose,delay)
{
   var ray={checked:0,wall:Infinity};
   return botDirectImpact(enemy,pose,botEnemyPaceTrack(enemy,12+delay,1),delay,12,ray)>0 &&
      botDirectImpact(enemy,pose,botEnemyPaceTrack(enemy,12+delay,0.35),delay,12,ray)>0;
}
