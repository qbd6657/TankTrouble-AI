var nativeMissileFrame=onEnterFrame;
onEnterFrame=function()
{
   var tank=this.owner;
   if(!_root.frozen && tank.alive && tank.AI.botRemoteSteer!=undefined)
   {
      var left=tank.KEYTURNLEFT;
      var right=tank.KEYTURNRIGHT;
      _root.syncBegin25();
      var direction=this.syncStamp25==_root.tacticsFrame ? this.syncTurn25 : 0;
      this._rotation+=direction*this.turnSpeed;
      tank.KEYTURNLEFT=-1;
      tank.KEYTURNRIGHT=-1;
      nativeMissileFrame();
      tank.KEYTURNLEFT=left;
      tank.KEYTURNRIGHT=right;
      return;
   }
   nativeMissileFrame();
};
