function paintLocalButton(button, fill, textColor)
{
   button.clear();
   button.lineStyle(1.5,0x202020,100);
   button.beginFill(fill,100);
   button.moveTo(0,0);
   button.lineTo(button.buttonWidth,0);
   button.lineTo(button.buttonWidth,29);
   button.lineTo(0,29);
   button.lineTo(0,0);
   button.endFill();
   button.caption.textColor = textColor;
}
function addLocalButton(name, label, x, mode, width, y)
{
   var button = _root.localAIMenu.createEmptyMovieClip(name,_root.localAIMenu.getNextHighestDepth());
   button._x = x;
   button._y = y || 0;
   button.buttonWidth = width;
   button.mode = mode;
   button.useHandCursor = true;
   button.createTextField("caption",1,0,4,button.buttonWidth,23);
   button.caption.selectable = false;
   button.caption.embedFonts = false;
   var style = new TextFormat("Microsoft YaHei",15,0x202020);
   style.align = "center";
   button.caption.setNewTextFormat(style);
   button.caption.text = label;
   paintLocalButton(button,0xffffff,0x202020);
   button.onRollOver = function() { _root.paintLocalButton(this,0xe1f4ee,0x12382f); };
   button.onRollOut = function() { _root.paintLocalButton(this,0xffffff,0x202020); };
   button.onPress = function() { _root.paintLocalButton(this,0x12685d,0xffffff); };
   button.onDragOut = button.onRollOut;
   button.onDragOver = button.onPress;
   button.onReleaseOutside = button.onRollOut;
   button.onRelease = function()
   {
      if(this.mode=="ratings") { _root.showRatings(); return; }
      if(this.mode == "replay")
      {
         _root.replayShowArchive(0);
         return;
      }
      if(this.mode=="models") { _root.showModelOpponents(true); return; }
      if(this.mode=="modelClose") { _root.showModelOpponents(false); return; }
      if(this.mode=="model")
      {
         if(!Number(_root.modelPort)) { this.caption.text="模型服务未启动"; return; }
         _root.modelOpponent=this.opponent;
         _root.modelOpponentLabel=this.opponentLabel;
      }
      _root.localMatchMode = this.mode=="model" ? "self" : this.mode;
      if(_root.soundOn)
      {
         _root.soundClick.start();
      }
      _root.gotoAndPlay("controls1Player");
   };
}

