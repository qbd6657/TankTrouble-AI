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

_root.replayControls.removeMovieClip();
_root.modelStatus.removeTextField();
_root.tacticsHud.removeMovieClip();
_root.localPlaybackRound=undefined;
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
   var names=["human","watchLaika","selfplay","models","replay","hybrid","night2","rust","back"];
   for(var i=0;i<names.length;i++) { menu[names[i]].removeMovieClip(); }
   if(show)
   {
      addLocalButton("hybrid","一代 vs Hybrid",45,"model",155);
      addLocalButton("night2","一代 vs Hybrid Night2",208,"model",190);
      addLocalButton("rust","一代 vs Rust Bot",406,"model",143);
      addLocalButton("back","返回",557,"modelClose",90);
      menu.hybrid.opponent="hybrid";
      menu.hybrid.opponentLabel="Hybrid";
      menu.night2.opponent="night2";
      menu.night2.opponentLabel="Hybrid Night2";
      menu.rust.opponent="rust";
      menu.rust.opponentLabel="Rust Bot";
   }
   else
   {
      addLocalButton("human","对战一代",45,"human",105);
      addLocalButton("watchLaika","一代 vs Laika",158,"watch",130);
      addLocalButton("selfplay","一代 vs 初代",296,"self",130);
      addLocalButton("models","模型观战",434,"models",115);
      addLocalButton("replay","Replay",557,"replay",90);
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
