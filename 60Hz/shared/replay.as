function replayPlayerType(tank)
{
   if(tank.username=="一代" || tank.username=="初代" || tank.username=="Hybrid" ||
      tank.username=="Hybrid Night2" || tank.username=="Rust Bot" ||
      tank.username=="chatgpt" || tank.username=="chatgpt1" || tank.username=="chatgpt2") { return "chatgpt"; }
   if(tank.AI!=undefined || tank.username=="Laika") { return "Laika"; }
   return "Human";
}
function replayStartRound()
{
   if(_root.game.tank0==undefined || _root.settingsPanelRequested) { return; }
   var grid=[];
   for(var x=0;x<_root.maze.length;x++)
   {
      grid[x]=[];
      for(var y=0;y<_root.maze[x].length;y++) { grid[x][y]=_root.maze[x][y].concat(); }
   }
   _root.localReplayRound={version:3,hz:60,startedAt:(new Date()).getTime(),mode:_root.chatgptMode,maze:grid,scale:_root.SCALE,
      players:[],frames:[],events:[],winner:-1,roundSize:_root.TANKS};
}
function replayProjectileSymbol(name)
{
   if(name.indexOf("bullet")==0) { return "bullet"; }
   if(name.indexOf("gatlingbullet")==0 || name.indexOf("gatlingBullet")==0) { return "gatlingBullet"; }
   if(name.indexOf("homing")==0 && name.indexOf("homingSmoke")!=0) { return "homingbullet"; }
   if(name.indexOf("fragfragment")==0) { return "fragbombfragment"; }
   if(name.indexOf("frag")==0) { return "fragbomb"; }
   if(name.indexOf("mine-")==0) { return "mine"; }
   if(name.indexOf("remote")==0 && name.indexOf("remoteSmoke")!=0) { return "rCMissile"; }
   if(name.indexOf("electricbullet")==0) { return "electricbullet"; }
   return "";
}
function replayReadProjectiles(parent, ox, oy, frame, scenery)
{
   for(var name in parent)
   {
      var laser=name.indexOf("laser")==0;
      var ray=name.indexOf("deathRay")==0;
      var crate=scenery && name.indexOf("crate")==0;
      var symbol=laser || ray || crate ? "" : replayProjectileSymbol(name);
      if(!laser && !ray && !crate && symbol=="") { continue; }
      var clip=parent[name];
      if(typeof clip!="movieclip" || !clip._visible) { continue; }
      if(crate)
      {
         frame[5].push([name,clip._x,clip._y,clip._rotation,clip._xscale,clip._yscale,
            clip._currentframe,clip.landed,clip.weapon]);
      }
      else if(laser || ray)
      {
         var points=laser ? clip.linePoints : clip.curvePoints;
         if(points.length>0)
         {
            var line=[clip._x+ox,clip._y+oy,laser ? clip.laserColor : clip.ownerColor,
               laser ? 2 : clip.rayThickness];
            if(ray) { line.push(0,0); }
            for(var i=0;i<points.length;i++) { line.push(points[i].x,points[i].y); }
            frame[4].push(line);
         }
      }
      else
      {
         frame[3].push([name,symbol,clip._x+ox,clip._y+oy,clip._rotation,clip._xscale,clip._yscale]);
      }
   }
}
function replayRecordFrame()
{
   var round=_root.localReplayRound;
   if(round==undefined || _root.game.tank0==undefined) { return; }
   var scene=_root.game;
   var frame=[scene._x,scene._y,[],[],[],[]];
   for(var i=0;i<round.roundSize;i++)
   {
      var tank=scene["tank"+i];
      if(round.players[i]==undefined)
      {
         round.players[i]={role:replayPlayerType(tank),name:tank.username,baseColor:tank.baseColor,
            turretColor:tank.turretColor};
      }
      var ai=tank.AI;
      if(ai.hzGeneration==1 && ai.hzCurrent!=undefined && ai.hzCurrent.remote==0)
      {
         if(frame[6]==undefined) { frame[6]=[null,null]; }
         frame[6][i]=[ai.botTick,ai.hzCurrent.id,ai.hzCurrent.reason,ai.hzCurrent.buttons,
             ai.modelControlMask(tank),ai.hzVeto==ai.hzCurrent.id];
      }
      frame[2].push([tank._x,tank._y,tank._rotation,tank.alive,tank.base._currentframe,
         tank.turret._currentframe,tank.bulletsFired,tank.currentWeapon]);
   }
   replayReadProjectiles(scene,0,0,frame);
   replayReadProjectiles(scene.mazebg,scene.mazebg._x,scene.mazebg._y,frame,true);
   round.frames.push(frame);
}
function replaySaveRound()
{
   var round=_root.localReplayRound;
   if(round==undefined) { return; }
   replayRecordFrame();
   for(var i=0;i<round.roundSize;i++)
   {
      if(_root.game["tank"+i].alive) { round.winner=i; }
   }
   _root.localReplayRound=undefined;
   if(_root.localReplayIndex!=undefined)
   {
      var number=_root.localReplayCount+1;
      var file=SharedObject.getLocal("round-"+number);
      file.data.round=round;
      if(file.flush()==false) { return; }
      _root.localReplayCount=number;
      _root.localReplayIndex.data.count=number;
      _root.localReplayIndex.data.summaries["r"+number]=replaySummarize(round);
      _root.localReplayIndex.flush();
   }
}
function replayPlaySound(key)
{
   if(!_root.soundOn) { return; }
   var ui=_root.replayControls;
   var sound=ui.sounds[key];
   if(sound==undefined)
   {
      sound=new Sound(ui);
      sound.attachSound(key);
      ui.sounds[key]=sound;
   }
   sound.start();
}