if(_root.hzPump!=undefined) { clearInterval(_root.hzPump); _root.hzPump=undefined; }
_root.replayControls.removeMovieClip();
_root.modelStatus.removeTextField();
_root.tacticsHud.removeMovieClip();
_root.localPlaybackRound=undefined;
_root.localReplayRound=undefined;
if(_root.localReplayIndex == undefined)
{
   _root.localReplayIndex=SharedObject.getLocal("replay-index-v1");
   _root.localReplayCount=Number(_root.localReplayIndex.data.count) || 0;
   if(_root.localReplayIndex.data.summaries==undefined) { _root.localReplayIndex.data.summaries={}; }
}
_root.localMatchMode = "";
_root.localAIMenu = _root.createEmptyMovieClip("localAIMenu",_root.getNextHighestDepth());
_root.localAIMenu._y = 446;
_root.modelOpponent="";
function showModelOpponents(show)
{
   var menu=_root.localAIMenu;
   var names=["human","watchLaika","selfplay","models","replay","ratings","hybrid","night2","rust","dot","back"];
   for(var i=0;i<names.length;i++) { menu[names[i]].removeMovieClip(); }
   if(show)
   {
      addLocalButton("hybrid","一代 vs Hybrid",21,"model",135);
      addLocalButton("night2","一代 vs Hybrid Night2",163,"model",178);
      addLocalButton("rust","一代 vs Rust Bot",348,"model",132);
      addLocalButton("dot","一代 vs Dot",487,"model",104);
      addLocalButton("back","返回",598,"modelClose",73);
      menu.hybrid.opponent="hybrid";
      menu.hybrid.opponentLabel="Hybrid";
      menu.night2.opponent="night2";
      menu.night2.opponentLabel="Hybrid Night2";
      menu.rust.opponent="rust";
      menu.rust.opponentLabel="Rust Bot";
      menu.dot.opponent="dot";
      menu.dot.opponentLabel="Dot";
   }
   else
   {
      addLocalButton("human","对战一代",26,"human",96);
      addLocalButton("watchLaika","一代 vs Laika",130,"watch",121);
      addLocalButton("selfplay","一代 vs 初代",259,"self",118);
      addLocalButton("models","模型观战",385,"models",96);
      addLocalButton("ratings","模型列表",489,"ratings",96);
      addLocalButton("replay","回放",593,"replay",73);
   }
}
showModelOpponents(false);
_root.localAIMenu.onEnterFrame = function()
{
   if(_root._currentframe != 1)
   {
      this.removeMovieClip();
   }
};
function ratingBox(parent,name,x,y,w,h,color)
{
   var clip=parent.createEmptyMovieClip(name,parent.getNextHighestDepth());
   clip._x=x;
   clip._y=y;
   replayArchiveFill(clip,w,h,color,100);
   return clip;
}
function ratingText(parent,name,value,x,y,width,size,color,bold,center)
{
   var f=replayArchiveText(parent,name,String(value),x,y,width,size,color,bold);
   var fmt=new TextFormat("Microsoft YaHei",size,color,bold);
   if(center) { fmt.align="center"; }
   f.setNewTextFormat(fmt);
   f.setTextFormat(fmt);
   return f;
}
function ratingPct(v)
{
   return v=="-" ? "—" : v+"%";
}
function selectRating(index)
{
   var p=_root.ratingBoard.panel;
   p.selected=index;
   for(var i=0;i<p.dataRows.length;i++)
   {
      var r=p["row"+i];
      replayArchiveFill(r,616,30,index==i ? 0xd7f2eb : (i%2 ? 0xf5f8f8 : 0xffffff),100);
      r.mark._visible=index==i;
   }
   var t=p.dataRows[index];
   var d=p.detail;
   d.info.text=p.names[Number(t[0])]+"    "+(Number(t[1]) ? t[2]+" 胜    "+(t[1]-t[2]-t[3])+" 负    "+t[3]+" 平" : "等待首次评分");
   d.sample.text=Number(t[1]) ? "排名 "+t[12] : "未评分";
   d.counts.text=Number(t[1]) ? "直接击败 "+t[9]+" 局      存活 "+t[10]+" 局      自击 "+t[11]+" 局      战绩分 "+t[13] : "每张图 42 局，打完一张图后显示累计评分。";
}
function startLeague(fresh)
{
   if(!Number(_root.modelPort)) { _root.ratingBoard.panel.status.text="请从 60 Hz 启动器打开"; return; }
   var l={startedAt:(new Date()).getTime(),names:_root.ratingBoard.panel.names,kinds:["","","","hybrid","night2","rust","dot"],stats:[],pairs:[],maps:[],n:0,mapCount:5};
   for(var i=0;i<l.names.length;i++)
   {
      var versus=[];
      for(var k=0;k<l.names.length;k++) { versus.push(0); }
      l.stats.push({id:i,w:0,d:0,h:0,s:0,self:0,versus:versus});
      for(var j=i+1;j<l.names.length;j++) { l.pairs.push(j==2 ? [j,i] : [i,j]); }
   }
   l.perMap=l.pairs.length*2;
   l.total=l.perMap*l.mapCount;
   var saved=fresh ? undefined : leagueProgress();
   if(saved!=undefined)
   {
      l.n=saved.n;
      for(var idx=0;idx<7;idx++)
      {
         var old=saved.stats[idx];
         l.stats[idx]={id:idx,w:old.w,d:old.d,h:old.h,s:old.s,self:old.self,versus:old.versus.concat()};
      }
      l.maps=saved.maps.concat();
      l.startedAt=saved.startedAt;
   }
   _root.league=l;
   _root.ratingBoard.removeMovieClip();
   nextLeague();
}
function nextLeague()
{
   var l=_root.league;
   l.advance=false;
   l.mapIndex=Math.floor(l.n/l.perMap);
   l.pair=l.pairs[Math.floor((l.n%l.perMap)/2)];
   l.recordGen1=l.pair[0]==0 || l.pair[1]==0;
   l.leftKind=l.kinds[l.pair[0]];
   _root.modelOpponent=l.kinds[l.pair[1]];
   _root.modelOpponentLabel=l.names[l.pair[1]];
   l.bulletsOnly=l.leftKind=="hybrid" || l.leftKind=="night2" ||
      _root.modelOpponent=="hybrid" || _root.modelOpponent=="night2";
   _root.localMatchMode="self";
   _root.localReplayRound=undefined;
   _root.rematch={};
   var m=l.maps[l.mapIndex];
   if(m!=undefined)
   {
      var side=l.n%2;
      _root.rematch.round={maze:m.grid,scale:m.scale,frames:[[0,0,[m.start[side],m.start[1-side]]]]};
   }
   _root.gotoAndPlay("controls1Player");
}
function leagueScores(l)
{
   var completed=l.n/l.perMap;
   var ranked=l.stats.concat();
   var groups=l.names.length-1;
   var games=groups*completed*2;
   for(var i=0;i<l.stats.length;i++)
   {
      var a=ranked[i];
      var points=2*a.w+a.d;
      a.series=0;
      for(var j=0;j<l.names.length;j++) { if(a.versus[j]>2*completed) { a.series++; } }
      a.points=Math.round(5000*points/games)/100;
      // Keep a 100-point maximum regardless of roster size. Round once, after weighting.
      a.score=Math.round((4000*points+1000*(a.h+a.s))/games)/100;
   }
   ranked.sort(function(a,b) { return b.score-a.score; });
   var result=l.n+",4"; var rank=1;
   for(i=0;i<l.stats.length;i++)
   {
      a=ranked[i];
      if(i>0 && a.score!=ranked[i-1].score) { rank=i+1; }
      result+="|"+[a.id,games,a.w,a.d,a.score,a.w,Math.round(1000*a.h/games)/10,Math.round(1000*a.s/games)/10,a.d,a.h,a.s,a.self,rank,a.points,a.series].join(",");
   }
   return result;
}

