// Frame 53 has already created a random arena. Replace it before the first tick.
// Let native setup compute navigation, spawn state and collision geometry.
if(_root.rematch.round!=undefined)
{
   _root.cleanUpBattle();
   var normalMaze=setupStandardMaze;
   var customMaze=setupCustomMaze;
   setupStandardMaze=function(tanks)
   {
      var r=_root.rematch.round;
      _root.SCALE=r.scale;
      _root.WIDTH=r.maze.length;
      _root.HEIGHT=r.maze[0].length;
      _root.maze=[];
      for(var x=0;x<r.maze.length;x++)
      {
         _root.maze[x]=[];
         for(var y=0;y<r.maze[x].length;y++) { _root.maze[x][y]=r.maze[x][y].concat(); }
      }
      for(var i=0;i<2;i++)
      {
         var state=r.frames[0][2][i];
         tanks[i]={x:Math.floor(state[0]/r.scale),y:Math.floor(state[1]/r.scale)};
      }
      _root.reachable=calcReachable(_root.maze,tanks[0].x,tanks[0].y);
      _root.numberOfCrates=0;
      drawMaze(_root.maze,_root.SCALE);
   };
   setupCustomMaze=function(fetcher,tanks) { setupStandardMaze(tanks); };
   setupBattle();
   setupStandardMaze=normalMaze;
   setupCustomMaze=customMaze;
   for(var ri=0;ri<2;ri++)
   {
      var spawn=_root.rematch.round.frames[0][2][ri];
      var unit=_root.game["tank"+ri];
      unit._x=spawn[0];
      unit._y=spawn[1];
      unit._rotation=spawn[2];
   }
}
if(_root.localMatchMode == "human" || _root.localMatchMode == "watch" || _root.localMatchMode == "self")
{
   function attachSpectatorTank(number)
   {
      var tank = _root.game["tank"+number];
      if(tank==undefined || tank.AI!=undefined) { return; }
      var name = (_root.localMatchMode == "self" ? "localAIController" : "laikaController")+number;
      var linkage = _root.localMatchMode == "self" && number == 1 && !_root.modelOpponent ? "tankTroubleAIInitial" : "tankTroubleAI";
      if(_root.league!=undefined)
      {
         var entry=_root.league.pair[number];
         if(entry==2) { name="laikaController0"; }
         linkage=entry==1 ? "tankTroubleAIInitial" : "tankTroubleAI";
      }
      var ai = _root.game.attachMovie(linkage,name,_root.game.getNextHighestDepth());
      tank.AI = ai;
      ai.myTank = tank;
      ai.myMaze = _root.maze;
      if(_root.localMatchMode == "self") { tank.mouseTank=false; }
   }
   var patchOriginalDeploy = deployTank;
   deployTank = function(position, number, scale)
   {
      patchOriginalDeploy(position,number,scale);
      if(_root.localMatchMode == "self" || (_root.localMatchMode == "watch" && number == 0))
      {
         attachSpectatorTank(number);
      }
   };
   if(_root.localMatchMode == "watch" || _root.localMatchMode == "self") { attachSpectatorTank(0); }
   if(_root.localMatchMode == "self")
   {
      attachSpectatorTank(1);
      _root.scopeCross.removeMovieClip();
      _root.scopeCircle.removeMovieClip();
   }
   _root.Laika._visible = false;
   function layoutLocalScoreName(board, label, left)
   {
      var field=board.username;
      var icon=board.tankIcon.getBounds(board);
      var width=106;
      field.autoSize="none";
      field.embedFonts=false;
      field._width=width;
      field._height=20;
      field._y=board.score._y-21;
      field._x=left ? Math.ceil(icon.xMax)+7 : Math.floor(icon.xMin)-7-width;
      var style=new TextFormat("Microsoft YaHei",12,0x202020,true);
      style.align=left ? "left" : "right";
      field.text=label;
      field.setTextFormat(style);
   }
   function showLocalScoreNames()
   {
      layoutLocalScoreName(_root.player1ScoreBoard,_root.loginInfo.p1n,true);
      layoutLocalScoreName(_root.player2ScoreBoard,_root.loginInfo.p2n,false);
   }
   var patchOriginalSetup = setupBattle;
   setupBattle = function()
   {
      patchOriginalSetup();
      showLocalScoreNames();
   };
   if(_root.league!=undefined)
   {
      _root.loginInfo.p1n=_root.league.names[_root.league.pair[0]];
      _root.loginInfo.p2n=_root.league.names[_root.league.pair[1]];
   }
   showLocalScoreNames();
}

// Live model games only. The native timer calls this same function after
// each arena reset. Historical playback still renders its recorded items.
if(_root.localMatchMode=="self" && (_root.modelOpponent=="hybrid" || _root.modelOpponent=="night2" || _root.league.bulletsOnly==true))
{
   spawnCrate=function(pos,scale) {};
}
// Dot v0.2 uses the existing league non-Hybrid rules: ordinary play plus laser crates.
else if(_root.league==undefined && _root.localMatchMode=="self" && _root.modelOpponent=="dot")
{
   var dotSpawn=spawnCrate;
   spawnCrate=function(pos,scale)
   {
      var saved=_root.settingsActiveWeapons;
      _root.settingsActiveWeapons=["laser"];
      dotSpawn(pos,scale);
      _root.settingsActiveWeapons=saved;
   };
}
