function replayPlayerType(tank)
{
   if(tank.username=="一代" || tank.username=="初代" || tank.username=="Hybrid" ||
      tank.username=="Hybrid Night2" || tank.username=="Rust Bot" || tank.username=="Dot") { return "LocalAI"; }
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
   _root.localReplayRound={version:3,hz:60,startedAt:(new Date()).getTime(),mode:_root.localMatchMode,maze:grid,scale:_root.SCALE,
      players:[],frames:[],events:[],winner:-1,roundSize:_root.TANKS};
   var l=_root.league;
   if(l.recordGen1)
   {
      var r=_root.localReplayRound;
      r.leagueGame=l.n+1;
      r.leagueTotal=l.total;
      r.leagueStartedAt=l.startedAt;
      r.leagueMap=l.mapIndex+1;
      r.spawnSide=l.n%2;
      r.gen1Side=l.pair[0]==0 ? 0 : 1;
      r.bulletsOnly=l.bulletsOnly;
      r.mode=l.pair[0]==2 ? "watch" : "self";
   }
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
      if(round.leagueGame>0)
      {
         round.players[i].name=_root.league.names[_root.league.pair[i]];
         round.players[i].role=_root.league.pair[i]==2 ? "Laika" : "LocalAI";
         if(frame[7]==undefined) { frame[6]=[null,null]; frame[7]=[]; }
         var keys=(tank.forward ? 1 : 0)+(tank.backup ? 2 : 0)+(tank.turnLeft ? 4 : 0)+(tank.turnRight ? 8 : 0)+(tank.fire ? 16 : 0);
         frame[7][i]=[keys,tank.triggerReleased,tank.hitSomething,tank.currentEquipment];
      }
      var ai=tank.AI;
      if(ai.hzGeneration!=undefined && tank.alive && ai.hzCurrent!=undefined && ai.hzCurrent.remote==0)
      {
         if(frame[6]==undefined) { frame[6]=[null,null]; }
         frame[6][i]=[ai.botTick,ai.hzCurrent.id,ai.hzCurrent.reason,ai.hzCurrent.buttons,
             ai.modelControlMask(tank),false,0,ai.hzGeneration];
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
   if(round==undefined) { return false; }
   replayRecordFrame();
   for(var i=0;i<round.roundSize;i++)
   {
      if(_root.game["tank"+i].alive) { round.winner=i; }
   }
   if(round.leagueGame>0 && _root.game.tank0.alive==_root.game.tank1.alive) { round.winner=-1; }
   _root.localReplayRound=undefined;
   if(_root.localReplayIndex!=undefined)
   {
      var number=_root.localReplayCount+1;
      var file=SharedObject.getLocal("round-"+number);
      file.data.round=round;
      if(file.flush()==false) { return false; }
      _root.localReplayCount=number;
      _root.localReplayIndex.data.count=number;
      _root.localReplayIndex.data.summaries["r"+number]=replaySummarize(round);
      return _root.localReplayIndex.flush()!=false;
   }
   return false;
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
   var title=round.leagueGame>0 ? "评分对局 "+round.leagueGame+"/"+(round.leagueTotal || 150)+" · 图"+round.leagueMap : "Replay "+number;
   var colors=[];
   for(var k=0;k<round.roundSize;k++) { colors.push(round.players[k].baseColor); }
   var prefix=title+"   ";
   replaySetLabel(ui.summary,prefix+replayLegend(labels,colors),15,true);
   replayTint(ui.summary,prefix.length,colors);
   replaySetLabel(ui.result,result,15,true);
   if(round.winner>=0) { ui.result.textColor=replayInk(colors[round.winner]); }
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
         if(_root.reviewOpened && _root.verifyPlayback=="yes")
         {
            var proof=SharedObject.getLocal("verified-"+_root.localPlaybackNumber);
            proof.data.frames=_root.localReplayFrame+1;
            proof.data.events=_root.localPlaybackRound.events.length;
            proof.data.winner=_root.localPlaybackRound.winner;
            proof.flush();
         }
         this.pause.caption.text="Play";
         if(!_root.reviewOpened)
         {
            this.onEnterFrame=undefined;
            _root.reopenReplayArchive=true;
            _root.retrySelection=undefined;
            _root.btn_menu.onRelease();
         }
         return;
      }
      _root.localReplayFrame++;
      _root.replayRenderFrame(_root.localReplayFrame,true);
   };
}