function leagueProgress()
{
   var v=SharedObject.getLocal("league-v1").data.progress;
   if(v==undefined || v.version!=1 || v.stats.length!=7 || !(v.n>=0 && v.n<210) ||
      v.maps.length<Math.ceil(v.n/42) || v.maps.length>5) { return; }
   for(var i=0;i<7;i++)
   {
      if(v.stats[i].id!=i || v.stats[i].versus.length!=7) { return; }
   }
   return v;
}

// Only committed games count. Keep the map before the first game so an
// interrupted opener is retried with the same geometry and spawn positions.
function checkpointLeague(l)
{
   var store=SharedObject.getLocal("league-v1");
   if(l.n>0 && l.n%l.perMap==0) { store.data.result=leagueScores(l); }
   if(l.n==l.total) { delete store.data.progress; }
   else
   {
      var stats=[];
      for(var i=0;i<l.stats.length;i++)
      {
         var a=l.stats[i];
         stats.push({id:i,w:a.w,d:a.d,h:a.h,s:a.s,self:a.self,versus:a.versus.concat()});
      }
      store.data.progress={version:1,n:l.n,startedAt:l.startedAt,stats:stats,maps:l.maps.concat()};
   }
   if(store.flush()==false) { _root.leagueNotice="进度保存失败，请检查存储空间"; return false; }
   return true;
}

