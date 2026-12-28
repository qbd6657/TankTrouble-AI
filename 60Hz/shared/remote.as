var nativeMissileFrame=onEnterFrame;
onEnterFrame=function()
{
   var tank=this.owner;
   if(!_root.frozen && tank.alive && tank.AI.botRemoteSteer!=undefined)
   {
      var left=tank.KEYTURNLEFT;
      var right=tank.KEYTURNRIGHT;
      var direction=tank.AI.botRemoteSteer(this);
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
