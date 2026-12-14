if(_root.chatgptMode == "human" || _root.chatgptMode == "watch" || _root.chatgptMode == "self" || _root.chatgptMode == "replay")
{
   _root.chatgptOriginalJoin = _root.onEnterFrame;
   _root.onEnterFrame = function()
   {
      if(_root.chatgptMode != "human")
      {
         _root.player1Joined = true;
      }
      if(_root.player1Joined)
      {
         _root.chatgptOriginalJoin();
         _root.mode2 = false;
         _root.loginInfo.actualRankedPlayers=[false,false];
         _root.loginInfo.rankedMatch=false;
         if(_root.chatgptMode == "self" || _root.chatgptMode == "replay") { _root.AIEnabled=false; }
         if(_root.chatgptMode == "replay") { return; }
         _root.AIName = "一代";
         _root.loginInfo.p2n = _root.chatgptMode == "self" ? (_root.modelOpponent ? _root.modelOpponentLabel : "初代") : "一代";
         _root.loginInfo.p2trac = 0x12685d;
         _root.loginInfo.p2turc = 0x23a891;
         if(_root.chatgptMode == "watch")
         {
            _root.loginInfo.p1n = "Laika";
            _root.loginInfo.p1trac = 2500134;
            _root.loginInfo.p1turc = 6710886;
         }
         else if(_root.chatgptMode == "self")
         {
            _root.loginInfo.p1n = "一代";
            _root.loginInfo.p1trac = 0x962e29;
            _root.loginInfo.p1turc = 0xe35943;
         }
      }
   };
}