function replayStopSounds(ui)
{
   for(var key in ui.sounds) { ui.sounds[key].stop(key); }
}

function replaySoundForFire(weapon, after)
{
   switch(weapon)
   {
      case "laser": return "soundLaser";
      case "frag": return after=="bullet" ? "soundFragBomb" : "soundFragment";
      case "gatling": return "soundGatlingMotorStart";
      case "homing":
      case "remote": return "soundHomingFire";
      case "deathRay": return "soundDeathRayCharge";
      default: return "soundBullet";
   }
}

function replayRenderCrates(layer, crates, audible)
{
   if(crates==undefined) { return; }
   var shown={};
   for(var i=0;i<crates.length;i++)
   {
      var record=crates[i];
      var id="r"+record[0];
      var crate=layer[id];
      if(crate==undefined)
      {
         crate=layer.attachMovie("crate",id,layer.getNextHighestDepth());
         if(audible) { replayPlaySound("crateSpawn"); }
      }
      if(audible && record[7] && !crate.replayLanded) { replayPlaySound("soundCrateLand"); }
      crate.replayLanded=record[7];
      crate._x=record[1];
      crate._y=record[2];
      crate._rotation=record[3];
      crate._xscale=record[4];
      crate._yscale=record[5];
      if(crate._currentframe!=record[6]) { crate.gotoAndStop(record[6]); }
      shown[id]=true;
   }
   for(var id in layer)
   {
      if(typeof layer[id]=="movieclip" && !shown[id]) { layer[id].removeMovieClip(); }
   }
}

