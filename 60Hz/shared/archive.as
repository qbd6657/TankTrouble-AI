function replayNamedPlayer(round, index)
{
   var player=round.players[index];
   var role=player.role;
   if(role=="Human") { return "Human "+(index+1); }
   if(role=="Laika") { return role; }
   // Older local controllers used a different role. Prefer their saved display name.
   return player.name!=undefined && player.name!="" ? player.name : "LocalAI";
}

// Keep the saved matchup plain for rematch and export. Old indices predate team colors.
function replayInk(color)
{
   if(color==0x00ff00) { return 0x168336; }
   if(color==0xff0000) { return 0xb52621; }
   return color==undefined ? 0x202020 : color;
}
function replayLegend(names,colors)
{
   return names.join(" vs ");
}
function replayTint(field,offset,colors,title)
{
   var parts=(title==undefined ? field.text.substr(offset) : title).split(" vs ");
   for(var i=0;i<parts.length;i++)
   {
      var fmt=new TextFormat();
      fmt.color=replayInk(colors[i]);
      field.setTextFormat(offset,offset+parts[i].length,fmt);
      offset+=parts[i].length+4;
   }
}
function replayOldColors(names,rated)
{
   // Match join.as. League games use red and green even when Laika plays.
   if(names.length==3) { return [0xff0000,0x00ff00,0x262626]; }
   if(names.length!=2) { return []; }
   if(rated) { return [0x962e29,0x12685d]; }
   if(names[0]=="Laika") { return [0x262626,0x12685d]; }
   if(names[0]=="Human 1") { return [0xff0000,names[1]=="Laika" ? 0x262626 : 0x12685d]; }
   return [0x962e29,0x12685d];
}
function replaySummarize(round)
{
   var players=[];
   for(var i=0;i<round.roundSize;i++) { players.push(replayNamedPlayer(round,i)); }
   var colors=[];
   for(var j=0;j<round.roundSize;j++) { colors.push(round.players[j].baseColor); }
   return {colors:colors,leagueGame:round.leagueGame,startedAt:round.startedAt,matchup:players.join(" vs "),
      result:round.winner>=0 ? players[round.winner]+" won" : "Draw"};
}

function replayLoadRound(number)
{
   var round=SharedObject.getLocal("round-"+number).data.round;
   return round.frames.length>0 && round.players.length>0 ? round : undefined;
}

function replayArchiveOrder(left, right)
{
   return right.time-left.time || right.number-left.number;
}

function replayArchiveRows()
{
   var rows=[];
   var summaries=_root.localReplayIndex.data.summaries;
   for(var number=1;number<=_root.localReplayCount;number++)
   {
      var summary=summaries["r"+number];
      var time=Number(summary.startedAt) || Number(summary.savedAt) || Number(_root.replaySavedTimes["r"+number]) || 0;
      rows.push({number:number,time:time,savedTime:!summary.startedAt && time>0});
   }
   return rows.sort(replayArchiveOrder);
}

function replayPadTime(part)
{
   return part<10 ? "0"+part : String(part);
}

function replayArchiveDate(time)
{
   if(!time) { return "Unknown"; }
   var date=new Date(time);
   return date.getFullYear()+"-"+replayPadTime(date.getMonth()+1)+"-"+replayPadTime(date.getDate())+" "+
      replayPadTime(date.getHours())+":"+replayPadTime(date.getMinutes())+":"+replayPadTime(date.getSeconds());
}

function replayArchiveText(parent, name, caption, x, y, width, size, color, bold)
{
   parent.createTextField(name,parent.getNextHighestDepth(),x,y,width,size+9);
   var field=parent[name];
   field.selectable=false;
   field.text=caption;
   field.setTextFormat(new TextFormat("Microsoft YaHei",size,color,bold));
   return field;
}

function replayArchiveFill(clip, width, height, color, alpha)
{
   clip.clear();
   clip.beginFill(color,alpha);
   clip.moveTo(0,0);
   clip.lineTo(width,0);
   clip.lineTo(width,height);
   clip.lineTo(0,height);
   clip.lineTo(0,0);
   clip.endFill();
}

function replayArchiveButton(panel, name, label, x, y, action)
{
   var button=panel.createEmptyMovieClip(name,panel.getNextHighestDepth());
   button._x=x;
   button._y=y;
   button.buttonWidth=84;
   var caption=replayArchiveText(button,"caption",label,0,5,84,13,0x202020,true);
   var center=new TextFormat();
   center.align="center";
   caption.setTextFormat(center);
   paintLocalButton(button,0xffffff,0x202020);
   button.onRollOver=function() { _root.paintLocalButton(this,0xe1f4ee,0x12382f); };
   button.onRollOut=function() { _root.paintLocalButton(this,0xffffff,0x202020); };
   button.onPress=function() { _root.paintLocalButton(this,0x12685d,0xffffff); };
   button.onReleaseOutside=button.onRollOut;
   button.onRelease=action;
}

