// Publish the settled world before the next movement step. Ruffle delivers
// XMLSocket callbacks between updates. Never spin, block or advance physics here.
function hzPublish()
{
   var scene=_root.game;
   if(_root.frozen || _root.rematch.done || scene.tank0==undefined || scene.tank1==undefined) { return; }
   var prior=scene.hzSharedFrame;
   if(prior!=undefined && prior.time==_root.tacticsFrame && prior.maze==_root.maze) { return; }
   var tick=prior!=undefined && prior.maze==_root.maze ? prior.id+1 : 1;
   var frame={time:_root.tacticsFrame,id:tick,maze:_root.maze,world:hzWorld(scene)};
   scene.hzSharedFrame=frame;
   // Build and send before any current-step controls are visible to either side.
   for(var k=0;k<2;k++)
   {
      var tank=scene["tank"+((tick+k)%2)];
      var ai=tank.AI;
      if(!tank.alive || ai.myMaze==undefined) { continue; }
      if(ai.hzNativeStep!=undefined) { ai.hzNativeStep(tick); }
      else if(ai.hzOffer!=undefined) { ai.hzOffer(frame); }
   }
}
if(_root.localMatchMode=="self" || _root.localMatchMode=="watch" || _root.localMatchMode=="human")
{
   // Native movement, trigger latch, ammo and collision rules are authoritative.
   // Record Gen1's receipt only when native fire actually ran.
   var hzFireAccepted=fireWeapon;
   fireWeapon=function(owner,weapon)
   {
      var ai=owner.AI;
      hzFireAccepted(owner,weapon);
      if(weapon=="bullet" && ai.hzGeneration==1 && ai.hzFired==ai.botTick && ai.botTick>0)
      {
         ai.hzAccepted=ai.botTick;
      }
   };
   // Let the player service socket callbacks between physics updates.
   // This timer never advances the simulation or waits for a worker.
   if(_root.hzPump!=undefined) { clearInterval(_root.hzPump); }
   _root.hzPump=setInterval(function() {},8);
   var hzFinishStep=_root.onEnterFrame;
   _root.onEnterFrame=function()
   {
      hzFinishStep();
      if(_root.onEnterFrame!=undefined && !_root.rematch.done) { hzPublish(); }
   };
}