function replayRenderFrame(index, audible)
{
   var round=_root.localPlaybackRound;
   var frame=round.frames[index];
   var scene=_root.game;
   if(frame==undefined) { return; }
   scene._x=frame[0];
   scene._y=frame[1];
   var previous=round.frames[index-1];
   var ui=_root.replayControls;
   replayRenderCrates(scene.mazebg.replayCrates,frame[5],audible);
   for(var i=0;i<round.roundSize;i++)
   {
      var tank=scene["replayTank"+i];
      var state=frame[2][i];
      tank._x=state[0];
      tank._y=state[1];
      tank._rotation=state[2];
      tank._visible=state[3];
      tank.base.gotoAndStop(state[4]);
      tank.turret.gotoAndStop(state[5]);
      (new Color(tank.base.background)).setRGB(round.players[i].baseColor);
      (new Color(tank.turret.background)).setRGB(round.players[i].turretColor);
      if(audible && previous!=undefined && previous[2][i][7]=="bullet" && state[7]!="bullet") { replayPlaySound("load"); }
      if(ui.rayStart[i]!=undefined && index>=ui.rayStart[i])
      {
         if(!state[3] || state[7]!="deathRay") { ui.rayStart[i]=undefined; }
         else if(frame[4].length>0)
         {
            if(audible) { replayPlaySound("soundDeathRayFire"); }
            ui.rayStart[i]=undefined;
         }
      }
   }
   var sprites=scene.replayProjectiles;
   var shown={};
   var bounced=false;
   var burst=false;
   for(var j=0;j<frame[3].length;j++)
   {
      var shot=frame[3][j];
      var name="r"+shot[0];
      var sprite=sprites[name];
      if(sprite==undefined)
      {
         sprite=sprites.attachMovie(shot[1],name,sprites.getNextHighestDepth());
         if(shot[1]=="gatlingBullet") { burst=true; }
      }
      if(shot[1]=="bullet" || shot[1]=="gatlingBullet")
      {
         if(sprite.replayFrame==index-1)
         {
            var dx=shot[2]-sprite._x;
            var dy=shot[3]-sprite._y;
            if(Math.abs(dx)>0.16)
            {
               if(dx*sprite.replayDX<0) { bounced=true; }
               sprite.replayDX=dx;
            }
            if(Math.abs(dy)>0.16)
            {
               if(dy*sprite.replayDY<0) { bounced=true; }
               sprite.replayDY=dy;
            }
         }
         else { sprite.replayDX=sprite.replayDY=0; }
         sprite.replayFrame=index;
      }
      sprite._x=shot[2];
      sprite._y=shot[3];
      sprite._rotation=shot[4];
      sprite._xscale=shot[5];
      sprite._yscale=shot[6];
      shown[name]=true;
   }
   if(audible && burst) { replayPlaySound("soundGatlingShot"); }
   if(audible && bounced) { replayPlaySound("pingpong"); }
   for(var name in sprites)
   {
      if(typeof sprites[name]=="movieclip" && !shown[name]) { sprites[name].removeMovieClip(); }
   }
   var beams=scene.replayBeams;
   beams.clear();
   for(var j=0;j<frame[4].length;j++)
   {
      var line=frame[4][j];
      beams.lineStyle(line[3]*round.scale/50,line[2],100);
      beams.moveTo(line[0]+line[4],line[1]+line[5]);
      for(var k=6;k<line.length;k+=2) { beams.lineTo(line[0]+line[k],line[1]+line[k+1]); }
   }
   _root.replayControls.clock.text=(Math.floor(index/6)/10)+" / "+(Math.ceil(round.frames.length/6)/10)+" s";
   while(_root.localReplayEventCursor < round.events.length && round.events[_root.localReplayEventCursor][0]<=index)
   {
      var event=round.events[_root.localReplayEventCursor++];
      if(event[1]=="fire")
      {
         ui.event.text=replayNamedPlayer(round,event[2])+" fired "+event[3];
         if(event[3]=="deathRay") { ui.rayStart[event[2]]=event[0]+_root.DEATHRAYWARMUPTIME-1; }
         if(audible)
         {
            var firingFrame=round.frames[event[0]];
            replayPlaySound(replaySoundForFire(event[3],firingFrame[2][event[2]][7]));
         }
      }
      else if(event[1]=="hit")
      {
         ui.event.text=replayNamedPlayer(round,event[2])+" hit "+replayNamedPlayer(round,event[3]);
         if(audible) { replayPlaySound("explosion5"); replayPlaySound("explosion3"); }
      }
   }
}
function replayResetPlayback()
{
   replayStopSounds(_root.replayControls);
   _root.replayControls.rayStart=[];
   _root.localReplayFrame=0;
   _root.localReplayEventCursor=0;
   _root.replayControls.event.text="";
   _root.localReplayPaused=false;
   _root.replayControls.pause.caption.text="Pause";
   replayRenderFrame(0,true);
}

