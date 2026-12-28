if(_root.localMatchMode == "human" || _root.localMatchMode == "watch" || _root.localMatchMode == "self")
{
   function attachSpectatorTank(number)
   {
      var tank = _root.game["tank"+number];
      if(tank==undefined || tank.AI!=undefined) { return; }
      var name = (_root.localMatchMode == "self" ? "localAIController" : "laikaController")+number;
      var linkage = _root.localMatchMode == "self" && number == 1 && !_root.modelOpponent ? "tankTroubleAIInitial" : "tankTroubleAI";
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
   showLocalScoreNames();
}

// Live model games only. The native timer calls this same function after
// each arena reset. Historical playback still renders its recorded items.
if(_root.localMatchMode=="self" && (_root.modelOpponent=="hybrid" || _root.modelOpponent=="night2"))
{
   spawnCrate=function(pos,scale) {};
}