if(_root.localMatchMode=="replay")
{
   replayOpen(_root.localPlaybackSelection,_root.localPlaybackNumber);
   _root.localPlaybackSelection=undefined;
}
else if(_root.league!=undefined)
{
   var series=_root.league;
   var units=[_root.game.tank0,_root.game.tank1];
   var duplicate=false;
   if(series.maps[series.mapIndex]==undefined)
   {
      var grid=[]; var spawn=[];
      for(var x=0;x<_root.maze.length;x++)
      {
         grid[x]=[];
         for(var y=0;y<_root.maze[x].length;y++) { grid[x][y]=_root.maze[x][y].concat(); }
      }
      for(var i=0;i<2;i++) { spawn.push([units[i]._x,units[i]._y,units[i]._rotation]); }
      var key=grid.join(";");
      for(i=0;i<series.maps.length;i++) { if(series.maps[i].key==key) { duplicate=true; } }
      if(!duplicate)
      {
         series.maps.push({grid:grid,scale:_root.SCALE,start:spawn,key:key});
         if(!_root.checkpointLeague(series)) { series.saveFailed=true; }
      }
   }
   var bar=_root.createEmptyMovieClip("replayControls",_root.getNextHighestDepth());
   _root.player1ScoreBoard._x=126;
   _root.player2ScoreBoard._x=606;
   bar._x=10;
   bar._y=445;
   replayArchiveText(bar,"progress","评分 "+(series.n+1)+" / "+series.total+"    地图 "+(series.mapIndex+1)+" / "+series.mapCount,251,-18,190,12,0x12685d,true);
   replayArchiveButton(bar,"cancel","保存退出",series.mapIndex>0 ? 342 : 294,0,function()
   {
      _root.onEnterFrame=undefined;
      _root.league.advance=false;
      _root.btn_menu.onRelease();
   });
   if(series.mapIndex>0)
   {
      var scores=SharedObject.getLocal("league-v1").data.result.split("|");
      var results=ratingBox(bar,"standings",210,-360,252,244,0xffffff);
      ratingText(results,"title","累计排名    前 "+series.mapIndex+" 张图",12,9,226,15,0x006855,true,false);
      for(var r=1;r<scores.length;r++)
      {
         var row=scores[r].split(",");
         ratingText(results,"name"+r,row[12]+"    "+series.names[Number(row[0])],12,12+r*28,157,14,0x20363b,true,false);
         ratingText(results,"score"+r,row[4],171,12+r*28,70,14,0x006855,true,true);
      }
      results._visible=false;
      replayArchiveButton(bar,"ranking","累计评分",246,0,function()
      {
         var panel=this._parent.standings;
         panel._visible=!panel._visible;
      });
   }
   var owners=[-1,-1];
   var saveLeague=series.recordGen1 && !duplicate;
   if(saveLeague)
   {
      replayStartRound();
      var leagueFire=fireWeapon;
      fireWeapon=function(owner,weapon)
      {
         var round=_root.localReplayRound;
         if(round!=undefined) { round.events.push([round.frames.length,"fire",owner.playerNumber,weapon,owner.bulletsFired]); }
         leagueFire(owner,weapon);
      };
   }
   registerHit=function(owner,victim)
   {
      owners[victim.playerNumber]=owner.playerNumber;
      var round=_root.localReplayRound;
      if(round!=undefined) { round.events.push([round.frames.length,"hit",owner.playerNumber,victim.playerNumber]); }
   };
   assignPoints=function() { _root.rematch.done=true; };
   var playFrame=_root.onEnterFrame;
   var leagueTicks=0;
   // Leave the native frame-53 timer, crate limit and cell selection intact.
   // The 25 Hz human vs Laika branch only restricts the weapon pool.
   // Scope the override to spawning so cancelling cannot change normal games.
   if(!series.bulletsOnly)
   {
      var leagueSpawn=spawnCrate;
      spawnCrate=function(pos,scale)
      {
         var saved=_root.settingsActiveWeapons;
         _root.settingsActiveWeapons=["laser"];
         leagueSpawn(pos,scale);
         _root.settingsActiveWeapons=saved;
      };
   }
   _root.onEnterFrame=function()
   {
      playFrame();
      if(series.saveFailed) { _root.onEnterFrame=undefined; series.advance=false; _root.btn_menu.onRelease(); return; }
      leagueTicks++;
      if(!_root.rematch.done && leagueTicks<3600 && !duplicate)
      {
         if(saveLeague && !_root.frozen) { replayRecordFrame(); }
         return;
      }
      _root.unsentRoundsCompleted=0;
      _root.onEnterFrame=undefined;
      series.advance=true;
      if(!duplicate)
      {
         for(var i=0;i<2;i++)
         {
            var ai=units[i].AI;
            var id=series.pair[i];
            if(!(id==2 ? ai.hzNativeTick>0 : ai.hzLastOK>0))
            {
               _root.leagueNotice=series.names[id]+" 未响应，评分已停止";
               series.advance=false;
            }
         }
         if(series.advance && saveLeague)
         {
            _root.localReplayRound.leagueTicks=leagueTicks;
            _root.localReplayRound.timedOut=!_root.rematch.done;
            if(!replaySaveRound())
            {
               _root.leagueNotice="评分回放保存失败，评分已停止，请检查可用空间";
               series.advance=false;
            }
         }
         if(series.advance)
         {
            for(i=0;i<2;i++)
            {
               var a=series.stats[series.pair[i]];
               if(units[i].alive==units[1-i].alive) { a.d++; }
               else if(units[i].alive) { a.w++; }
               a.versus[series.pair[1-i]]+=units[i].alive==units[1-i].alive ? 1 : (units[i].alive ? 2 : 0);
               if(units[i].alive) { a.s++; }
               if(owners[1-i]==i) { a.h++; }
               if(owners[i]==i) { a.self++; }
            }
            series.n++;
            if(!_root.checkpointLeague(series) || series.n==series.total) { series.advance=false; }
         }
      }
      _root.btn_menu.onRelease();
   };
}