function replaySetLabel(field,value,size,bold)
{
   field.text=value;
   var style=new TextFormat("Microsoft YaHei",size,0x202020,bold);
   field.setTextFormat(style);
   while(size>9 && field.textWidth+5>field._width)
   {
      style.size=--size;
      field.setTextFormat(style);
   }
}
function replayControlButton(name, label, x, release)
{
   var ui=_root.replayControls;
   var button=ui.createEmptyMovieClip(name,ui.getNextHighestDepth());
   button._x=x;
   button._y=27;
   button.buttonWidth=82;
   button.createTextField("caption",1,0,5,82,22);
   button.caption.selectable=false;
   var font=new TextFormat("_sans",13,0x202020,true);
   font.align="center";
   button.caption.setNewTextFormat(font);
   button.caption.text=label;
   paintLocalButton(button,0xffffff,0x202020);
   button.onRollOver=function() { _root.paintLocalButton(this,0xe1f4ee,0x12382f); };
   button.onRollOut=function() { _root.paintLocalButton(this,0xffffff,0x202020); };
   button.onPress=function() { _root.paintLocalButton(this,0x12685d,0xffffff); };
   button.onReleaseOutside=button.onRollOut;
   button.onRelease=release;
}
function replayOpen(round, number)
{
   if(round==undefined) { return; }
   _root.localPlaybackRound=round;
   _root.onEnterFrame=undefined;
   _root.frozen=true;
   _root.cleanUpBattle();
   _root.replayControls.removeMovieClip();
   _root.game=_root.createEmptyMovieClip("game",0);
   drawMaze(round.maze,round.scale);
   _root.game.mazebg.createEmptyMovieClip("replayCrates",_root.game.mazebg.getNextHighestDepth());
   for(var i=0;i<3;i++) { _root["player"+(i+1)+"ScoreBoard"]._visible=false; }
   for(var i=0;i<round.roundSize;i++)
   {
      var tank=_root.game.attachMovie("gameTank","replayTank"+i,_root.game.getNextHighestDepth());
      tank._xscale=tank._yscale=0.55*round.scale;
      tank.baseColor=round.players[i].baseColor;
      tank.turretColor=round.players[i].turretColor;
      tank.mouseTank=false;
   }
   _root.game.createEmptyMovieClip("replayProjectiles",_root.game.getNextHighestDepth());
   _root.game.createEmptyMovieClip("replayBeams",_root.game.getNextHighestDepth());
   var ui=_root.createEmptyMovieClip("replayControls",_root.getNextHighestDepth());
   ui._y=425;
   ui.sounds={};
   ui.rayStart=[];
   ui.createTextField("summary",1,86,1,355,23);
   var legacyCrates=round.frames[0][5]==undefined;
   ui.createTextField("result",2,444,1,legacyCrates ? 144 : 198,23);
   ui.createTextField("clock",3,281,31,100,20);
   ui.createTextField("event",4,384,31,172,20);
   if(legacyCrates)
   {
      ui.createTextField("crateNote",5,592,5,108,18);
      replaySetLabel(ui.crateNote,"Crates unrecorded",10,false);
      ui.crateNote.selectable=false;
   }
   var labels=[];
   for(var i=0;i<round.roundSize;i++) { labels.push(replayNamedPlayer(round,i)); }
   var result=round.winner>=0 ? "Winner: "+replayNamedPlayer(round,round.winner) : "Draw";
   replaySetLabel(ui.summary,"Replay "+number+"   "+labels.join(" vs "),15,true);
   replaySetLabel(ui.result,result,15,true);
   ui.clock.setNewTextFormat(new TextFormat("_sans",12,0x202020));
   ui.event.setNewTextFormat(new TextFormat("Microsoft YaHei",11,0x202020));
   ui.summary.selectable=ui.result.selectable=ui.clock.selectable=ui.event.selectable=false;
   replayControlButton("pause","Pause",86,function()
   {
      if(_root.localReplayFrame+1>=_root.localPlaybackRound.frames.length) { _root.replayResetPlayback(); return; }
      _root.localReplayPaused=!_root.localReplayPaused;
      if(_root.localReplayPaused) { _root.replayStopSounds(_root.replayControls); }
      this.caption.text=_root.localReplayPaused ? "Play" : "Pause";
   });
   replayControlButton("restart","Restart",183,function() { _root.replayResetPlayback(); });
   replayControlButton("archive","List",562,function()
   {
      _root.reopenReplayArchive=true;
      _root.btn_menu.onRelease();
   });
   replayResetPlayback();
   ui.onUnload=function() { _root.replayStopSounds(this); };
   ui.onEnterFrame=function()
   {
      if(this.soundWasOn && !_root.soundOn) { _root.replayStopSounds(this); }
      this.soundWasOn=_root.soundOn;
      if(_root.localReplayPaused) { return; }
      if(_root.localReplayFrame+1>=_root.localPlaybackRound.frames.length)
      {
         _root.localReplayPaused=true;
         this.pause.caption.text="Play";
         return;
      }
      _root.localReplayFrame++;
      _root.replayRenderFrame(_root.localReplayFrame,true);
   };
}

if(_root.chatgptMode=="replay")
{
   replayOpen(_root.localPlaybackSelection,_root.localPlaybackNumber);
   _root.localPlaybackSelection=undefined;
}
else
{
   var replayOriginalSetup=setupBattle;
   setupBattle=function() { replayOriginalSetup(); replayStartRound(); };
   var replayOriginalFire=fireWeapon;
   fireWeapon=function(owner,weapon)
   {
      var round=_root.localReplayRound;
      if(round!=undefined) { round.events.push([round.frames.length,"fire",owner.playerNumber,weapon,owner.bulletsFired]); }
      replayOriginalFire(owner,weapon);
   };
   var replayOriginalHit=registerHit;
   registerHit=function(owner,victim)
   {
      var round=_root.localReplayRound;
      if(round!=undefined) { round.events.push([round.frames.length,"hit",owner.playerNumber,victim.playerNumber]); }
      replayOriginalHit(owner,victim);
   };
   var replayOriginalPoints=assignPoints;
   assignPoints=function() { replayOriginalPoints(); replaySaveRound(); };
   var replayOriginalFrame=_root.onEnterFrame;
   _root.onEnterFrame=function() { replayOriginalFrame(); if(!_root.frozen) { replayRecordFrame(); } };
   replayStartRound();
}