function replayDismiss()
{
   var a=_root.replayArchive;
   if(a!=undefined)
   {
      a.drag="";
      delete a.onEnterFrame;
      Mouse.removeListener(a);
      a.removeMovieClip();
   }
}
function replayPlayArchiveRound(number,rank)
{
   var round=replayLoadRound(number);
   if(round==undefined) { return; }
   _root.localReplayOffset=_root.replayArchive.pos;
   _root.retrySelection=undefined;
   _root.rematch=undefined;
   _root.league=undefined;
   _root.localPlaybackSelection=round;
   _root.localPlaybackNumber=rank;
   replayDismiss();
   _root.localMatchMode="replay";
   if(_root.soundOn) { _root.soundClick.start(); }
   _root.gotoAndPlay("controls1Player");
}
function replayRematch(number,rank)
{
   var round=replayLoadRound(number);
   var mode=round.mode;
   if(round.roundSize!=2 || round.frames[0][2].length!=2 || !(round.scale>0) ||
      !round.maze.length || !round.maze[0].length ||
      (mode!="self" && mode!="watch" && mode!="human"))
   {
      _root.replayArchive.panel.total.text="此回放缺少重打开局数据";
      return;
   }
   var label=round.players[1].name;
   var opponent="";
   if(mode=="self")
   {
      if(label=="Hybrid") { opponent="hybrid"; }
      else if(label=="Hybrid Night2") { opponent="night2"; }
      else if(label=="Rust Bot") { opponent="rust"; }
      else if(label=="Dot") { opponent="dot"; }
      else if(label!="初代" && label!="Original")
      {
         _root.replayArchive.panel.total.text="无法识别原对手";
         return;
      }
   }
   if(!Number(_root.modelPort))
   {
      _root.replayArchive.panel.total.text="请从 60Hz 启动器进入游戏";
      return;
   }
   _root.modelOpponent=opponent;
   _root.modelOpponentLabel=label;
   if(_root.replayArchive!=undefined) { _root.localReplayOffset=_root.replayArchive.pos; }
   _root.rematch={number:number,rank:rank,round:round};
   _root.localReplayRound=undefined;
   _root.localMatchMode=mode;
   replayDismiss();
   _root.gotoAndPlay("controls1Player");
}
function replayCell(row,name,value,x,width,size,color,bold)
{
   var field=row[name];
   if(field==undefined) { field=replayArchiveText(row,name,value,x,7,width,size,color,bold); }
   field.text=value;
   field.setTextFormat(new TextFormat("Microsoft YaHei",size,color,bold));
   if(field.textWidth>width-5)
   {
      var fit=Math.max(9,Math.floor(size*(width-6)/field.textWidth));
      field.setTextFormat(new TextFormat("Microsoft YaHei",fit,color,bold));
   }
}
function replayScrollDraw(a)
{
   var panel=a.panel;
   var first=Math.floor(a.pos/38);
   panel.list._y=87+first*38-a.pos;
   if(a.limit>0) { panel.thumb._y=87+a.travel*a.pos/a.limit; }
   if(a.first==first) { return; }
   a.first=first;
   var summaries=_root.localReplayIndex.data.summaries;
   for(var i=0;i<9;i++)
   {
      var idx=first+i;
      var row=panel.list["row"+(idx%9)];
      row._y=i*38;
      row._visible=idx<a.rows.length;
      if(!row._visible || row.idx==idx) { continue; }
      row.idx=idx;
      var entry=a.rows[idx];
      row.number=entry.number;
      row.rank=a.rows.length-idx;
      var key="r"+entry.number;
      var summary=summaries[key];
      if(summary==undefined)
      {
         var round=replayLoadRound(entry.number);
         if(round!=undefined) { summaries[key]=summary=replaySummarize(round); a.migrated=true; }
      }
      if(summary!=undefined && entry.savedTime && !summary.savedAt)
      {
         summary.savedAt=entry.time;
         a.migrated=true;
      }
      row.ready=summary!=undefined;
      row.restColor=idx%2==0 ? 0xf0f1f1 : 0xf8f8f8;
      replayArchiveFill(row,570,35,row.restColor,100);
      var date=replayArchiveDate(entry.time)+(entry.savedTime ? " *" : "");
      var rated=summary.leagueGame>0;
      replayCell(row,"serial",String(row.rank),5,46,14,0x12685d,true);
      row.serial._y=rated ? 0 : 7;
      replayCell(row,"rated",rated ? "评分对局" : "",3,46,10,0x12685d,true);
      row.rated._y=16;
      replayCell(row,"date",date,48,142,12,0x222222,false);
      var names=row.ready ? summary.matchup.split(" vs ") : [];
      var colors=summary.colors==undefined ? replayOldColors(names,rated) : summary.colors;
      replayCell(row,"match",row.ready ? replayLegend(names,colors) : "Replay "+row.rank,190,174,13,0x222222,true);
      row.match._y=7;
      if(row.extra!=undefined) { row.extra._visible=false; }
      if(row.ready && names.length>2 && row.match.textWidth>168)
      {
         replayCell(row,"match",names[0]+" vs "+names[1],190,174,10,0x222222,true);
         row.match._y=0;
         replayCell(row,"extra","vs "+names[2],190,174,10,0x222222,true);
         row.extra._visible=true;
         row.extra._y=16;
         replayTint(row.extra,3,[colors[2]]);
      }
      if(row.ready) { replayTint(row.match,0,colors); }
      replayCell(row,"result",row.ready ? summary.result : "Unavailable",364,121,13,0x222222,false);
      if(row.retryFrame==undefined)
      {
         var border=row.createEmptyMovieClip("retryFrame",row.getNextHighestDepth());
         border.lineStyle(1,0x12685d,100);
         border.moveTo(491,4);
         border.lineTo(567,4);
         border.lineTo(567,31);
         border.lineTo(491,31);
         border.lineTo(491,4);
      }
      row.retryFrame._visible=row.ready;
      replayCell(row,"arrow",row.ready ? "本局重打" : "",491,76,13,0x12685d,true);
      var center=new TextFormat();
      center.align="center";
      row.arrow.setTextFormat(center);
   }
}
function replayScrollTo(a,value)
{
   a.pos=a.targetY=Math.max(0,Math.min(a.limit,value));
   replayScrollDraw(a);
}
function replayDragUpdate(a)
{
   // A recycled row can lose its release event. Never keep following
   // cursor motion after the physical button has been released.
   if(!Key.isDown(1))
   {
      a.drag="";
      return;
   }
   var delta=_root._ymouse-a.downY;
   if(a.drag=="bar")
   {
      replayScrollTo(a,a.downPos+delta*a.limit/a.travel);
   }
   else if(a.drag=="list" && (a.moved || Math.abs(delta)>3))
   {
      a.moved=true;
      replayScrollTo(a,a.downPos-delta);
   }
}
function replayShowArchive(offset)
{
   var rows=replayArchiveRows();
   _root.localAIMenu._visible=false;
   replayDismiss();
   var archive=_root.createEmptyMovieClip("replayArchive",_root.getNextHighestDepth());
   var shade=archive.createEmptyMovieClip("shade",0);
   replayArchiveFill(shade,692,480,0x171717,62);
   shade.onRelease=function() {};
   shade.useHandCursor=false;
   var panel=archive.createEmptyMovieClip("panel",1);
   panel._x=38;
   panel._y=34;
   replayArchiveFill(panel,616,412,0xffffff,100);
   replayArchiveText(panel,"title","Replays",19,13,145,24,0x181818,true);
   replayArchiveText(panel,"total","60 Hz   /   "+rows.length,168,21,325,14,0x12685d,true);
   replayArchiveButton(panel,"close","Close",513,14,function()
   {
      _root.replayDismiss();
      _root.localAIMenu._visible=true;
   });
   if(rows.length==0)
   {
      replayArchiveText(panel,"empty","No replays yet. Finish a round to save one.",19,78,570,15,0x464646,false);
      return;
   }
   replayArchiveText(panel,"idLabel","No.",21,63,46,13,0x555555,true);
   replayArchiveText(panel,"dateLabel","Time",68,63,165,13,0x555555,true);
   replayArchiveText(panel,"matchLabel","Match",206,63,170,13,0x555555,true);
   replayArchiveText(panel,"resultLabel","Result",380,63,116,13,0x555555,true);
   archive.rows=rows;
   archive.limit=Math.max(0,(rows.length-8)*38);
   archive.first=-1;
   archive.drag="";
   var list=panel.createEmptyMovieClip("list",panel.getNextHighestDepth());
   list._x=16;
   var mask=panel.createEmptyMovieClip("windowMask",panel.getNextHighestDepth());
   mask._x=16;
   mask._y=87;
   replayArchiveFill(mask,570,301,0xffffff,100);
   list.setMask(mask);
   for(var i=0;i<9;i++)
   {
      var row=list.createEmptyMovieClip("row"+i,i);
      row.idx=-1;
      row.onRollOver=function() { if(_root.replayArchive.drag=="") { _root.replayArchiveFill(this,570,35,0xe1f4ee,100); } };
      row.onRollOut=function() { _root.replayArchiveFill(this,570,35,this.restColor,100); };
      row.onPress=function()
      {
         var a=_root.replayArchive;
         a.targetY=a.downPos=a.pos;
         a.downY=_root._ymouse;
         a.drag="list";
         a.moved=false;
         a.pressed=this.number;
         a.retry=this._xmouse>=490;
         _root.replayArchiveFill(this,570,35,0xc2e5d9,100);
      };
      row.onReleaseOutside=function()
      {
         _root.replayArchive.drag="";
         this.onRollOut();
      };
      row.onRelease=function()
      {
         var a=_root.replayArchive;
         a.drag="";
         this.onRollOut();
         if(this.ready && !a.moved && a.pressed==this.number && Math.abs(_root._ymouse-a.downY)<=3)
         {
            if(a.retry && this._xmouse>=490) { _root.replayRematch(this.number,this.rank); }
            else if(!a.retry && this._xmouse<490) { _root.replayPlayArchiveRound(this.number,this.rank); }
         }
      };
   }
   if(archive.limit>0)
   {
      var rail=panel.createEmptyMovieClip("rail",panel.getNextHighestDepth());
      rail._x=590;
      rail._y=87;
      replayArchiveFill(rail,12,301,0xe8eeec,100);
      var thumb=panel.createEmptyMovieClip("thumb",panel.getNextHighestDepth());
      thumb._x=590;
      var tall=Math.max(26,301*8/rows.length);
      archive.travel=301-tall;
      replayArchiveFill(thumb,12,tall,0x12685d,100);
      rail.onPress=function()
      {
         var a=_root.replayArchive;
         _root.replayScrollTo(a,(this._ymouse-(301-a.travel)/2)*a.limit/a.travel);
         a.panel.thumb.onPress();
      };
      thumb.onPress=function()
      {
         var a=_root.replayArchive;
         a.drag="bar";
         a.downY=_root._ymouse;
         a.targetY=a.downPos=a.pos;
      };
      thumb.onRelease=thumb.onReleaseOutside=rail.onRelease=rail.onReleaseOutside=function() { _root.replayArchive.drag=""; };
      archive.onMouseWheel=function(delta)
      {
         // A wheel event must never continue a pending drag or click.
         if(this.drag!="")
         {
            this.drag="";
            this.moved=true;
            this.pressed=undefined;
         }
         if(delta==0 || this.panel._xmouse<16 || this.panel._xmouse>602 ||
            this.panel._ymouse<87 || this.panel._ymouse>388) { return; }
         this.targetY=Math.max(0,Math.min(this.limit,this.targetY-38*Math.max(-5,Math.min(5,delta))));
      };
   }
   // Release anywhere, even if the original row moved under the mask.
   // Keep the click data until the row has processed its onRelease.
   archive.onMouseUp=function() { this.drag=""; };
   Mouse.addListener(archive);
   archive.lastTime=getTimer();
   archive.onEnterFrame=function()
   {
      var now=getTimer();
      var dt=Math.min(80,Math.max(1,now-this.lastTime));
      this.lastTime=now;
      if(this.drag!="") { _root.replayDragUpdate(this); return; }
      var diff=this.targetY-this.pos;
      if(diff!=0)
      {
         this.pos=Math.abs(diff)<0.5 ? this.targetY : this.pos+diff*(1-Math.exp(-dt/66));
         _root.replayScrollDraw(this);
      }
      else if(this.migrated) { this.migrated=false; _root.localReplayIndex.flush(); }
   };
   replayScrollTo(archive,Number(offset)||0);
}