function fillRatings(text)
{
   var p=_root.ratingBoard.panel;
   if(p==undefined) { return; }
   p.names=["一代","初代","Laika","Hybrid","Hybrid Night2","Rust Bot","Dot"];
   var parts=text ? text.split("|") : ["0"];
   var summary=parts[0].split(",");
   var legacy=parts.length==p.names.length && Number(summary[0])>0;
   if(parts.length!=p.names.length+1 && !legacy)
   {
      if(text) { _root.leagueNotice="评分结果无效，请重新评分"; }
      parts=["0"];
   }
   // Re-rank stored results from raw counts without touching the saved league.
   if(Number(summary[0])>0 && Number(summary[1])==3 && parts.length>1)
   {
      var oldRows=[];
      for(var k=1;k<parts.length;k++)
      {
         var r=parts[k].split(",");
         if(Number(r[1])>0 && r.length>=11)
         {
            r[4]=Math.round((4000*(2*r[2]+Number(r[3]))+1000*(Number(r[9])+Number(r[10])))/r[1])/100;
         }
         oldRows.push(r);
      }
      oldRows.sort(function(a,b) { return b[4]-a[4]; });
      var oldRank=1;
      for(k=0;k<oldRows.length;k++)
      {
         if(k>0 && oldRows[k][4]!=oldRows[k-1][4]) { oldRank=k+1; }
         oldRows[k][12]=oldRank;
         parts[k+1]=oldRows[k].join(",");
      }
   }
   for(var k=parts.length-1;k<p.names.length;k++) { parts.push(k+",0,0,0,—,—,-,-,—"); }
   var saved=leagueProgress();
   var done=saved==undefined ? 0 : Math.floor(saved.n/42);
   var label=saved!=undefined ? "已完成 "+saved.n+" / 210 局    ·    "+(done>0 ? "累计评分 "+done+" / 5 张图" : "满 42 局更新评分") :
      (Number(summary[0])>0 ? "已完成 "+summary[0]+" 局    ·    5 张地图" : "每图 42 局    ·    5 张随机地图    ·    共 210 局");
   p.status.text=_root.leagueNotice || label;
   _root.leagueNotice=undefined;
   p.dataRows=[];
   var header=ratingBox(p,"heading",18,68,616,30,0xeaf0f1);
   var cols=["模型","场次","胜局","击败率","存活率","平局","综合"];
   var starts=[14,141,204,284,364,444,528];
   var widths=[124,60,80,80,80,80,80];
   for(var j=0;j<7;j++) { ratingText(header,"t"+j,cols[j],starts[j],4,widths[j],13,0x455c60,true,j>0); }
   for(var i=0;i<p.names.length;i++)
   {
      var t=parts[i+1].split(",");
      p.dataRows.push(t);
      var row=ratingBox(p,"row"+i,18,98+i*31,616,30,0xffffff);
      row.index=i;
      ratingBox(row,"mark",0,0,4,30,0x00816e);
      var labels=[p.names[Number(t[0])],t[1],t[5],ratingPct(t[6]),ratingPct(t[7]),t[8],t[4]];
      for(j=0;j<7;j++)
      {
         ratingText(row,"v"+j,labels[j],starts[j],j==6 ? 2 : 4,widths[j],j==6 ? 17 : 14,j==6 ? 0x006855 : 0x20363b,j==0 || j==6,j>0);
      }
      row.onRelease=function() { _root.selectRating(this.index); };
      row.onRollOver=function() { if(this.index!=this._parent.selected) { _root.replayArchiveFill(this,616,30,0xeaf7f5,100); } };
      row.onRollOut=function() { if(this.index!=this._parent.selected) { _root.replayArchiveFill(this,616,30,this.index%2 ? 0xf5f8f8 : 0xffffff,100); } };
   }
   var d=ratingBox(p,"detail",18,322,616,68,0x143e40);
   ratingText(d,"info","",12,7,488,15,0xffffff,true,false);
   ratingText(d,"sample","",506,8,100,13,0x90e8d2,true,true);
   ratingText(d,"counts","",12,36,594,13,0xd6eeea,false,false);
   ratingText(p,"tip",saved!=undefined && done==0 && Number(summary[0])>0 ? "上次成绩 · 满 42 局后更新" : "逐局保存 · 每张图结束后更新排名",17,399,318,13,0x506668,false,false);
   if(saved!=undefined)
   {
      replayArchiveButton(p,"restart","重新评分",348,394,function()
      {
         var panel=this._parent;
         var box=_root.ratingBox(panel,"confirmReset",0,322,652,112,0xffffff);
         box.onRelease=function() {};
         box.useHandCursor=false;
         _root.ratingText(box,"question","从第 1 局重新评分？当前进度将被替换，已有回放保留。",18,12,612,15,0x143e40,true,false);
         _root.replayArchiveButton(panel,"cancelReset","取消",448,394,function()
         {
            var p=this._parent;
            p.confirmReset.removeMovieClip();
            p.acceptReset.removeMovieClip();
            this.removeMovieClip();
         });
         _root.replayArchiveButton(panel,"acceptReset","确认重评",548,394,function() { _root.startLeague(true); });
      });
   }
   replayArchiveButton(p,"how","评分规则",548,394,function() { _root.ratingHelp(); });
   replayArchiveButton(p,"start",saved!=undefined ? "继续评分" : "开始评分",448,394,function() { _root.startLeague(); });
   paintLocalButton(p.start,0x12685d,0xffffff);
   selectRating(0);
}
function ratingHelp()
{
   var p=_root.ratingBoard.panel;
   var h=ratingBox(p,"help",0,62,652,372,0xffffff);
   var lines=["七个模型两两对战，每组 10 局，每个模型 60 局，共 210 局。",
      "每次随机生成 5 张不同地图。所有组合共用同一批地图，逐图交换出生位。",
      "综合分 = 战绩分 × 80% + 存活率 × 10% + 直接击败率 × 10%。",
      "战绩分按胜 1、平 0.5、负 0 计算，再折算为百分制。",
      "对手自击不计直接击败。存活按结算时仍在场的局数计算。",
      "有 Hybrid 或 Hybrid Night2 时只用普通弹。其余组合（含 Dot）随机刷激光。",
      "每局限时 60 秒，双方存活算平。逐局保存，未打完的局重打。",
      "每 42 局更新累计评分。涉及一代的对局保存回放。"];
   ratingText(h,"title","评分规则",24,12,400,19,0x006855,true,false);
   for(var i=0;i<lines.length;i++) { ratingText(h,"line"+i,lines[i],24,58+i*35,610,14,0x20363b,i<4,false); }
   replayArchiveButton(p,"hideHelp","返回列表",548,394,function() { this._parent.help.removeMovieClip(); this.removeMovieClip(); });
}
function showRatings()
{
   _root.localAIMenu._visible=false;
   var board=_root.createEmptyMovieClip("ratingBoard",_root.getNextHighestDepth());
   var shade=ratingBox(board,"shade",0,0,692,480,0x172727);
   shade._alpha=68;
   shade.useHandCursor=false;
   shade.onRelease=function() {};
   var p=ratingBox(board,"panel",20,23,652,434,0xffffff);
   ratingText(p,"title","模型列表",18,15,125,23,0x143e40,true,false);
   ratingText(p,"status","",142,23,390,13,0x426565,false,false);
   replayArchiveButton(p,"close","返回",548,16,function()
   {
      var b=_root.ratingBoard;
      b.channel.close();
      b.removeMovieClip();
      _root.localAIMenu._visible=true;
   });
   var result=SharedObject.getLocal("league-v1").data.result;
   fillRatings(result);
}
