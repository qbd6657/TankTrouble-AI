// Called by the native fire hook AFTER attemptToMove, before ammo and replay events.
// Bound the main-thread work to one near-wall trace, never an angle search.
function hzClearLaunch(x,y,heading,enemy)
{
   var s=_root.SCALE;
   var angle=(heading-90)*3.141593/180;
   var dx=Math.cos(angle);
   var dy=Math.sin(angle);
   var steps=_root.BULLETHITCHECKINTERVALS;
   var speed=_root.BULLETSPEED*s/(50*steps);
   var p={x:x+dx*s*4.5/16,y:y+dy*s*4.5/16,vx:dx*speed,vy:dy*speed};
   var reflected=false;
   for(var i=1;i<=32;i++)
   {
      _root.tacticsAdvanceProjectile(p,steps);
      if(p.vx*dx+p.vy*dy<0) { reflected=true; }
      var rx=p.x-x;
      var ry=p.y-y;
      if(reflected && rx*rx+ry*ry<0.115*s*s) { return false; }
      var ex=p.x-enemy.x;
      var ey=p.y-enemy.y;
      if(!reflected && ex*ex+ey*ey<0.0256*s*s) { return true; }
      if(!reflected && i>=17) { break; }
   }
   return true;
}
function hzExactAim(actual,planned)
{
   return Math.abs((actual-planned+540)%360-180)<0.0001;
}
if(_root.localMatchMode!="replay")
{
   var hzFireAccepted=fireWeapon;
   fireWeapon=function(owner,weapon)
   {
      var ai=owner.AI;
      if(ai.hzGeneration==1 && ai.hzAimTick==ai.botTick && ai.hzAimTick>0)
      {
         var target=ai.hzFrame.centers[1-owner.playerNumber];
         if(!hzExactAim(owner._rotation,ai.hzAim) ||
            (weapon=="bullet" && !hzClearLaunch(owner._x,owner._y,owner._rotation,target)))
         {
            ai.hzVeto=ai.hzFired;
            owner.fire=false;
            owner.triggerReleased=true;
            if(_root.modelOpponent) { owner.modelAppliedControls=owner.modelAppliedControls&15; }
            return;
         }
      }
      hzFireAccepted(owner,weapon);
   };
}