replayDismiss();
if(_root.replaySavedTimes==undefined)
{
   _root.replaySavedTimes={};
   if(_root.replayFileTimes!=undefined)
   {
      var times=String(_root.replayFileTimes).split(",");
      for(var i=0;i<times.length;i++)
      {
         var pair=times[i].split("_");
         _root.replaySavedTimes["r"+pair[0]]=Number(pair[1]);
      }
   }
}
_root.rematch=undefined;
if(_root.retrySelection!=undefined)
{
   var selection=_root.retrySelection;
   _root.retrySelection=undefined;
   replayRematch(selection.number,selection.rank);
}
else if(_root.reopenReplayArchive)
{
   _root.reopenReplayArchive=false;
   replayShowArchive(_root.localReplayOffset);
}

// Optional local archive entry point. Only consume the number on startup.
if(Number(_root.reviewRound)>0 && !_root.reviewOpened)
{
   _root.reviewOpened=true;
   var requested=Math.floor(Number(_root.reviewRound));
   var savedRound=replayLoadRound(requested);
   if(savedRound!=undefined)
   {
      _root.localReplayOffset=0;
      _root.localPlaybackSelection=savedRound;
      _root.localPlaybackNumber=requested;
      _root.localMatchMode="replay";
      _root.gotoAndPlay("controls1Player");
   }
}

if(_root.league!=undefined)
{
   if(_root.league.advance) { _root.nextLeague(); }
   else { _root.league=undefined; _root.showRatings(); }
}