else if(_root.rematch!=undefined)
{
   // Skip recording and native score/statistics handlers, including the next-round timer.
   registerHit=function(owner,victim) {};

   var bar=_root.createEmptyMovieClip("replayControls",_root.getNextHighestDepth());
   // Keep native names and scores outside the central action area.
   _root.player1ScoreBoard._x=126;
   _root.player2ScoreBoard._x=606;
   bar._x=10;
   bar._y=445;
   replayArchiveButton(bar,"again","再打一次",254,0,function()
   {
      _root.retrySelection={number:_root.rematch.number,rank:_root.rematch.rank};
      _root.btn_menu.onRelease();
   });
   replayArchiveButton(bar,"list","返回列表",354,0,function()
   {
      _root.reopenReplayArchive=true;
      _root.btn_menu.onRelease();
   });
   var retryRound=_root.rematch.round;
   var retryNames=[]; var retryColors=[];
   for(var ri=0;ri<retryRound.roundSize;ri++)
   {
      retryNames.push(replayNamedPlayer(retryRound,ri));
      retryColors.push(retryRound.players[ri].baseColor);
   }
   var retryTitle=replayLegend(retryNames,retryColors);
   var status=replayArchiveText(bar,"status","",156,-25,380,13,0x12685d,true);
   var centered=new TextFormat("Microsoft YaHei",13,0x12685d,true);
   centered.align="center";
   status.setNewTextFormat(centered);
   status.text=retryTitle+"    重打中 · 不保存";
   status.setTextFormat(centered);
   replayTint(status,0,retryColors,retryTitle);
   assignPoints=function()
   {
      var winner=_root.game.tank0.alive ? 0 : (_root.game.tank1.alive ? 1 : -1);
      _root.rematch.done=true;
      var field=_root.replayControls.status;
      field.text=retryTitle+"    "+(winner<0 ? "平局" : replayNamedPlayer(_root.rematch.round,winner)+" 获胜");
      field.setTextFormat(centered);
      replayTint(field,0,retryColors,retryTitle);
      Mouse.show();
   };
   var rematchFrame=_root.onEnterFrame;
   _root.onEnterFrame=function()
   {
      if(_root.rematch.done) { return; }
      rematchFrame();
      if(_root.rematch.done)
      {
         _root.unsentRoundsCompleted=0;
         _root.onEnterFrame=undefined;
      }
   };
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
