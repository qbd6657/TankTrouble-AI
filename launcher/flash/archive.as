function replayNamedPlayer(round, index)
{
   var player=round.players[index];
   var role=player.role;
   if(role=="Human") { return "Human "+(index+1); }
   if(role=="Laika") { return role; }
   // Older local controllers used a different role. Prefer their saved display name.
   return player.name!=undefined && player.name!="" ? player.name : "LocalAI";
}

function replaySummarize(round)
{
   var players=[];
   for(var i=0;i<round.roundSize;i++) { players.push(replayNamedPlayer(round,i)); }
   return {startedAt:round.startedAt,matchup:players.join(" vs "),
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
      Mouse.removeListener(a);
      a.removeMovieClip();
   }
}
function replayPlayArchiveRound(number,rank)
{
   var round=replayLoadRound(number);
   if(round==undefined) { return; }
   _root.localReplayOffset=_root.replayArchive.pos;
   _root.localPlaybackSelection=round;
   _root.localPlaybackNumber=rank;
   replayDismiss();
   _root.localMatchMode="replay";
   if(_root.soundOn) { _root.soundClick.start(); }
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
      replayCell(row,"serial",String(row.rank),5,46,14,0x12685d,true);
      replayCell(row,"date",date,52,168,14,0x222222,false);
      replayCell(row,"match",row.ready ? summary.matchup : "Replay "+row.rank,221,199,14,0x222222,true);
      replayCell(row,"result",row.ready ? summary.result : "Unavailable",422,130,14,0x222222,false);
      replayCell(row,"arrow",row.ready ? ">" : "",552,18,14,0x12685d,true);
   }
}
function replayScrollTo(a,value)
{
   a.pos=a.targetY=Math.max(0,Math.min(a.limit,value));
   replayScrollDraw(a);
}
function replayDragUpdate(a)
{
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
   replayArchiveText(panel,"total","25 Hz   /   "+rows.length,168,21,325,14,0x12685d,true);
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
   replayArchiveText(panel,"matchLabel","Match",237,63,195,13,0x555555,true);
   replayArchiveText(panel,"resultLabel","Result",438,63,140,13,0x555555,true);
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
            _root.replayPlayArchiveRound(this.number,this.rank);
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
         if(this.drag!="" || delta==0) { return; }
         this.targetY=Math.max(0,Math.min(this.limit,this.targetY-38*Math.max(-5,Math.min(5,delta))));
      };
      Mouse.addListener(archive);
   }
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
if(_root.reopenReplayArchive)
{
   _root.reopenReplayArchive=false;
   replayShowArchive(_root.localReplayOffset);
}
