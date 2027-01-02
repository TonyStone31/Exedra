if (!pas.MyIrcPage) {
rtl.module("myirc_shared",["System","JS","Web","chat_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.Data = null;
  this.Cur = null;
  this.CurNet = null;
  this.LiveOn = false;
  this.Find = function (Selector) {
    var Result = null;
    Result = pas.chat_shared.Find(Selector,undefined);
    return Result;
  };
  this.El = function (Tag, Cls, Text) {
    var Result = null;
    Result = pas.chat_shared.El(Tag,Cls,Text);
    return Result;
  };
  this.Button = function (Cls, Words, Work) {
    var Result = null;
    Result = $mod.El("button",Cls,Words);
    Result.type = "button";
    $mod.Hear(Result,"click",function (E) {
      Work();
    });
    return Result;
  };
  this.Hear = function (Node, Name, Work) {
    Node.addEventListener(Name,Work);
  };
  this.SetClass = function (Node, Name, Present) {
    if (Present) {
      Node.classList.add(Name)}
     else Node.classList.remove(Name);
  };
  this.SetTop = function (Node, Value) {
    Node["scrollTop"] = Value;
  };
  this.IconBtn = function (Name, Title, Cls) {
    var Result = null;
    Result = pas.chat_shared.IconButton(Name,Title,Cls);
    return Result;
  };
  this.Ask = async function (Url, Fields) {
    var Result = undefined;
    Result = JSON.parse(await pas.chat_shared.Post(Url,Fields));
    return Result;
  };
  this.FindBuffer = function (Id) {
    var Result = null;
    var N = null;
    var B = null;
    Result = null;
    if ($mod.Data === null) return Result;
    for (var $in = $mod.Data.networks, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      N = $in[$l];
      for (var $in1 = N.buffers, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
        B = $in1[$l1];
        if (B.id === Id) return B;
      };
    };
    return Result;
  };
  this.NetOf = function (B) {
    var Result = null;
    var N = null;
    var Other = null;
    Result = null;
    if (($mod.Data === null) || (B === null)) return Result;
    for (var $in = $mod.Data.networks, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      N = $in[$l];
      for (var $in1 = N.buffers, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
        Other = $in1[$l1];
        if (Other.id === B.id) return N;
      };
    };
    return Result;
  };
  this.ServerOf = function (N) {
    var Result = null;
    var B = null;
    Result = null;
    if (N === null) return Result;
    for (var $in = N.buffers, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      B = $in[$l];
      if (B.kind === "server") return B;
    };
    return Result;
  };
  this.Visible = function () {
    var Result = false;
    Result = !document.hidden;
    return Result;
  };
  this.Shown = function () {
    var Result = false;
    Result = pas.chat_shared.S.view === "irc";
    return Result;
  };
  this.MessageMenu = function (Anchor, Items, Head, X, Y) {
    pas.chat_shared.PopMenu(Anchor,Items,pas.JS.New(["cls","msgmenu","head",Head,"x",X,"y",Y]));
  };
  this.Item = function (Words, Work, Icon, Cls) {
    var Result = null;
    Result = Array.of(Words,Work,Icon,Cls);
    return Result;
  };
  this.PlainText = function (Text) {
    var Result = "";
    Result = Text.replace($impl.Codes,"");
    return Result;
  };
  this.PutText = function (Into, Text) {
    var Pieces = [];
    var Piece = "";
    var I = 0;
    var Stop = 0;
    Pieces = $mod.PlainText(Text).split($impl.Address);
    for (var $l = 0, $end = rtl.length(Pieces) - 1; $l <= $end; $l++) {
      I = $l;
      Piece = Pieces[I];
      if (Piece === "") continue;
      Stop = 0;
      if (pas.System.Odd(I)) Stop = $impl.AddressEnd(Piece);
      if (Stop > (pas.System.Pos("://",Piece) + 2)) {
        $impl.PutLink(Into,pas.System.Copy(Piece,1,Stop));
        Piece = pas.System.Copy(Piece,Stop + 1,Piece.length);
      };
      if (Piece !== "") Into.appendChild(document.createTextNode(Piece));
    };
  };
  this.NickClass = function (Nick) {
    var Result = "";
    Result = "nick nick-" + String(window.Side.hue(Nick.toLowerCase()) % 10);
    return Result;
  };
  this.Small = function (Name) {
    var Result = "";
    Result = Name.toLowerCase();
    return Result;
  };
  this.SameName = function (A, B) {
    var Result = false;
    Result = $mod.Small(A) === $mod.Small(B);
    return Result;
  };
  this.Stored = function (Key) {
    var Result = "";
    var Value = undefined;
    Result = "";
    try {
      Value = window.localStorage.getItem("myirc-" + Key);
      if (Boolean(Value)) Result = String(Value);
    } catch ($e) {
    };
    return Result;
  };
  this.Store = function (Key, Value) {
    try {
      window.localStorage.setItem("myirc-" + Key,Value);
    } catch ($e) {
    };
  };
  $mod.$implcode = function () {
    $impl.Codes = null;
    $impl.Address = null;
    $impl.PutLink = function (Into, Url) {
      var A = null;
      A = $mod.El("a","",Url);
      A.setAttribute("href",Url);
      A.setAttribute("target","_blank");
      A.setAttribute("rel","noopener noreferrer nofollow");
      Into.appendChild(A);
    };
    $impl.Many = function (Text, What) {
      var Result = 0;
      Result = Text.split(What).length;
      return Result;
    };
    $impl.AddressEnd = function (Url) {
      var Result = 0;
      var C = "";
      Result = Url.length;
      while (Result > 0) {
        C = Url.charAt(Result - 1);
        if (pas.System.Pos(C,'.,;:!?\'"*') > 0) {
          Result -= 1}
         else if ((C === ")") && ($impl.Many(pas.System.Copy(Url,1,Result),"(") < $impl.Many(pas.System.Copy(Url,1,Result),")"))) {
          Result -= 1}
         else if ((C === "]") && ($impl.Many(pas.System.Copy(Url,1,Result),"[") < $impl.Many(pas.System.Copy(Url,1,Result),"]"))) {
          Result -= 1}
         else break;
      };
      return Result;
    };
  };
  $mod.$init = function () {
    $impl.Codes = new RegExp("\\x03(?:\\d{1,2}(?:,\\d{1,2})?)?|\\x04(?:[0-9a-fA-F]{6}(?:,[0-9a-fA-F]{6})?)?|[\\x00-\\x08\\x0a-\\x1f\\x7f]","g");
    $impl.Address = new RegExp('(https?:\\/\\/[^\\s<>"]+)',"i");
  };
},["Types"]);
rtl.module("myirc_people",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.ShowPeople = function () {
    window.clearTimeout($impl.Timer);
    $impl.Timer = 0;
    if (!$impl.Here()) return;
    if (pas.chat_panels.PeopleRest()) $impl.OpenList("members bridged resting");
    $impl.Load();
  };
  this.PeopleChanged = function () {
    if (!$impl.Here() || ($impl.Timer !== 0) || !pas.myirc_shared.Visible()) return;
    $impl.Timer = window.setTimeout(function () {
      $impl.Load();
    },pas.System.Trunc(Math.max(0,($impl.AskedAt + 2500) - Date.now())));
  };
  this.PeopleHere = function () {
    var Result = null;
    var P = null;
    Result = null;
    if (!$impl.Here() || !pas.myirc_shared.Cur.joined || ($impl.PeopleOf !== pas.myirc_shared.Cur.id) || (rtl.length($impl.People) === 0)) return Result;
    Result = new Map();
    for (var $in = $impl.People, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      P = $in[$l];
      Result.set(pas.myirc_shared.Small(P.name),P);
    };
    return Result;
  };
  this.PeopleNames = function () {
    var Result = null;
    var P = null;
    Result = new Array();
    if ((pas.myirc_shared.Cur === null) || ($impl.PeopleOf !== pas.myirc_shared.Cur.id)) return Result;
    for (var $in = $impl.People, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      P = $in[$l];
      Result.push(P.name);
    };
    return Result;
  };
  this.PersonItems = function (Nick, Own) {
    var Result = null;
    var Mine = "";
    Result = new Array();
    Mine = "";
    if (pas.myirc_shared.CurNet !== null) Mine = $impl.RankOf(pas.myirc_shared.CurNet.me);
    if (Own || ((pas.myirc_shared.CurNet !== null) && pas.myirc_shared.SameName(Nick,pas.myirc_shared.CurNet.me))) {
      if ($impl.Here() && pas.myirc_shared.Cur.joined) {
        if (Mine === "") Result.push(pas.myirc_shared.Item(window.t("Give me voice"),function () {
          $impl.AskChanServ("VOICE");
        },"reply",""));
        if (Mine !== "operator") {
          Result.push(pas.myirc_shared.Item(window.t("Make me an operator"),function () {
            $impl.AskChanServ("OP");
          },"edit",""))}
         else Result.push(pas.myirc_shared.Item(window.t("Stop being an operator"),function () {
          $impl.DoCommand("/deop " + pas.myirc_shared.CurNet.me);
        },"close",""));
      };
      Result.push(pas.myirc_shared.Item(window.t("Who the network says you are"),function () {
        $impl.DoCommand("/whois " + pas.myirc_shared.CurNet.me);
      },"search",""));
      return Result;
    };
    if ((pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.kind === "channel")) Result.push(pas.myirc_shared.Item(window.t("Write their name"),function () {
      if ($impl.Listed() && !pas.chat_panels.PeopleRest()) pas.chat_shared.ClosePanel();
      pas.myirc_compose.AddName(Nick);
    },"edit",""));
    if ((pas.myirc_shared.Cur === null) || (pas.myirc_shared.Cur.kind !== "query") || !pas.myirc_shared.SameName(pas.myirc_shared.Cur.name,Nick)) Result.push(pas.myirc_shared.Item(window.t("Message %s",Nick),function () {
      $impl.DoCommand("/query " + Nick);
    },"reply",""));
    Result.push(pas.myirc_shared.Item(window.t("Who is this"),function () {
      $impl.DoCommand("/whois " + Nick);
    },"search",""));
    if ($impl.Here() && (Mine === "operator")) {
      if ($impl.RankOf(Nick) === "operator") {
        Result.push(pas.myirc_shared.Item(window.t("Take operator away"),function () {
          $impl.DoCommand("/deop " + Nick);
        },"people",""))}
       else Result.push(pas.myirc_shared.Item(window.t("Make operator"),function () {
        $impl.DoCommand("/op " + Nick);
      },"people",""));
      if ($impl.RankOf(Nick) === "voice") {
        Result.push(pas.myirc_shared.Item(window.t("Take voice away"),function () {
          $impl.DoCommand("/devoice " + Nick);
        },"people",""))}
       else if ($impl.RankOf(Nick) === "") Result.push(pas.myirc_shared.Item(window.t("Give voice"),function () {
        $impl.DoCommand("/voice " + Nick);
      },"people",""));
      Result.push(pas.myirc_shared.Item(window.t("Remove from the channel"),function () {
        $impl.Remove(Nick,false);
      },"close","bad"));
      Result.push(pas.myirc_shared.Item(window.t("Remove and ban"),function () {
        $impl.Remove(Nick,true);
      },"close","bad"));
    };
    Result.push(pas.myirc_shared.Item(window.t("Ignore"),function () {
      $impl.Ignore(Nick);
    },"close","bad"));
    return Result;
  };
  this.PeopleButton = function () {
    var Result = null;
    Result = pas.myirc_shared.IconBtn("people",window.t("Who is here"),"ircwho");
    $impl.Count = pas.myirc_shared.El("span","count",undefined);
    Result.appendChild($impl.Count);
    pas.myirc_shared.Hear(Result,"click",function (E) {
      $impl.Turn();
    });
    $impl.Draw();
    return Result;
  };
  $mod.$implcode = function () {
    $impl.GAP = 2500;
    $impl.List = null;
    $impl.There = null;
    $impl.People = [];
    $impl.PeopleOf = 0;
    $impl.Timer = 0;
    $impl.AskedAt = 0;
    $impl.Count = null;
    $impl.Shown_ = "";
    $impl.Here = function () {
      var Result = false;
      Result = (pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.kind === "channel");
      return Result;
    };
    $impl.Listed = function () {
      var Result = false;
      Result = ($impl.List !== null) && $impl.List.isConnected;
      return Result;
    };
    $impl.DoCommand = async function (Words) {
      if (pas.myirc_shared.Cur === null) return;
      await pas.myirc_compose.SayTo(pas.myirc_shared.Cur.id,Words,false);
    };
    $impl.Ignore = async function (Nick) {
      if ((pas.myirc_shared.Cur === null) || !window.confirm(window.t("Ignore %s? You will not see what they say. /unignore %s undoes it.",Nick,Nick))) return;
      if (await pas.myirc_compose.SayTo(pas.myirc_shared.Cur.id,"/ignore " + Nick,false)) pas.chat_shared.Toast(window.t("%s is ignored.",Nick),undefined);
    };
    $impl.RankOf = function (Nick) {
      var Result = "";
      var P = null;
      Result = "";
      if (!$impl.Here() || ($impl.PeopleOf !== pas.myirc_shared.Cur.id)) return Result;
      for (var $in = $impl.People, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        P = $in[$l];
        if (pas.myirc_shared.SameName(P.name,Nick)) return P.rank;
      };
      return Result;
    };
    $impl.AskChanServ = async function (What) {
      if ($impl.Here() && await pas.myirc_compose.SayTo(pas.myirc_shared.Cur.id,"/cs " + What + " " + pas.myirc_shared.Cur.name,true)) pas.chat_shared.Toast(window.t("Asked ChanServ."),undefined);
    };
    $impl.Remove = async function (Nick, Ban) {
      var Why = undefined;
      var Id = 0;
      var Verb = "";
      if (!$impl.Here()) return;
      Id = pas.myirc_shared.Cur.id;
      Verb = "/kick ";
      if (Ban) {
        Verb = "/kickban ";
        Why = window.prompt(window.t("Remove %s from %s and ban their address? You can add a reason, which everyone there sees.",Nick,pas.myirc_shared.Cur.name),"");
      } else Why = window.prompt(window.t("Remove %s from %s? You can add a reason, which everyone there sees.",Nick,pas.myirc_shared.Cur.name),"");
      if (pas.JS.isNull(Why)) return;
      await pas.myirc_compose.SayTo(Id,(Verb + Nick + " " + ("" + Why)).trim(),false);
    };
    $impl.Draw = function () {
      var Top = 0.0;
      var Now = "";
      function Add(Rank) {
        var P = null;
        var Row = null;
        var Who = null;
        var Dot = null;
        var Count = 0;
        Count = 0;
        for (var $in = $impl.People, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
          P = $in[$l];
          if (P.rank === Rank) Count += 1;
        };
        if (Count === 0) return;
        $impl.List.appendChild(pas.chat_panels.RankHead(Rank,Count));
        for (var $in1 = $impl.People, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
          P = $in1[$l1];
          if (P.rank !== Rank) continue;
          Row = pas.myirc_shared.El("button","person",undefined);
          Row.type = "button";
          Who = pas.myirc_shared.El("span","who",undefined);
          Dot = pas.myirc_shared.El("span","here-dot",undefined);
          Who.append(Dot,pas.chat_panels.RankMark(Rank),pas.myirc_shared.El("span","nick",pas.myirc_shared.PlainText(P.name)));
          Row.appendChild(Who);
          if (Boolean(P.away)) {
            Row.classList.add("m-away");
            Dot.title = window.t("away");
            Dot.setAttribute("role","img");
            Dot.setAttribute("aria-label",window.t("away"));
          };
          Row.title = pas.myirc_shared.PlainText(P.name);
          $impl.List.appendChild(Row);
        };
      };
      Now = "";
      if ($impl.Here() && ($impl.PeopleOf === pas.myirc_shared.Cur.id)) Now = String(rtl.length($impl.People));
      if ($impl.Count !== null) $impl.Count.textContent = Now;
      if (!$impl.Listed()) return;
      $impl.There.textContent = Now;
      if (Now === "") return;
      Now = JSON.stringify($impl.People);
      if (Now === $impl.Shown_) return;
      $impl.Shown_ = Now;
      Top = $impl.List.scrollTop;
      $impl.List.replaceChildren();
      Add("operator");
      Add("voice");
      Add("");
      if (rtl.length($impl.People) === 0) $impl.List.appendChild(pas.myirc_shared.El("p","notice",window.t("Nobody is listed.")));
      pas.myirc_shared.SetTop($impl.List,Top);
    };
    $impl.Load = async function () {
      var Id = 0;
      var Got = null;
      $impl.Timer = 0;
      if (!$impl.Here()) return;
      Id = pas.myirc_shared.Cur.id;
      $impl.AskedAt = Date.now();
      try {
        Got = await pas.chat_shared.Get("/api/myirc/people?buffer=" + String(Id));
      } catch ($e) {
        return;
      };
      if ((pas.myirc_shared.Cur === null) || (pas.myirc_shared.Cur.id !== Id)) return;
      $impl.People = Got.people;
      $impl.PeopleOf = Id;
      $impl.Draw();
      pas.myirc_lines.MarkHere();
    };
    $impl.OpenList = function (Cls) {
      var Box = null;
      var Head = null;
      Box = pas.chat_shared.OpenPanel(window.t("People"),Cls);
      pas.myirc_shared.Hear(Box.querySelector("header .iconbtn"),"click",function (E) {
        pas.chat_panels.KeepResting("off");
      });
      Head = pas.myirc_shared.El("h4","",pas.myirc_shared.Cur.name + " ");
      $impl.There = pas.myirc_shared.El("span","dim irccount",undefined);
      Head.appendChild($impl.There);
      $impl.List = pas.myirc_shared.El("div","memberlist irclist",undefined);
      pas.myirc_shared.Hear($impl.List,"click",function (E) {
        var Row = null;
        Row = E.target.closest(".person");
        if (Row !== null) pas.myirc_shared.MessageMenu(Row,$mod.PersonItems(Row.title,false),null,0,0);
      });
      Box.append(Head,$impl.List);
      $impl.Shown_ = "";
      $impl.Draw();
    };
    $impl.Turn = function () {
      if ($impl.Listed()) {
        pas.chat_panels.KeepResting("off");
        pas.chat_shared.ClosePanel();
        return;
      };
      pas.chat_panels.KeepResting("on");
      if (pas.chat_panels.PeopleRest()) {
        $impl.OpenList("members bridged resting")}
       else $impl.OpenList("members bridged");
    };
  };
},["chat_panels","myirc_compose","myirc_lines","myirc_main"]);
rtl.module("myirc_lines",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.ShowLines = async function () {
    var Mine = 0;
    var Answer = null;
    var Why = null;
    $impl.Generation += 1;
    Mine = $impl.Generation;
    window.clearTimeout($impl.RetryTimer);
    $impl.Lines = new Array();
    $impl.Known = new Set();
    $impl.Waiting = new Array();
    $impl.OpenFolds = new Set();
    $impl.More = true;
    $impl.LoadingOlder = false;
    $impl.Pinned = true;
    $impl.Below = 0;
    $impl.HiddenAfter = 0;
    $impl.NewAfter = 0;
    $impl.Body.replaceChildren();
    if (pas.myirc_shared.Cur === null) {
      $impl.Under.remove();
      $impl.Loading = false;
      $impl.Top.hidden = true;
      $impl.DrawDown();
      return;
    };
    if (pas.myirc_shared.Cur.unread > 0) $impl.NewAfter = pas.myirc_shared.Cur.read;
    $impl.Loading = true;
    $impl.DrawTop();
    $impl.DrawDown();
    try {
      Answer = await pas.chat_shared.Get("/api/myirc/lines?buffer=" + String(pas.myirc_shared.Cur.id) + "&limit=" + String(100));
      if (Mine !== $impl.Generation) return;
      $impl.Loading = false;
      $impl.More = Answer.more;
      $impl.Lines = Answer.lines;
      $impl.Known = new Set($impl.Lines.map(function (One, At, All) {
        var Result = undefined;
        Result = One.id;
        return Result;
      }));
      $impl.DrawAll();
      $impl.ToBottom();
      if (!pas.myirc_shared.Visible()) $mod.Hidden();
      $mod.MarkRead();
      if ($impl.Missed) {
        $mod.CatchUp()}
       else $impl.Flush();
      $impl.Fill();
    } catch ($e) {
      if (Mine !== $impl.Generation) return;
      $impl.Loading = false;
      Why = pas.myirc_shared.El("p","notice",window.t("The lines could not be loaded."));
      Why.append(document.createTextNode(" "),pas.myirc_shared.Button("",window.t("Try again"),function () {
        $mod.ShowLines();
      }));
      $impl.Body.replaceChildren(Why);
      $impl.Top.hidden = true;
    };
  };
  this.Arrived = function (L) {
    $impl.Waiting.push(L);
    if (($impl.FlushTimer === 0) && !$impl.Loading && !$impl.Missed) $impl.FlushTimer = window.setTimeout(rtl.createSafeCallback($impl,"Flush"),40);
  };
  this.Away = function () {
    $impl.Missed = true;
  };
  this.CatchUp = async function () {
    var Mine = 0;
    var After = 0;
    var Answer = null;
    var Done = false;
    if ((pas.myirc_shared.Cur === null) || $impl.Loading) return;
    if ($impl.Catching) {
      $impl.CatchAgain = true;
      return;
    };
    $impl.Catching = true;
    $impl.Missed = true;
    Mine = $impl.Generation;
    window.clearTimeout($impl.RetryTimer);
    Done = false;
    try {
      do {
        $impl.CatchAgain = false;
        do {
          After = $impl.LastId();
          Answer = await pas.chat_shared.Get("/api/myirc/lines?buffer=" + String(pas.myirc_shared.Cur.id) + "&after=" + String(After) + "&limit=" + String(200));
          if (Mine !== $impl.Generation) break;
          $impl.AddNew(Answer.lines);
        } while (!(!Answer.more || ($impl.LastId() === After)));
      } while (!(!$impl.CatchAgain || (Mine !== $impl.Generation)));
      Done = true;
    } catch ($e) {
      if (Mine === $impl.Generation) $impl.RetryTimer = window.setTimeout(function () {
        $mod.CatchUp();
      },5000);
    };
    $impl.Catching = false;
    if (Mine !== $impl.Generation) {
      if ($impl.Missed && !$impl.Loading) $mod.CatchUp();
      return;
    };
    if (Done && pas.myirc_shared.LiveOn) {
      $impl.Missed = false;
      $impl.Flush();
    };
  };
  this.GoDown = function () {
    $impl.Pinned = true;
    $impl.Below = 0;
    $impl.ToBottom();
    $impl.DrawDown();
  };
  this.Hidden = function () {
    $impl.HiddenAfter = $impl.LastId();
  };
  this.MarkRead = function () {
    if ((pas.myirc_shared.Cur === null) || !pas.myirc_shared.Visible() || ($impl.ReadTimer !== 0)) return;
    $impl.ReadTimer = window.setTimeout(function () {
      var B = null;
      var Id = 0;
      var Sent = 0;
      $impl.ReadTimer = 0;
      if ((pas.myirc_shared.Cur === null) || !pas.myirc_shared.Visible() || $impl.Loading) return;
      B = pas.myirc_shared.Cur;
      Id = $impl.LastId();
      Sent = B.read;
      if ($impl.ReadSent.has(B.id)) Sent = pas.System.Trunc(Math.max(Sent,rtl.trunc($impl.ReadSent.get(B.id))));
      if (Id <= Sent) return;
      $impl.SendRead(B,Id);
    },400);
  };
  this.Speakers = function () {
    var Result = null;
    var Seen = null;
    var I = 0;
    Seen = new Set();
    for (var $l = $impl.Lines.length - 1; $l >= 0; $l--) {
      I = $l;
      if ($mod.IsTalk($impl.LineAt(I)) && !$impl.LineAt(I).self) Seen.add($impl.LineAt(I).nick);
    };
    Result = Array.from(Seen);
    return Result;
  };
  this.MarkHere = function () {
    var There = null;
    var Later = null;
    var Rows = null;
    var R = null;
    var L = null;
    var P = null;
    var I = 0;
    var Nick = "";
    var Title = "";
    var Known_ = false;
    There = pas.myirc_people.PeopleHere();
    Known_ = There !== null;
    Later = new Map();
    Rows = Array.from($impl.Body.querySelectorAll(".ircline"));
    for (var $l = Rows.length - 1; $l >= 0; $l--) {
      I = $l;
      R = Rows[I];
      L = R.line;
      if (L.kind === "nick") {
        Nick = pas.myirc_shared.Small(L.text);
        if (Later.has(Nick)) {
          Later.set(pas.myirc_shared.Small(L.nick),Later.get(Nick))}
         else Later.set(pas.myirc_shared.Small(L.nick),L.text);
        continue;
      };
      if (!$mod.IsTalk(L) || (pas.System.Pos(".",L.nick) > 0)) continue;
      R.now = "";
      Title = pas.myirc_shared.PlainText(L.nick);
      P = null;
      if (Known_) {
        Nick = L.nick;
        if (L.self && (pas.myirc_shared.CurNet !== null)) {
          Nick = pas.myirc_shared.CurNet.me}
         else if (!There.has(pas.myirc_shared.Small(Nick)) && Later.has(pas.myirc_shared.Small(Nick)) && There.has(pas.myirc_shared.Small("" + Later.get(pas.myirc_shared.Small(Nick))))) {
          Nick = "" + Later.get(pas.myirc_shared.Small(Nick));
          R.now = Nick;
        };
        if (There.has(pas.myirc_shared.Small(Nick))) P = There.get(pas.myirc_shared.Small(Nick));
        Title = $impl.Standing(Nick,P);
        if (R.now !== "") Title = window.t("%s, now called %s",L.nick,R.now) + ". " + Title;
      };
      R.about = Title;
      R.who.title = Title;
      pas.myirc_shared.SetClass(R.who,"m-here",P !== null);
      pas.myirc_shared.SetClass(R.who,"m-gone",Known_ && (P === null));
      pas.myirc_shared.SetClass(R.who,"m-away",(P !== null) && Boolean(P.away));
      pas.myirc_shared.SetClass(R.who,"m-op",(P !== null) && (P.rank === "operator"));
      pas.myirc_shared.SetClass(R.who,"m-voice",(P !== null) && (P.rank === "voice"));
    };
  };
  this.PutLines = function () {
    pas.chat_shared.Stream.append($impl.Top,$impl.Body);
    pas.myirc_shared.Find("#typing").before($impl.Under);
  };
  this.StartLines = function () {
    $impl.ReadSent = new Map();
    $impl.Lines = new Array();
    $impl.Known = new Set();
    $impl.Waiting = new Array();
    $impl.OpenFolds = new Set();
    $impl.Box = pas.chat_shared.Stream;
    $impl.Top = pas.myirc_shared.El("p","notice irctop",undefined);
    $impl.Body = pas.myirc_shared.El("div","irclines",undefined);
    $impl.Down = pas.myirc_shared.Button("","",$mod.GoDown);
    $impl.Down.id = "ircdown";
    $impl.Down.hidden = true;
    $impl.Under = pas.myirc_shared.El("div","ircunder",undefined);
    $impl.Under.appendChild($impl.Down);
    pas.myirc_shared.Hear($impl.Box,"scroll",rtl.createSafeCallback($impl,"Scrolled"));
    (new ResizeObserver(function () {
      $impl.Fill();
    })).observe($impl.Box);
    pas.myirc_shared.Hear($impl.Box,"click",function (E) {
      var Row = null;
      var Hit = null;
      Row = E.target.closest(".ircline");
      if ((Row === null) || (pas.myirc_shared.Cur === null)) return;
      Hit = E.target.closest(".more");
      if (Hit !== null) {
        $impl.LineMenu(Row,Hit,0,0)}
       else {
        Hit = E.target.closest(".nick");
        if (Hit !== null) $impl.NameMenu(Row,Hit);
      };
    });
    pas.myirc_shared.Hear($impl.Box,"contextmenu",function (E) {
      var Row = null;
      Row = E.target.closest(".ircline");
      if ((Row === null) || (pas.myirc_shared.Cur === null) || E.shiftKey || !Boolean(Row.querySelector(".more")) || Boolean(E.target.closest("a")) || !window.getSelection().isCollapsed) return;
      E.preventDefault();
      $impl.LineMenu(Row,Row,E.clientX,E.clientY);
    });
  };
  this.IsTalk = function (L) {
    var Result = false;
    Result = (L.kind === "msg") || (L.kind === "action") || (L.kind === "notice");
    return Result;
  };
  this.ShowLine = function (Id) {
    var Result = false;
    var Node = null;
    Node = $impl.Body.querySelector('.ircline[data-id="' + String(Id) + '"]');
    Result = Node !== null;
    if (!Result) return Result;
    Node.scrollIntoView(pas.JS.New(["block","center"]));
    Node.classList.remove("flash");
    window.setTimeout(function () {
      Node.classList.add("flash");
    },20);
    return Result;
  };
  $mod.$implcode = function () {
    $impl.PAGE = 100;
    $impl.AT_ONCE = 200;
    $impl.KEEP = 1500;
    $impl.KEEP_AFTER = 500;
    $impl.KEEP_ALL = 6000;
    $impl.Box = null;
    $impl.Top = null;
    $impl.Body = null;
    $impl.Under = null;
    $impl.Down = null;
    $impl.Lines = null;
    $impl.Known = null;
    $impl.Waiting = null;
    $impl.More = false;
    $impl.Loading = false;
    $impl.LoadingOlder = false;
    $impl.Catching = false;
    $impl.CatchAgain = false;
    $impl.Missed = true;
    $impl.Generation = 0;
    $impl.Pinned = true;
    $impl.Below = 0;
    $impl.NewAfter = 0;
    $impl.HiddenAfter = 0;
    $impl.FlushTimer = 0;
    $impl.ReadTimer = 0;
    $impl.RetryTimer = 0;
    $impl.ReadSent = null;
    $impl.OpenFolds = null;
    $impl.LastDay = "";
    $impl.LastFold = null;
    $impl.NewDrawn = false;
    $impl.LineAt = function (I) {
      var Result = null;
      Result = $impl.Lines[I];
      return Result;
    };
    $impl.LastId = function () {
      var Result = 0;
      if ($impl.Lines.length === 0) {
        Result = 0}
       else Result = $impl.LineAt($impl.Lines.length - 1).id;
      return Result;
    };
    $impl.Folds = function (L) {
      var Result = false;
      Result = (L.kind === "join") || (L.kind === "part") || (L.kind === "quit") || (L.kind === "nick") || (L.kind === "mode") || (L.kind === "whois");
      return Result;
    };
    $impl.FoldOf = function (L) {
      var Result = "";
      if (L.kind === "whois") {
        Result = L.nick}
       else Result = "";
      return Result;
    };
    $impl.Event = function (L) {
      var Result = "";
      var At = 0;
      Result = L.text;
      if (L.kind === "join") {
        Result = window.t("%s joined",L.nick)}
       else if (L.kind === "part") {
        if (L.text === "") {
          Result = window.t("%s left",L.nick)}
         else Result = window.t("%s left (%s)",L.nick,L.text);
      } else if (L.kind === "quit") {
        if (L.text === "") {
          Result = window.t("%s quit",L.nick)}
         else Result = window.t("%s quit (%s)",L.nick,L.text);
      } else if (L.kind === "nick") {
        Result = window.t("%s is now %s",L.nick,L.text)}
       else if (L.kind === "topic") {
        if (L.text === "") {
          Result = window.t("%s removed the topic",L.nick)}
         else Result = window.t("%s set the topic: %s",L.nick,L.text);
      } else if (L.kind === "mode") {
        if (L.nick === "") {
          Result = window.t("Mode %s",L.text)}
         else Result = window.t("%s set mode %s",L.nick,L.text);
      } else if (L.kind === "kick") {
        At = pas.System.Pos(": ",L.text);
        if (At === 0) {
          Result = window.t("%s removed %s",L.nick,L.text.replace(new RegExp(":$"),""))}
         else Result = window.t("%s removed %s (%s)",L.nick,pas.System.Copy(L.text,1,At - 1),pas.System.Copy(L.text,At + 2,L.text.length));
      };
      return Result;
    };
    $impl.MarkMe = function (Words) {
      var Inside = null;
      var Nodes = null;
      var Node = null;
      var Text = "";
      var Nick = "";
      var I = 0;
      var At = 0;
      var Next = 0;
      if ((pas.myirc_shared.CurNet === null) || (pas.myirc_shared.CurNet.me === "")) return;
      Nick = pas.myirc_shared.CurNet.me;
      Inside = new RegExp("[\\w\\-\\[\\]\\`^{}|]");
      Nodes = Array.from(Words.childNodes);
      for (var $l = 0, $end = Nodes.length - 1; $l <= $end; $l++) {
        I = $l;
        Node = Nodes[I];
        if (Node.nodeType !== 3) continue;
        Text = Node.textContent;
        At = pas.System.Pos(pas.myirc_shared.Small(Nick),pas.myirc_shared.Small(Text));
        while (At > 0) {
          Next = At + Nick.length;
          if (!Inside.test(pas.System.Copy(Text,At - 1,(At > 1) + 0)) && !Inside.test(pas.System.Copy(Text,Next,1))) {
            Words.insertBefore(document.createTextNode(pas.System.Copy(Text,1,At - 1)),Node);
            Words.insertBefore(pas.myirc_shared.El("b","you",pas.System.Copy(Text,At,Nick.length)),Node);
            Node.textContent = pas.System.Copy(Text,Next,Text.length);
            break;
          };
          At = pas.System.Pos$1(pas.myirc_shared.Small(Nick),pas.myirc_shared.Small(Text),Next);
        };
      };
    };
    $impl.PutEvent = function (Into, L) {
      var Words = "";
      var Name = "";
      var At = 0;
      var Who = null;
      Words = pas.myirc_shared.PlainText($impl.Event(L));
      if (L.kind === "nick") {
        Name = pas.myirc_shared.PlainText(L.text)}
       else Name = pas.myirc_shared.PlainText(L.nick);
      if (L.kind === "nick") {
        At = Words.lastIndexOf(Name) + 1}
       else At = pas.System.Pos(Name,Words);
      if ((Name === "") || (At === 0) || (pas.System.Pos(".",Name) > 0) || (L.kind === "info") || (L.kind === "error")) {
        pas.myirc_shared.PutText(Into,$impl.Event(L));
        return;
      };
      Who = pas.myirc_shared.El("span","nick",Name);
      Who.title = Name;
      pas.myirc_shared.PutText(Into,pas.System.Copy(Words,1,At - 1));
      Into.appendChild(Who);
      pas.myirc_shared.PutText(Into,pas.System.Copy(Words,At + Name.length,Words.length));
    };
    $impl.Row = function (L, date) {
      var Result = null;
      var Time = null;
      var Who = null;
      var Words = null;
      var Cls = "";
      Cls = "ircline is-" + L.kind;
      if (!$mod.IsTalk(L)) Cls = Cls + " event";
      if (L.mention) Cls = Cls + " mention";
      if (L.self) Cls = Cls + " own";
      Result = pas.myirc_shared.El("div",Cls,undefined);
      Result.dataset["id"] = String(L.id);
      Result.line = L;
      Time = pas.myirc_shared.El("time","",undefined);
      if (!isNaN(date.getTime())) {
        Time.textContent = pas.chat_shared.Clock(L.at);
        Time.title = window.dateTimeText(L.at);
      };
      Result.appendChild(Time);
      if ($mod.IsTalk(L)) {
        Result.appendChild(pas.myirc_shared.IconBtn("down",window.t("More"),"more"))}
       else Result.appendChild(pas.myirc_shared.El("span","nomore",undefined));
      Words = pas.myirc_shared.El("div","words",undefined);
      Words.dir = "auto";
      if ($mod.IsTalk(L)) {
        Who = pas.myirc_shared.El("span",pas.myirc_shared.NickClass(L.nick),pas.myirc_shared.PlainText(L.nick));
        Who.dir = "auto";
        Who.title = pas.myirc_shared.PlainText(L.nick);
        Result.who = Who;
        if (L.kind === "msg") {
          Result.appendChild(Who)}
         else {
          if (L.kind === "action") {
            Result.appendChild(pas.myirc_shared.El("span","mark","*"))}
           else Result.appendChild(pas.myirc_shared.El("span","mark",window.t("notice")));
          Words.append(Who,document.createTextNode(" "));
        };
        pas.myirc_shared.PutText(Words,L.text);
        if (L.mention) $impl.MarkMe(Words);
      } else {
        Result.appendChild(pas.myirc_shared.El("span","mark",undefined));
        $impl.PutEvent(Words,L);
      };
      Result.appendChild(Words);
      return Result;
    };
    $impl.OpenFold = function (F, Open) {
      var I = 0;
      F.list.hidden = !Open;
      F.button.setAttribute("aria-expanded",String(Open));
      for (var $l = 0, $end = F.ids.length - 1; $l <= $end; $l++) {
        I = $l;
        if (Open) {
          $impl.OpenFolds.add(F.ids[I])}
         else $impl.OpenFolds.delete(F.ids[I]);
      };
    };
    $impl.NewFold = function () {
      var Result = null;
      var F = null;
      F = pas.JS.New(["box",pas.myirc_shared.El("div","ircfold",undefined),"button",pas.myirc_shared.El("button","foldline",undefined),"list",pas.myirc_shared.El("div","foldlines",undefined),"ids",new Array(),"about","","facts",new Array(),"counts",pas.JS.New(["join",0,"left",0,"nick",0,"mode",0])]);
      F.button.type = "button";
      F.button.hidden = true;
      F.box.append(F.button,F.list);
      pas.myirc_shared.Hear(F.button,"click",function (E) {
        $impl.OpenFold(F,F.list.hidden);
        if ($impl.Pinned) $impl.Box.scrollTop = $impl.Box.scrollHeight;
        $impl.Fill();
      });
      Result = F;
      return Result;
    };
    $impl.PutInFold = function (F, L, date) {
      var Kind = "";
      var Words = "";
      function PutFact() {
        var Fact = "";
        Fact = L.text;
        if (pas.System.Pos(L.nick + " ",Fact) === 1) Fact = pas.System.Copy(Fact,L.nick.length + 2,Fact.length);
        if ((new RegExp("^(is logged in as|is away|has been idle)")).test(Fact)) F.facts.push(Fact.replace(new RegExp("^(is|has been) "),""));
        Words = window.t("Who is %s",pas.myirc_shared.PlainText(L.nick));
        if (F.facts.length > 0) Words = Words + ": " + pas.myirc_shared.PlainText(F.facts.join(", "));
      };
      function Say(Name, One, Many) {
        var N = 0;
        N = rtl.trunc(F.counts[Name]);
        if (N === 0) return;
        if (Words !== "") Words = Words + ", ";
        Words = Words + window.tn(N,One,Many);
      };
      F.list.appendChild($impl.Row(L,date));
      F.ids.push(L.id);
      F.box.dataset["id"] = String(L.id);
      Kind = L.kind;
      if ((Kind === "part") || (Kind === "quit")) Kind = "left";
      if (Kind === "whois") {
        PutFact()}
       else F.counts[Kind] = rtl.trunc(F.counts[Kind]) + 1;
      if (F.ids.length < 2) return;
      if (Kind !== "whois") Words = "";
      Say("join","%d joined","%d joined");
      Say("left","%d left","%d left");
      Say("nick","%d changed nick","%d changed nick");
      Say("mode","%d mode change","%d mode changes");
      F.button.textContent = Words;
      if (F.button.hidden) {
        F.button.hidden = false;
        $impl.OpenFold(F,$impl.OpenFolds.has(F.ids[0]) || $impl.OpenFolds.has(L.id));
      } else if ($impl.OpenFolds.has(L.id)) {
        $impl.OpenFold(F,true)}
       else if (!F.list.hidden) $impl.OpenFolds.add(L.id);
    };
    $impl.Draw = function (L, Into) {
      var date = null;
      var Day = "";
      date = new Date(L.at);
      Day = date.toDateString();
      if (Day !== $impl.LastDay) {
        $impl.LastDay = Day;
        $impl.LastFold = null;
        if (!isNaN(date.getTime())) Into.appendChild(pas.myirc_shared.El("div","day",pas.chat_shared.DayLabel(date)));
      };
      if (!$impl.NewDrawn && ($impl.NewAfter > 0) && (L.id > $impl.NewAfter) && $mod.IsTalk(L) && !L.self && (!$impl.More || ($impl.LineAt(0).id <= $impl.NewAfter))) {
        $impl.NewDrawn = true;
        $impl.LastFold = null;
        Into.appendChild(pas.myirc_shared.El("div","divider",window.t("new")));
      };
      if ($impl.Folds(L)) {
        if (($impl.LastFold === null) || ($impl.LastFold.about !== $impl.FoldOf(L))) {
          $impl.LastFold = $impl.NewFold();
          $impl.LastFold.about = $impl.FoldOf(L);
          Into.appendChild($impl.LastFold.box);
        };
        $impl.PutInFold($impl.LastFold,L,date);
      } else {
        $impl.LastFold = null;
        Into.appendChild($impl.Row(L,date));
      };
    };
    $impl.DrawTop = function () {
      $impl.Top.hidden = $impl.Loading || (($impl.Lines.length === 0) && $impl.More);
      if ($impl.LoadingOlder) {
        $impl.Top.textContent = window.t("Loading older lines...")}
       else if ($impl.More) {
        $impl.Top.replaceChildren(pas.myirc_shared.Button("small-link",window.t("Show older lines"),function () {
          $impl.LoadOlder();
        }))}
       else if ($impl.Lines.length === 0) {
        $impl.Top.textContent = window.t("Nothing here yet.")}
       else $impl.Top.textContent = window.t("This is the oldest line kept for you.");
    };
    $impl.DrawDown = function () {
      $impl.Down.hidden = $impl.Pinned;
      if ($impl.Below > 0) {
        $impl.Down.textContent = window.tn($impl.Below,"%d new message","%d new messages")}
       else $impl.Down.textContent = window.t("To the newest");
      pas.myirc_shared.SetClass($impl.Down,"fresh",$impl.Below > 0);
    };
    $impl.DrawAll = function () {
      var Fresh = null;
      var I = 0;
      $impl.LastDay = "";
      $impl.LastFold = null;
      $impl.NewDrawn = false;
      Fresh = document.createDocumentFragment();
      for (var $l = 0, $end = $impl.Lines.length - 1; $l <= $end; $l++) {
        I = $l;
        $impl.Draw($impl.LineAt(I),Fresh);
      };
      $impl.Body.replaceChildren(Fresh);
      $impl.DrawTop();
      $mod.MarkHere();
    };
    $impl.ToBottom = function () {
      pas.chat_shared.Stream.pinned = true;
      $impl.Box.scrollTop = $impl.Box.scrollHeight;
    };
    $impl.Standing = function (Nick, P) {
      var Result = "";
      if (!Boolean(P)) return window.t("%s is not here now",Nick);
      if (Boolean(P.away)) {
        Result = window.t("%s is here, but away",Nick)}
       else Result = window.t("%s is here now",Nick);
      if (P.rank !== "") Result = Result + " (" + window.t(P.rank) + ")";
      return Result;
    };
    $impl.NameMenu = function (R, Anchor) {
      var Nick = "";
      var Head = null;
      Head = null;
      if (!Boolean(R.who)) {
        Nick = Anchor.title}
       else {
        Nick = R.line.nick;
        if (Boolean(R.now)) Nick = R.now;
        if (R.who.classList.contains("m-here") || R.who.classList.contains("m-gone")) Head = pas.myirc_shared.El("div","when",R.about);
      };
      pas.myirc_shared.MessageMenu(Anchor,pas.myirc_people.PersonItems(Nick,R.line.self),Head,0,0);
    };
    $impl.Insert = function (L) {
      var I = 0;
      I = $impl.Lines.length;
      while ((I > 0) && ($impl.LineAt(I - 1).id > L.id)) I -= 1;
      $impl.Lines.splice(I,0,L);
    };
    $impl.AddNew = function (List) {
      var Fresh = null;
      var Drawn = null;
      var L = null;
      var I = 0;
      var Talk = 0;
      var Again = false;
      Again = false;
      Talk = 0;
      Drawn = new Array();
      for (var $l = 0, $end = List.length - 1; $l <= $end; $l++) {
        I = $l;
        L = List[I];
        if ($impl.Known.has(L.id)) continue;
        $impl.Known.add(L.id);
        if (L.id > $impl.LastId()) {
          $impl.Lines.push(L)}
         else {
          $impl.Insert(L);
          Again = true;
        };
        Drawn.push(L);
        if ($mod.IsTalk(L)) {
          Talk += 1;
          if (($impl.HiddenAfter > 0) && !pas.myirc_shared.Visible() && !L.self) {
            $impl.NewAfter = $impl.HiddenAfter;
            $impl.HiddenAfter = 0;
            Again = true;
          };
        };
      };
      if (Drawn.length === 0) return;
      if ($impl.Pinned && ((($impl.Lines.length > 1500) && ($impl.Box.scrollHeight > (3 * $impl.Box.clientHeight))) || ($impl.Lines.length > 6000))) {
        $impl.Lines = $impl.Lines.slice($impl.Lines.length - 500);
        $impl.Known = new Set($impl.Lines.map(function (One, At, All) {
          var Result = undefined;
          Result = One.id;
          return Result;
        }));
        $impl.More = true;
        Again = true;
      };
      if (Again) {
        $impl.DrawAll()}
       else {
        Fresh = document.createDocumentFragment();
        for (var $l1 = 0, $end1 = Drawn.length - 1; $l1 <= $end1; $l1++) {
          I = $l1;
          $impl.Draw(Drawn[I],Fresh);
        };
        $impl.Body.appendChild(Fresh);
        $impl.DrawTop();
        $mod.MarkHere();
      };
      if ($impl.Pinned) {
        $impl.ToBottom()}
       else {
        $impl.Below = $impl.Below + Talk;
        $impl.DrawDown();
      };
      $mod.MarkRead();
      $impl.Fill();
    };
    $impl.Flush = function () {
      var List = null;
      $impl.FlushTimer = 0;
      if ($impl.Loading || $impl.Missed) return;
      List = $impl.Waiting;
      $impl.Waiting = new Array();
      $impl.AddNew(List);
    };
    $impl.Spot = function (Under) {
      var Result = "";
      var Edge = 0.0;
      var Nodes = null;
      var R = null;
      var I = 0;
      Result = "";
      Under.set(0);
      Edge = $impl.Box.getBoundingClientRect().top;
      Nodes = Array.from($impl.Body.children);
      for (var $l = 0, $end = Nodes.length - 1; $l <= $end; $l++) {
        I = $l;
        R = Nodes[I].getBoundingClientRect();
        if ((R.bottom <= Edge) || !Boolean(Nodes[I].dataset["id"])) continue;
        Under.set(R.top - Edge);
        return Nodes[I].dataset["id"];
      };
      return Result;
    };
    $impl.TooFew = function () {
      var Result = false;
      Result = ($impl.Box.clientHeight > 0) && ($impl.Box.scrollHeight <= ($impl.Box.clientHeight + 1));
      return Result;
    };
    $impl.Fill = function () {
      if ((pas.myirc_shared.Cur !== null) && $impl.TooFew() && ($impl.Lines.length < 6000)) $impl.LoadOlder();
    };
    $impl.LoadOlder = async function () {
      var Mine = 0;
      var Before = 0;
      var Answer = null;
      var Place = "";
      var Under = 0.0;
      var Node = null;
      var Fold = null;
      var Good = false;
      if ($impl.Loading || $impl.LoadingOlder || !$impl.More || ($impl.Lines.length === 0)) return;
      Mine = $impl.Generation;
      $impl.LoadingOlder = true;
      Good = false;
      $impl.DrawTop();
      try {
        Before = $impl.LineAt(0).id;
        Answer = await pas.chat_shared.Get("/api/myirc/lines?buffer=" + String(pas.myirc_shared.Cur.id) + "&before=" + String(Before) + "&limit=" + String(100));
        if (Mine !== $impl.Generation) return;
        $impl.LoadingOlder = false;
        if ($impl.LineAt(0).id === Before) {
          Place = $impl.Spot({get: function () {
              return Under;
            }, set: function (v) {
              Under = v;
            }});
          $impl.More = Answer.more && (Answer.lines.length > 0);
          $impl.Lines = Answer.lines.concat($impl.Lines);
          Answer.lines.forEach(function (One, At, All) {
            $impl.Known.add(One.id);
          });
          $impl.DrawAll();
          if ($impl.Pinned) {
            $impl.ToBottom()}
           else if (Place !== "") {
            Node = $impl.Body.querySelector('[data-id="' + Place + '"]');
            if (Node !== null) {
              Fold = Node.closest(".ircfold");
              if (Fold !== null) Node = Fold;
              pas.myirc_shared.SetTop($impl.Box,($impl.Box.scrollTop + Node.getBoundingClientRect().top) - $impl.Box.getBoundingClientRect().top - Under);
            };
          };
        };
        Good = true;
      } catch ($e) {
        if (Mine !== $impl.Generation) return;
        $impl.LoadingOlder = false;
        $impl.DrawTop();
        pas.chat_shared.Failed($e);
      };
      if (!Good) return;
      if (!$impl.Pinned && ($impl.Box.scrollTop < 300)) {
        $impl.LoadOlder()}
       else $impl.Fill();
    };
    $impl.Scrolled = function (E) {
      var Was = false;
      if (pas.myirc_shared.Cur === null) return;
      Was = $impl.Pinned;
      $impl.Pinned = pas.chat_shared.Stream.pinned;
      if ($impl.Pinned) $impl.Below = 0;
      if (Was !== $impl.Pinned) $impl.DrawDown();
      if (!$impl.Pinned && ($impl.Box.scrollTop < 300)) $impl.LoadOlder();
    };
    $impl.SendRead = async function (B, Id) {
      $impl.ReadSent.set(B.id,Id);
      B.read = Id;
      B.unread = 0;
      B.mentions = 0;
      pas.myirc_list.ListSoon();
      try {
        await pas.myirc_shared.Ask("/api/myirc/read",pas.JS.New(["buffer",B.id,"line",Id]));
      } catch ($e) {
        $impl.ReadSent.delete(B.id);
      };
    };
    $impl.React = async function (L, Kind) {
      try {
        await pas.myirc_shared.Ask("/api/myirc/react",pas.JS.New(["line",L.id,"kind",Kind]));
      } catch ($e) {
        pas.chat_shared.Failed($e);
      };
    };
    $impl.CopyLine = async function (L) {
      try {
        await window.navigator.clipboard.writeText(pas.myirc_shared.PlainText(L.text));
        pas.chat_shared.Toast(window.t("Copied"),undefined);
      } catch ($e) {
        pas.chat_shared.Toast(window.t("The browser did not allow copying."),"bad");
      };
    };
    $impl.Face = function (Id) {
      var Result = "";
      var $tmp = Id;
      if ($tmp === "liked") {
        Result = "👍"}
       else if ($tmp === "loved") {
        Result = "❤️"}
       else if ($tmp === "laughed") {
        Result = "😂"}
       else if ($tmp === "cheered") {
        Result = "🎉"}
       else if ($tmp === "notamused") {
        Result = "😒"}
       else {
        Result = "";
      };
      return Result;
    };
    $impl.Reactions = function (L) {
      var Result = null;
      var Row = null;
      var I = 0;
      function Add(R) {
        var B = null;
        B = pas.myirc_shared.Button("",$impl.Face(R.id),function () {
          pas.chat_shared.ClosePopMenu();
          $impl.React(L,R.id);
        });
        if ($impl.Face(R.id) === "") B.textContent = window.t(R.words);
        B.title = window.t(R.words);
        B.setAttribute("aria-label",window.t(R.words));
        Row.appendChild(B);
      };
      Result = pas.myirc_shared.El("div","ircreact",undefined);
      Row = pas.myirc_shared.El("div","emojis",undefined);
      for (var $l = 0, $end = rtl.length(pas.myirc_shared.Data.reactions) - 1; $l <= $end; $l++) {
        I = $l;
        Add(pas.myirc_shared.Data.reactions[I]);
      };
      Result.append(Row,pas.myirc_shared.El("div","when",window.t("Sent as a line everyone here sees")));
      return Result;
    };
    $impl.LineMenu = function (R, Anchor, X, Y) {
      var Items = null;
      var Head = null;
      var L = null;
      var Nick = "";
      L = R.line;
      Nick = L.nick;
      if (Boolean(R.now)) Nick = R.now;
      Items = new Array();
      Items.push(pas.myirc_shared.Item(window.t("Copy"),function () {
        $impl.CopyLine(L);
      },"copy",""));
      if (!L.self && (L.nick !== "") && (pas.myirc_shared.CurNet !== null)) Items = Items.concat(pas.myirc_people.PersonItems(Nick,false));
      Head = null;
      if (pas.myirc_shared.Cur.reactions && (pas.myirc_shared.Cur.kind !== "server") && !L.self && ((L.kind === "msg") || (L.kind === "action")) && (rtl.length(pas.myirc_shared.Data.reactions) > 0)) Head = $impl.Reactions(L);
      pas.myirc_shared.MessageMenu(Anchor,Items,Head,X,Y);
    };
  };
},["myirc_people","myirc_list"]);
rtl.module("myirc_compose",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.ShowBox = function () {
    var Words = undefined;
    $impl.KeepDraft();
    $impl.At = -1;
    $impl.Typed = "";
    $impl.Fits = null;
    if (pas.myirc_shared.Cur === null) {
      $impl.Hint.remove();
      $impl.Composer.remove();
      $impl.BoxOf = 0;
      return;
    };
    pas.myirc_shared.Find("#composer-area").append($impl.Hint,$impl.Composer);
    $impl.BoxOf = pas.myirc_shared.Cur.id;
    $impl.Private_ = (pas.myirc_shared.Cur.kind === "query") && (new RegExp("^([a-z]+serv|q|x)$","i")).test(pas.myirc_shared.Cur.name);
    Words = $impl.Drafts[String($impl.BoxOf)];
    if (!Boolean(Words)) Words = "";
    $impl.PutWords(String(Words));
    if (pas.myirc_shared.Cur.kind === "server") {
      $impl.Box.placeholder = window.t("Type a command, such as /join #channel")}
     else $impl.Box.placeholder = window.t("Message %s",pas.myirc_shared.Cur.name);
    $impl.Box.setAttribute("aria-label",$impl.Box.placeholder);
    $mod.DrawHint();
    $mod.FocusBox();
  };
  this.DrawHint = function () {
    var Words = "";
    var Later = "";
    var Do_ = null;
    var Not_ = null;
    $impl.Hint.replaceChildren();
    $impl.Hint.hidden = true;
    if ((pas.myirc_shared.Cur === null) || (pas.myirc_shared.CurNet === null)) return;
    Words = "";
    Do_ = null;
    Not_ = null;
    if (pas.myirc_shared.CurNet.state === "off") {
      Words = window.t("You are not connected to %s.",pas.myirc_shared.CurNet.name);
      Do_ = pas.myirc_shared.Button("",window.t("Connect"),function () {
        pas.myirc_main.SetActive(pas.myirc_shared.CurNet,true);
      });
    } else if (pas.myirc_shared.CurNet.state !== "on") {
      Words = pas.myirc_shared.CurNet.status;
      if (Words === "") Words = pas.myirc_main.StateWords(pas.myirc_shared.CurNet);
    } else if ((pas.myirc_shared.Cur.kind === "channel") && !pas.myirc_shared.Cur.joined) {
      Words = pas.myirc_shared.Cur.problem;
      if (Words === "") Words = window.t("You are not in this channel.");
      Do_ = pas.myirc_shared.Button("",window.t("Join"),function () {
        $mod.SayTo(pas.myirc_shared.Cur.id,"/join " + pas.myirc_shared.Cur.name,false);
      });
    } else if ((pas.myirc_shared.CurNet.account !== "") && !pas.myirc_shared.CurNet.certificate) {
      Later = "later-" + String(pas.myirc_shared.CurNet.id);
      if (pas.myirc_shared.Stored(Later) === pas.myirc_shared.CurNet.account) return;
      Words = window.t("Your %s login ends when the connection drops.",pas.myirc_shared.CurNet.name);
      Do_ = pas.myirc_shared.Button("primary",window.t("Stay logged in"),function () {
        pas.myirc_list.KeepLogin(pas.myirc_shared.CurNet);
      });
      Not_ = pas.myirc_shared.Button("small-link",window.t("Not now"),function () {
        pas.myirc_shared.Store(Later,pas.myirc_shared.CurNet.account);
        $mod.DrawHint();
      });
    };
    if (Words === "") return;
    $impl.Hint.hidden = false;
    $impl.Hint.appendChild(pas.myirc_shared.El("span","",Words));
    if (Do_ !== null) $impl.Hint.appendChild(Do_);
    if (Not_ !== null) $impl.Hint.appendChild(Not_);
  };
  this.SayTo = async function (Id, Words, Stay) {
    var Result = false;
    var Got = null;
    Result = false;
    try {
      Got = await pas.myirc_shared.Ask("/api/myirc/say",pas.JS.New(["buffer",Id,"text",Words]));
      Result = true;
      if (Boolean(Got["open"]) && !Stay) pas.myirc_main.OpenWhenListed(rtl.trunc(Got["open"]));
      if (!pas.myirc_shared.LiveOn) pas.myirc_lines.CatchUp();
    } catch ($e) {
      pas.chat_shared.Failed($e);
    };
    return Result;
  };
  this.AddName = function (Nick) {
    var Words = "";
    Words = Nick + " ";
    if ($impl.Box.value === "") Words = Nick + ": ";
    $impl.Box.setRangeText(Words,$impl.Box.selectionStart,$impl.Box.selectionEnd,"end");
    $impl.Fit();
    $impl.KeepDraft();
    $impl.Box.focus();
  };
  this.FocusBox = function () {
    if (!window.matchMedia("(pointer: coarse)").matches) $impl.Box.focus(pas.JS.New(["preventScroll",true]));
  };
  this.StartCompose = function () {
    var Frame = null;
    $impl.Drafts = new Object();
    $impl.Sent = new Object();
    try {
      $impl.Drafts = JSON.parse(window.sessionStorage.getItem("myirc-drafts"));
    } catch ($e) {
    };
    if (!Boolean($impl.Drafts)) $impl.Drafts = new Object();
    $impl.Hint = pas.myirc_shared.El("div","irchint",undefined);
    $impl.Hint.setAttribute("role","status");
    $impl.Composer = pas.myirc_shared.El("div","composer",undefined);
    Frame = pas.myirc_shared.El("div","box",undefined);
    $impl.Box = pas.myirc_shared.El("textarea",undefined,undefined);
    $impl.Box.rows = 1;
    $impl.Box.setAttribute("autocomplete","off");
    $impl.Send = pas.myirc_shared.Button("send",window.t("Send"),function () {
      $impl.Submit();
      $mod.FocusBox();
    });
    Frame.append($impl.Box,$impl.Send);
    $impl.Composer.appendChild(Frame);
    pas.myirc_shared.Hear($impl.Box,"keydown",rtl.createSafeCallback($impl,"KeyDown"));
    pas.myirc_shared.Hear($impl.Box,"paste",rtl.createSafeCallback($impl,"Pasted"));
    pas.myirc_shared.Hear($impl.Box,"input",function (E) {
      $impl.Fits = null;
      $impl.Fit();
      $impl.KeepDraft();
    });
  };
  $mod.$implcode = function () {
    $impl.PASTE_ASKS = 3;
    $impl.Commands = ["/away","/back","/ban","/bans","/close","/cs","/deop","/devoice","/ignore","/invite","/join","/kick","/kickban","/list","/me","/mode","/msg","/names","/nick","/notice","/ns","/op","/part","/query","/quiet","/quote","/topic","/unban","/unignore","/unquiet","/voice","/whois","/help"];
    $impl.Box = null;
    $impl.Hint = null;
    $impl.Composer = null;
    $impl.Send = null;
    $impl.BoxOf = 0;
    $impl.Drafts = null;
    $impl.Sent = null;
    $impl.At = -1;
    $impl.Typed = "";
    $impl.Private_ = false;
    $impl.Busy = false;
    $impl.Once = 0;
    $impl.Fits = null;
    $impl.FitAt = 0;
    $impl.FitStart = 0;
    $impl.FitEnd = 0;
    $impl.FitText = "";
    $impl.Secret = function (Words) {
      var Result = false;
      Result = $impl.Private_ || (new RegExp("^[^\\S\\n]*\\/(?:(?:ns|cs|os|nickserv|chanserv|identify|quote|raw|pass|oper)(?:\\s|$)|(?:msg|query|notice|m|q)\\s+(?:[a-z]+serv|q|x)(?:@\\S*)?(?:\\s|$)|(?:join|j)\\s+\\S+\\s+\\S)","im")).test(Words);
      return Result;
    };
    $impl.KeepDrafts = function () {
      try {
        window.sessionStorage.setItem("myirc-drafts",JSON.stringify($impl.Drafts));
      } catch ($e) {
      };
    };
    $impl.KeepDraft = function () {
      var Key = "";
      var Words = "";
      if ($impl.BoxOf === 0) return;
      Key = String($impl.BoxOf);
      Words = $impl.Box.value;
      if (($impl.At >= 0) && (Words === String($impl.Sent[Key][$impl.At]))) Words = $impl.Typed;
      if ((Words === "") || $impl.Secret(Words)) {
        pas.JS.JSDelete($impl.Drafts,Key)}
       else $impl.Drafts[Key] = Words;
      $impl.KeepDrafts();
    };
    $impl.Fit = function () {
      if ($impl.Composer.isConnected) pas.chat_composer.Fit($impl.Box);
    };
    $impl.PutWords = function (Words) {
      $impl.Box.value = Words;
      $impl.Box.setSelectionRange(Words.length,Words.length);
      $impl.Fit();
    };
    $impl.TakeOut = function (Id, Words) {
      var Key = "";
      var Kept = undefined;
      Key = String(Id);
      if ($impl.BoxOf === Id) {
        if ($impl.Box.value.startsWith(Words)) $impl.PutWords($impl.Box.value.slice(Words.length).replace(new RegExp("^\\n"),""));
        $impl.KeepDraft();
        return;
      };
      Kept = $impl.Drafts[Key];
      if (!Boolean(Kept) || !Kept.startsWith(Words)) return;
      Kept = Kept.slice(Words.length);
      if (Boolean(Kept)) {
        $impl.Drafts[Key] = Kept}
       else pas.JS.JSDelete($impl.Drafts,Key);
      $impl.KeepDrafts();
    };
    $impl.Remember = function (Id, Words) {
      var Key = "";
      var List = null;
      Key = String(Id);
      if (!Boolean($impl.Sent[Key])) $impl.Sent[Key] = new Array();
      List = $impl.Sent[Key];
      if ((List.length === 0) || (String(List[List.length - 1]) !== Words)) List.push(Words);
      if (List.length > 50) List.shift();
    };
    $impl.Submit = async function () {
      var Words = "";
      var Clean = "";
      var Id = 0;
      var Good = false;
      var Hide = false;
      var Again = false;
      if (pas.myirc_shared.Cur === null) return;
      Words = $impl.Box.value;
      Clean = Words.replace(new RegExp("\\s+$"),"");
      if (Clean === "") return;
      if ($impl.Busy) {
        $impl.Once = $impl.BoxOf;
        return;
      };
      if ((new RegExp("^\\s*\\/help\\s*$","i")).test(Clean)) {
        $impl.TakeOut($impl.BoxOf,Words);
        pas.myirc_forms.ShowCommands();
        return;
      };
      Id = $impl.BoxOf;
      Hide = $impl.Secret(Clean);
      $impl.Busy = true;
      $impl.Send.disabled = true;
      Good = await $mod.SayTo(Id,Clean,false);
      $impl.Busy = false;
      $impl.Send.disabled = false;
      if (Good) {
        if (!Hide) $impl.Remember(Id,Clean);
        if ($impl.BoxOf === Id) {
          $impl.At = -1;
          $impl.Typed = "";
        };
        $impl.TakeOut(Id,Words);
        if ($impl.BoxOf === Id) pas.myirc_lines.GoDown();
      };
      Again = ($impl.Once !== 0) && ($impl.Once === $impl.BoxOf) && (Good || ($impl.Once !== Id));
      $impl.Once = 0;
      if (Again) $impl.Submit();
    };
    $impl.Recall = function (Step) {
      var Result = false;
      var List = null;
      var Next = 0;
      Result = false;
      if (!Boolean($impl.Sent[String($impl.BoxOf)])) return Result;
      List = $impl.Sent[String($impl.BoxOf)];
      if ($impl.At < 0) {
        if (Step > 0) return Result;
        Next = List.length - 1;
        $impl.Typed = $impl.Box.value;
      } else Next = $impl.At + Step;
      if (Next < 0) return true;
      if (Next >= List.length) {
        $impl.At = -1;
        $impl.PutWords($impl.Typed);
        return true;
      };
      $impl.At = Next;
      $impl.PutWords(String(List[$impl.At]));
      Result = true;
      return Result;
    };
    $impl.Found = function (Start, First) {
      var Result = null;
      var Lower = "";
      var All = null;
      var Names = null;
      var Seen = null;
      var N = null;
      var C = "";
      Lower = Start.toLowerCase();
      Result = new Array();
      if (First && (Start.charAt(0) === "/")) {
        for (var $in = $impl.Commands, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
          C = $in[$l];
          if (C.startsWith(Lower)) Result.push(C + " ");
        };
        return Result;
      };
      if (pas.System.Pos(Start.charAt(0),"#&+!") > 0) {
        for (var $in1 = pas.myirc_shared.CurNet.buffers, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
          N = $in1[$l1];
          if ((N.kind === "channel") && N.name.toLowerCase().startsWith(Lower)) Result.push(N.name + " ");
        };
        return Result;
      };
      Names = pas.myirc_people.PeopleNames();
      All = pas.myirc_lines.Speakers().concat(Names);
      if (pas.myirc_shared.Cur.kind === "query") All.push(pas.myirc_shared.Cur.name);
      Seen = new Set();
      All.forEach(function (One, Index, List) {
        var Key = "";
        Key = One.toLowerCase();
        if (Seen.has(Key) || !Key.startsWith(Lower) || pas.myirc_shared.SameName(String(One),pas.myirc_shared.CurNet.me)) return;
        Seen.add(Key);
        if (First) {
          Result.push(String(One) + ": ")}
         else Result.push(String(One) + " ");
      });
      return Result;
    };
    $impl.Complete = function (Step) {
      var Result = false;
      var Before = "";
      var Word = "";
      var Line = "";
      Result = false;
      if ((pas.myirc_shared.Cur === null) || (pas.myirc_shared.CurNet === null)) return Result;
      if (($impl.Fits !== null) && ($impl.Box.value === $impl.FitText) && ($impl.Box.selectionStart === $impl.FitEnd)) {
        $impl.FitAt = ($impl.FitAt + Step + $impl.Fits.length) % $impl.Fits.length}
       else {
        $impl.Fits = null;
        if ($impl.Box.selectionStart !== $impl.Box.selectionEnd) return Result;
        Before = $impl.Box.value.slice(0,$impl.Box.selectionStart);
        Line = Before.slice(Before.lastIndexOf("\n") + 1);
        Word = Line.slice(Line.lastIndexOf(" ") + 1);
        if (Word === "") return Result;
        Result = true;
        $impl.Fits = $impl.Found(Word,Word === Line);
        if ($impl.Fits.length === 0) {
          $impl.Fits = null;
          return Result;
        };
        $impl.FitAt = 0;
        if (Step < 0) $impl.FitAt = $impl.Fits.length - 1;
        $impl.FitStart = Before.length - Word.length;
        $impl.FitEnd = Before.length;
      };
      Result = true;
      $impl.Box.setRangeText(String($impl.Fits[$impl.FitAt]),$impl.FitStart,$impl.FitEnd,"end");
      $impl.FitEnd = $impl.FitStart + String($impl.Fits[$impl.FitAt]).length;
      $impl.FitText = $impl.Box.value;
      $impl.KeepDraft();
      return Result;
    };
    $impl.KeyDown = function (E) {
      var K = null;
      var Plain = false;
      K = E;
      if (Boolean(E["isComposing"])) return;
      Plain = !K.ctrlKey && !K.altKey && !K.metaKey;
      if ((K.key === "Enter") && !K.shiftKey && Plain) {
        E.preventDefault();
        $impl.Submit();
      } else if ((K.key === "Tab") && Plain) {
        if (K.shiftKey && ($impl.Fits === null)) return;
        if (K.shiftKey) {
          if ($impl.Complete(-1)) E.preventDefault();
        } else if ($impl.Complete(1)) E.preventDefault();
      } else if ((K.key === "ArrowUp") && Plain && !K.shiftKey) {
        if (($impl.Box.value.lastIndexOf("\n",$impl.Box.selectionStart - 1) < 0) || ($impl.Box.selectionStart === 0)) if ($impl.Recall(-1)) E.preventDefault();
      } else if ((K.key === "ArrowDown") && Plain && !K.shiftKey && ($impl.At >= 0)) {
        if ($impl.Box.value.indexOf("\n",$impl.Box.selectionEnd) < 0) if ($impl.Recall(1)) E.preventDefault();
      };
    };
    $impl.Pasted = function (E) {
      var Words = "";
      var N = 0;
      Words = String(E["clipboardData"]["getData"].call(E["clipboardData"],"text/plain"));
      Words = Words.replace(new RegExp("\\r\\n?","g"),"\n");
      N = rtl.length(Words.trim().split("\n"));
      if (N <= 3) return;
      E.preventDefault();
      if (!window.confirm(window.t("Paste %d lines? Each line is sent as a message of its own, 10 at most at a time.",N))) return;
      $impl.Box.setRangeText(Words.replace(new RegExp("\\n+$"),""),$impl.Box.selectionStart,$impl.Box.selectionEnd,"end");
      $impl.Fit();
      $impl.KeepDraft();
    };
  };
},["chat_composer","myirc_lines","myirc_people","myirc_main","myirc_forms","myirc_list"]);
rtl.module("myirc_forms",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.NetworkForm = function (N) {
    var D = $impl.TOpened.$new();
    var Choice = null;
    var Name = null;
    var Host = null;
    var Port = null;
    var Nick = null;
    var Alt = null;
    var Real = null;
    var Own = null;
    var I = 0;
    var Picked = 0;
    var Sending = false;
    var Title = "";
    var Send = "";
    var Old = null;
    function AddChoice(Value, Words) {
      var One = null;
      One = pas.myirc_shared.El("option","",Words);
      One.value = Value;
      Choice.appendChild(One);
    };
    function ShowOwn() {
      Own.hidden = Choice.value !== "own";
    };
    async function Submit() {
      var Fields = null;
      var S = null;
      var Got = null;
      var New_ = null;
      var B = null;
      if (Sending) return;
      $impl.Say(D,"");
      Fields = pas.JS.New(["id",0,"nick",Nick.value.trim(),"alt",Alt.value.trim(),"realname",Real.value.trim()]);
      if (Old !== null) Fields["id"] = Old.id;
      if (Choice.value === "own") {
        Fields["host"] = Host.value.trim();
        Fields["port"] = Port.value.trim();
        Fields["name"] = Name.value.trim();
        if (String(Fields["name"]) === "") Fields["name"] = Fields["host"];
      } else if (Choice.value === "same") {
        Fields["name"] = Old.name;
        Fields["host"] = Old.host;
        Fields["port"] = Old.port;
      } else {
        S = pas.myirc_shared.Data.servers[rtl.trunc(JSON.parse(Choice.value))];
        Fields["name"] = S.name;
        Fields["host"] = S.host;
        Fields["port"] = S.port;
      };
      if (String(Fields["host"]) === "") {
        $impl.Say(D,window.t("Type the address of the server."));
        return;
      };
      if (String(Fields["nick"]) === "") {
        $impl.Say(D,window.t("Type the nick you want."));
        return;
      };
      Sending = true;
      try {
        Got = await pas.myirc_shared.Ask("/api/myirc/network",Fields);
        D.Box.close();
        await pas.myirc_main.LoadList();
        if (Old === null) for (var $in = pas.myirc_shared.Data.networks, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
          New_ = $in[$l];
          if (New_.id === rtl.trunc(Got["id"])) {
            B = pas.myirc_shared.ServerOf(New_);
            if (B !== null) pas.myirc_main.OpenWindow(B.id);
          };
        };
      } catch ($e) {
        if (D.Box.isConnected) {
          $impl.Say(D,$impl.Why($e))}
         else pas.chat_shared.Failed($e);
      };
      Sending = false;
    };
    Old = N;
    Sending = false;
    Choice = pas.myirc_shared.El("select",undefined,undefined);
    Picked = -1;
    for (var $l = 0, $end = rtl.length(pas.myirc_shared.Data.servers) - 1; $l <= $end; $l++) {
      I = $l;
      AddChoice(String(I),pas.myirc_shared.Data.servers[I].name + " (" + pas.myirc_shared.Data.servers[I].host + ")");
      if ((N !== null) && (pas.myirc_shared.Data.servers[I].host === N.host) && (pas.myirc_shared.Data.servers[I].port === N.port)) Picked = I;
    };
    if ((N !== null) && (Picked < 0) && !pas.myirc_shared.Data.any_server) AddChoice("same",N.name + " (" + N.host + ")");
    if (pas.myirc_shared.Data.any_server) AddChoice("own",window.t("Another server..."));
    if (Choice.children["length"] == 0) {
      pas.chat_shared.Toast(window.t("The people running this site have not listed any IRC network yet."),true);
      return;
    };
    if (Picked >= 0) {
      Choice.value = String(Picked)}
     else if (N !== null) if (pas.myirc_shared.Data.any_server) {
      Choice.value = "own"}
     else Choice.value = "same";
    Name = $impl.Input("",window.t("such as My network"),60);
    Host = $impl.Input("","irc.example.org",200);
    Port = $impl.Input("6697","6697",5);
    Port.setAttribute("inputmode","numeric");
    Nick = $impl.Input($impl.OwnNick(),"",60);
    Alt = $impl.Input("",window.t("none"),60);
    Real = $impl.Input("",window.t("none"),60);
    if (N !== null) {
      Name.value = N.name;
      Host.value = N.host;
      Port.value = String(N.port);
      Nick.value = N.nick;
      Alt.value = N.alt;
      Real.value = N.realname;
    };
    Own = pas.myirc_shared.El("div","ownserver",undefined);
    Own.append($impl.Field(window.t("Its address"),Host,""),$impl.Field(window.t("Port"),Port,window.t("The connection is always encrypted (TLS), usually on port 6697.")),$impl.Field(window.t("What to call it"),Name,""));
    ShowOwn();
    pas.myirc_shared.Hear(Choice,"change",function (E) {
      ShowOwn();
    });
    if (N === null) {
      Title = window.t("Add a network");
      Send = window.t("Connect");
    } else {
      Title = window.t("Change %s",N.name);
      Send = window.t("Save");
    };
    D.$assign($impl.OpenDialog(Title,Send,[$impl.Field(window.t("Network"),Choice,""),Own,$impl.Field(window.t("Nick"),Nick,window.t("The name others see.")),$impl.Field(window.t("Fallback nick"),Alt,window.t("Used while your first nick is taken. Leave it empty to wait until your first nick is free.")),$impl.Field(window.t("Real name"),Real,window.t("Optional. Everyone on the network can see it.")),pas.myirc_shared.El("p","dialognote",window.t("Your IRC password is not asked for and not stored. You log in by writing to NickServ; the server window shows how. Once logged in, you can have the site do it from then on, with a certificate."))],function () {
      Submit();
    }));
  };
  this.JoinForm = function (N) {
    var D = $impl.TOpened.$new();
    var Name = null;
    var Key = null;
    var Sending = false;
    async function Submit() {
      var Words = "";
      var B = null;
      var Got = null;
      Words = Name.value.trim();
      if (Sending) return;
      if ((Words === "") || (new RegExp("[\\s,]")).test(Words)) {
        $impl.Say(D,window.t("A channel's name is one word, such as #pascal."));
        return;
      };
      if (pas.System.Pos(Words.charAt(0),"#&+!") === 0) Words = "#" + Words;
      for (var $in = N.buffers, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        B = $in[$l];
        if ((B.kind === "channel") && B.joined && pas.myirc_shared.SameName(B.name,Words)) {
          D.Box.close();
          pas.myirc_main.OpenWindow(B.id);
          return;
        };
      };
      Sending = true;
      try {
        Words = "/join " + Words;
        if (Key.value.trim() !== "") Words = Words + " " + Key.value.trim();
        Got = await pas.myirc_shared.Ask("/api/myirc/say",pas.JS.New(["buffer",pas.myirc_shared.ServerOf(N).id,"text",Words]));
        D.Box.close();
        if (Boolean(Got["open"])) {
          pas.myirc_main.OpenWhenListed(rtl.trunc(Got["open"]))}
         else pas.myirc_main.LoadListSoon();
      } catch ($e) {
        if (D.Box.isConnected) $impl.Say(D,$impl.Why($e));
      };
      Sending = false;
    };
    if (pas.myirc_shared.ServerOf(N) === null) return;
    Sending = false;
    Name = $impl.Input("#","#pascal",200);
    Key = $impl.Input("",window.t("none"),60);
    D.$assign($impl.OpenDialog(window.t("Join a channel on %s",N.name),window.t("Join"),[$impl.Field(window.t("Channel"),Name,""),$impl.Field(window.t("Key"),Key,window.t("Only for a channel that asks for one."))],function () {
      Submit();
    }));
    Name.focus();
    Name.setSelectionRange(1,1);
  };
  this.ShowBans = function (B) {
    var D = $impl.TOpened.$new();
    var Which = null;
    var Note = null;
    var List = null;
    var Round = 0;
    function Kind() {
      var Result = "";
      Result = Which.value;
      return Result;
    };
    function Put(Got) {
      var M = null;
      var Row = null;
      var Words = null;
      var Said = "";
      function AddButton(Mask) {
        Row.appendChild(pas.myirc_shared.Button("",window.t("Remove"),function () {
          Load(Mask);
        }));
        Row.lastElementChild.setAttribute("aria-label",window.t("Remove %s",Mask));
      };
      Which.parentElement.hidden = !Got.quiets;
      List.textContent = "";
      for (var $in = Got.items, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        M = $in[$l];
        Row = pas.myirc_shared.El("li",undefined,undefined);
        Words = pas.myirc_shared.El("div",undefined,undefined);
        Words.appendChild(pas.myirc_shared.El("b","",M.mask));
        Said = "";
        if (M.by !== "") Said = window.t("by %s",M.by);
        if (M.at !== "") Said = (Said + " " + (new Date(M.at)).toLocaleDateString()).trim();
        if (Said !== "") Words.appendChild(pas.myirc_shared.El("small","",Said));
        Row.appendChild(Words);
        if (Got.operator) AddButton(M.mask);
        List.appendChild(Row);
      };
      if ((rtl.length(Got.items) === 0) && (Got.problem === "")) {
        Note.textContent = window.t("Nobody is on this list.")}
       else if (!Got.operator) {
        Note.textContent = window.t("Only the channel's operators can remove a line.")}
       else Note.textContent = window.t("Each line is an address. * stands for anything.");
      $impl.Say(D,Got.problem);
    };
    async function Load(Remove) {
      var Mine = 0;
      var Got = null;
      var Asked = null;
      var Node = null;
      var I = 0;
      Round += 1;
      Mine = Round;
      $impl.Say(D,"");
      Note.textContent = window.t("Asking the network…");
      if (Remove === "") List.textContent = "";
      for (var $l = 0, $end = List.querySelectorAll("button").length - 1; $l <= $end; $l++) {
        I = $l;
        Node = List.querySelectorAll("button").item(I);
        Node.disabled = true;
      };
      try {
        Asked = pas.JS.New(["buffer",B.id,"list",Kind()]);
        if (Remove !== "") Asked["remove"] = Remove;
        await pas.myirc_shared.Ask("/api/myirc/masks",Asked);
        do {
          await new Promise(function (Done, Fail) {
            window.setTimeout(Done,400);
          });
          if ((Mine !== Round) || !D.Box.isConnected) return;
          Got = await pas.chat_shared.Get("/api/myirc/masks?buffer=" + String(B.id) + "&list=" + Kind());
        } while (!(Got.state !== "waiting"));
        if ((Mine !== Round) || !D.Box.isConnected) return;
        if (Got.state === "none") Got.problem = window.t("This network is not connected.");
        Put(Got);
      } catch ($e) {
        if ((Mine === Round) && D.Box.isConnected) {
          Note.textContent = "";
          List.textContent = "";
          $impl.Say(D,$impl.Why($e));
        };
      };
    };
    function Choice(Value, Words) {
      var Result = null;
      Result = pas.myirc_shared.El("option","",Words);
      Result.value = Value;
      return Result;
    };
    Round = 0;
    Which = pas.myirc_shared.El("select",undefined,undefined);
    Which.append(Choice("bans",window.t("Banned: cannot join")),Choice("quiets",window.t("Quiet: can read but not talk")));
    Note = pas.myirc_shared.El("small",undefined,undefined);
    Note.setAttribute("role","status");
    List = pas.myirc_shared.El("ul","ircbans",undefined);
    D.$assign($impl.OpenDialog(window.t("Banned people in %s",B.name),"",[$impl.Field(window.t("List"),Which,""),Note,List],null));
    Which.parentElement.hidden = true;
    pas.myirc_shared.Hear(Which,"change",function (E) {
      Load("");
    });
    Load("");
  };
  this.ShowCommands = function () {
    var List = null;
    function Add(Command, Words) {
      List.append(pas.myirc_shared.El("dt","",Command),pas.myirc_shared.El("dd","",Words));
    };
    List = pas.myirc_shared.El("dl","irccommands",undefined);
    Add("/join #channel [key]",window.t("join a channel"));
    Add("/part [reason]",window.t("leave this channel"));
    Add("/msg nick words",window.t("send a private message"));
    Add("/query nick",window.t("open a private conversation"));
    Add("/me words",window.t("say what you do"));
    Add("/notice nick words",window.t("send a notice"));
    Add("/nick name",window.t("change your nick"));
    Add("/whois nick",window.t("ask who someone is"));
    Add("/away [words], /back",window.t("say that you are away, or back"));
    Add("/names, /list [pattern]",window.t("who is here, or which channels there are"));
    Add("/ignore [nick], /unignore nick",window.t("stop seeing what someone says, or see it again"));
    Add("/topic words",window.t("change the topic"));
    Add("/op, /deop, /voice, /devoice nick",window.t("give someone a rank, or take it away"));
    Add("/kick nick [reason], /kickban nick [reason]",window.t("remove someone, or remove and ban them"));
    Add("/ban, /unban nick or mask, /bans",window.t("ban someone, lift a ban, or list the bans"));
    Add("/quiet, /unquiet nick",window.t("let someone read but not talk, if the network supports it"));
    Add("/invite nick [#channel], /mode +m",window.t("invite someone, or change how the channel works"));
    Add("/ns words, /cs words",window.t("write to NickServ or ChanServ"));
    Add("/quote line",window.t("send a raw line to the server"));
    Add("/close",window.t("close this window"));
    Add("//words",window.t("say something that starts with a slash"));
    $impl.OpenDialog(window.t("Commands"),"",[List],null);
  };
  this.NoNetworks = function () {
    var Result = null;
    Result = pas.myirc_shared.El("div","ircempty",undefined);
    Result.append(pas.myirc_shared.El("h1","",window.t("My IRC")),pas.myirc_shared.El("p","",window.t("Your own IRC client on this site. It stays connected while you are away and keeps what was said, and only you see it.")),pas.myirc_shared.El("p","",window.t("Your IRC password is not stored. The server window shows how to log in.")));
    if ((rtl.length(pas.myirc_shared.Data.servers) + (pas.myirc_shared.Data.any_server + 0)) === 0) {
      Result.appendChild(pas.myirc_shared.El("p","dim",window.t("The people running this site have not listed any IRC network yet.")))}
     else if (pas.myirc_shared.Data.nets_max > 0) Result.appendChild(pas.myirc_shared.Button("primary",window.t("Add a network"),function () {
      $mod.NetworkForm(null);
    }));
    return Result;
  };
  this.FirstSteps = function (N) {
    var Result = null;
    var Key = "";
    var List = null;
    Key = "steps-" + String(N.id);
    Result = pas.myirc_shared.El("details","ircsteps",undefined);
    Result.open = pas.myirc_shared.Stored(Key) === "";
    Result.appendChild(pas.myirc_shared.El("summary","",window.t("First steps: your account on %s",N.name)));
    Result.appendChild(pas.myirc_shared.El("p","",window.t("You are not logged in to an account there. Many channels let you in without one. To use one, type these in the box below, with your own account, password and address filled in:")));
    List = pas.myirc_shared.El("ul",undefined,undefined);
    List.append($impl.Step(window.t("Log in."),window.t("Your password is not stored here:"),["/msg NickServ IDENTIFY account password"],""),$impl.Step(window.t("Register."),window.t("With the nick you use now:"),["/msg NickServ REGISTER password email"],window.t("The network mails you what to do next.")),$impl.Step(window.t("Reset a lost password."),window.t("The network mails you a way to set a new one:"),["/msg NickServ SENDPASS account"],window.t("This works on Libera.Chat; other networks may name it differently: /msg NickServ HELP lists what yours has.")));
    Result.append(List,pas.myirc_shared.El("p","",window.t("Once you are logged in, a line over the message box offers to stay logged in without a password. The menu of this window has it too.")));
    pas.myirc_shared.Hear(Result,"toggle",function (E) {
      if (Result.open) {
        pas.myirc_shared.Store(Key,"")}
       else pas.myirc_shared.Store(Key,"closed");
    });
    return Result;
  };
  $mod.$implcode = function () {
    rtl.recNewT($impl,"TOpened",function () {
      this.Box = null;
      this.Form = null;
      this.Wrong = null;
      this.$eq = function (b) {
        return (this.Box === b.Box) && (this.Form === b.Form) && (this.Wrong === b.Wrong);
      };
      this.$assign = function (s) {
        this.Box = s.Box;
        this.Form = s.Form;
        this.Wrong = s.Wrong;
        return this;
      };
    });
    $impl.OpenDialog = function (Title, Send, Fields, Done) {
      var Result = $impl.TOpened.$new();
      var Box = null;
      var Form = null;
      var Wrong = null;
      var Tools = null;
      var Yes = null;
      var Head = null;
      var Field = null;
      Box = pas.myirc_shared.El("dialog","ircdialog",undefined);
      Form = pas.myirc_shared.El("form",undefined,undefined);
      Form.setAttribute("novalidate","");
      Wrong = pas.myirc_shared.El("p","ircwrong",undefined);
      Wrong.setAttribute("role","alert");
      Wrong.hidden = true;
      Head = pas.myirc_shared.El("h2","",Title);
      Head.id = "ircdialog-title";
      Box.setAttribute("aria-labelledby",Head.id);
      Form.appendChild(Head);
      for (var $in = Fields, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        Field = $in[$l];
        Form.appendChild(Field);
      };
      Tools = pas.myirc_shared.El("div","dialogtools",undefined);
      if (Send !== "") {
        Yes = pas.myirc_shared.El("button","primary",Send);
        Yes.type = "submit";
        Tools.append(Yes,pas.myirc_shared.Button("",window.t("Cancel"),function () {
          Box.close();
        }));
      } else Tools.appendChild(pas.myirc_shared.Button("",window.t("Close"),function () {
        Box.close();
      }));
      Form.append(Wrong,Tools);
      Box.appendChild(Form);
      pas.myirc_shared.Hear(Form,"submit",function (E) {
        E.preventDefault();
        if (Done !== null) Done();
      });
      pas.myirc_shared.Hear(Box,"close",function (E) {
        Box.remove();
      });
      document.body.appendChild(Box);
      Box.showModal();
      Result.Box = Box;
      Result.Form = Form;
      Result.Wrong = Wrong;
      return Result;
    };
    $impl.Say = function (D, Words) {
      D.Wrong.textContent = Words;
      D.Wrong.hidden = Words === "";
    };
    $impl.Why = function (Err) {
      var Result = "";
      Result = String(Err["message"]);
      return Result;
    };
    $impl.Input = function (Value, Hint, Most) {
      var Result = null;
      Result = pas.myirc_shared.El("input",undefined,undefined);
      Result.type = "text";
      Result.value = Value;
      Result.setAttribute("placeholder",Hint);
      Result.setAttribute("maxlength",String(Most));
      Result.setAttribute("autocomplete","off");
      Result.setAttribute("autocapitalize","off");
      Result.setAttribute("spellcheck","false");
      return Result;
    };
    $impl.Field = function (Caption, Control, Note) {
      var Result = null;
      Result = pas.myirc_shared.El("label",undefined,undefined);
      Result.append(pas.myirc_shared.El("span","caption",Caption),Control);
      if (Note !== "") Result.appendChild(pas.myirc_shared.El("small","",Note));
      return Result;
    };
    $impl.OwnNick = function () {
      var Result = "";
      var Me = null;
      Me = pas.myirc_shared.Find("#account .me");
      Result = "";
      if (Me === null) return Result;
      Me = Me.querySelector("span:last-child");
      if (Me === null) return Result;
      Result = Me.textContent.replace(new RegExp("[^A-Za-z0-9_\\-\\[\\]\\\\`^{}|]","g"),"");
      Result = Result.replace(new RegExp("^[0-9\\-]+"),"").slice(0,16);
      return Result;
    };
    $impl.Step = function (Title, Words, Lines, After) {
      var Result = null;
      var Line = "";
      Result = pas.myirc_shared.El("li",undefined,undefined);
      Result.append(pas.myirc_shared.El("b","",Title),document.createTextNode(" " + Words));
      for (var $in = Lines, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        Line = $in[$l];
        Result.appendChild(pas.myirc_shared.El("code","",Line));
      };
      if (After !== "") Result.appendChild(pas.myirc_shared.El("span","",After));
      return Result;
    };
  };
},["myirc_main","myirc_compose"]);
rtl.module("myirc_list",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.DrawList = function (Nav, Words) {
    var Result = 0;
    var N = null;
    var B = null;
    var Row = null;
    var Badge = null;
    var Folded = false;
    var Unseen = 0;
    function Here(B) {
      var Result = false;
      Result = (pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.id === B.id);
      return Result;
    };
    function Quiet(B) {
      var Result = false;
      Result = B.muted || (Here(B) && pas.myirc_shared.Visible());
      return Result;
    };
    function Fits(B) {
      var Result = false;
      Result = (Words === "") || $mod.ShownName(B,N).toLowerCase().includes(Words,0);
      return Result;
    };
    function AddBadge(Row, Count, Cls, Title) {
      if (Count === 0) return;
      Badge = pas.myirc_shared.El("span","badge" + Cls,$impl.Number(Count));
      Badge.title = Title;
      Row.querySelector(".rowmenu, .groupfold").before(Badge);
    };
    function Queries(Services, Title, Key) {
      var Q = null;
      var Head = null;
      var Closed = false;
      var Count = 0;
      Head = null;
      Count = 0;
      Closed = (Words === "") && pas.chat_sidebar.GroupFolded(Key,Services);
      for (var $in = N.buffers, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        Q = $in[$l];
        if ((Q.kind !== "query") || ($impl.IsService(Q) !== Services) || !Fits(Q)) continue;
        if (Head === null) {
          Head = pas.chat_sidebar.GroupHead(Title,Key,Services);
          Head.classList.add("ircsub");
          Nav.appendChild(Head);
        };
        if (Closed && !Quiet(Q)) Count = Count + Q.unread;
        if (!Closed || Here(Q)) Nav.appendChild($impl.WindowRow(Q,N));
      };
      if (Count === 0) return;
      Badge = pas.myirc_shared.El("span","badge",$impl.Number(Count));
      if (!Services) Badge.classList.add("mention");
      Badge.title = window.tn(Count,"%d unread message","%d unread messages");
      Head.appendChild(Badge);
    };
    if (pas.myirc_shared.Data === null) return -1;
    Result = 0;
    for (var $in = pas.myirc_shared.Data.networks, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
      N = $in[$l];
      Folded = (Words === "") && pas.chat_sidebar.GroupFolded($impl.NetKey(N),false);
      Unseen = 0;
      for (var $in1 = N.buffers, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
        B = $in1[$l1];
        if (!Quiet(B)) {
          Result = Result + $impl.ForMe(B);
          if (Folded && (B.kind !== "server")) Unseen = Unseen + $impl.ForMe(B);
        };
      };
      Row = null;
      for (var $in2 = N.buffers, $l2 = 0, $end2 = rtl.length($in2) - 1; $l2 <= $end2; $l2++) {
        B = $in2[$l2];
        if (Fits(B)) Row = Nav;
      };
      if (Row === null) continue;
      Row = null;
      for (var $in3 = N.buffers, $l3 = 0, $end3 = rtl.length($in3) - 1; $l3 <= $end3; $l3++) {
        B = $in3[$l3];
        if (B.kind === "server") Row = $impl.WindowRow(B,N);
      };
      if (Row !== null) {
        AddBadge(Row,Unseen," mention",window.t("Mentions and private messages"));
        Nav.appendChild(Row);
      };
      for (var $in4 = N.buffers, $l4 = 0, $end4 = rtl.length($in4) - 1; $l4 <= $end4; $l4++) {
        B = $in4[$l4];
        if ((B.kind === "channel") && Fits(B) && (!Folded || Here(B))) Nav.appendChild($impl.WindowRow(B,N));
      };
      if (Folded) {
        for (var $in5 = N.buffers, $l5 = 0, $end5 = rtl.length($in5) - 1; $l5 <= $end5; $l5++) {
          B = $in5[$l5];
          if ((B.kind === "query") && Here(B)) Nav.appendChild($impl.WindowRow(B,N));
        };
        continue;
      };
      Queries(false,window.t("Private"),$impl.NetKey(N) + "-private");
      Queries(true,window.t("Services"),$impl.NetKey(N) + "-services");
    };
    if ((Words !== "") || (rtl.length(pas.myirc_shared.Data.networks) >= pas.myirc_shared.Data.nets_max)) return Result;
    Row = pas.myirc_shared.Button("small-link ircaddnet","",function () {
      pas.myirc_forms.NetworkForm(null);
    });
    Row.append(pas.chat_shared.Icon("plus"),pas.myirc_shared.El("span","",window.t("Add a network")));
    Nav.appendChild(Row);
    return Result;
  };
  this.KeepLogin = function (N) {
    if (!window.confirm(window.t("Stay logged in to %s as %s?\n\nThis site makes a certificate for you and adds it to your account there through NickServ. From the next connection on it logs you in, and your password is still not stored. Whoever runs this site could use the certificate too; you can take it back in this menu, or with NickServ's CERT DEL from any IRC client.",N.name,N.account))) return;
    $impl.Change("login/keep",pas.JS.New(["id",N.id]),window.t("Your certificate was sent to NickServ. Its answer is in the NickServ or server window."));
  };
  this.ListSoon = function () {
    if ($impl.Timer === 0) $impl.Timer = window.setTimeout(function () {
      $impl.Timer = 0;
      pas.chat_shared.RenderSide();
    },150);
  };
  this.WindowItems = function (B, N) {
    var Result = null;
    var Items = null;
    Items = new Array();
    Result = Items;
    if (B.kind === "server") {
      if (N.active) {
        Items.push(pas.myirc_shared.Item(window.t("Disconnect"),function () {
          pas.myirc_main.SetActive(N,false);
        },"close",""))}
       else Items.push(pas.myirc_shared.Item(window.t("Connect"),function () {
        pas.myirc_main.SetActive(N,true);
      },"beam",""));
      if (N.certificate) {
        Items.push(pas.myirc_shared.Item(window.t("Stop logging in automatically"),function () {
          $impl.ForgetLogin(N);
        },"lock",""))}
       else if ((N.state === "on") && (N.account !== "")) Items.push(pas.myirc_shared.Item(window.t("Stay logged in without a password"),function () {
        $mod.KeepLogin(N);
      },"lock",""));
      Items.push(pas.myirc_shared.Item(window.t("Join a channel"),function () {
        pas.myirc_forms.JoinForm(N);
      },"plus",""));
      Items.push(pas.myirc_shared.Item(window.t("Change this network"),function () {
        pas.myirc_forms.NetworkForm(N);
      },"edit",""));
    };
    if ((B.kind === "channel") && B.joined) Items.push(pas.myirc_shared.Item(window.t("Banned people"),function () {
      pas.myirc_forms.ShowBans(B);
    },"lock",""));
    if (B.muted) {
      Items.push(pas.myirc_shared.Item(window.t("Stop muting"),function () {
        $impl.Change("mute",pas.JS.New(["buffer",B.id,"on","0"]),"");
      },"bell",""))}
     else Items.push(pas.myirc_shared.Item(window.t("Mute"),function () {
      $impl.Change("mute",pas.JS.New(["buffer",B.id,"on","1"]),"");
    },"bell",""));
    if (B.kind !== "server") {
      if (B.reactions) {
        Items.push(pas.myirc_shared.Item(window.t("Turn reactions off here"),function () {
          $impl.Change("reactions",pas.JS.New(["buffer",B.id,"on",$impl.OneIf(false)]),"");
        },"react",""))}
       else Items.push(pas.myirc_shared.Item(window.t("Turn reactions on here"),function () {
        $impl.Change("reactions",pas.JS.New(["buffer",B.id,"on",$impl.OneIf(true)]),"");
      },"react",""));
    };
    Items.push(pas.myirc_shared.Item(window.t("Clear history"),function () {
      $impl.Clear(B,$mod.ShownName(B,N));
    },"trash","bad"));
    if (B.kind === "channel") {
      Items.push(pas.myirc_shared.Item(window.t("Leave channel"),function () {
        $impl.Leave(B);
      },"close","bad"))}
     else if (B.kind === "query") {
      Items.push(pas.myirc_shared.Item(window.t("Close conversation"),function () {
        $impl.Leave(B);
      },"close","bad"))}
     else Items.push(pas.myirc_shared.Item(window.t("Delete this network"),function () {
      $impl.DeleteNetwork(N);
    },"trash","bad"));
    return Result;
  };
  this.ShownName = function (B, N) {
    var Result = "";
    if ((B.kind === "server") && (N !== null)) {
      Result = N.name}
     else Result = B.name;
    return Result;
  };
  $mod.$implcode = function () {
    $impl.Timer = 0;
    $impl.Change = async function (What, Fields, Done) {
      try {
        await pas.myirc_shared.Ask("/api/myirc/" + What,Fields);
        if (Done !== "") pas.chat_shared.Toast(Done,undefined);
      } catch ($e) {
        pas.chat_shared.Failed($e);
      };
      pas.myirc_main.LoadList();
    };
    $impl.OneIf = function (Yes) {
      var Result = "";
      if (Yes) {
        Result = "1"}
       else Result = "0";
      return Result;
    };
    $impl.Clear = async function (B, Name) {
      if (!window.confirm(window.t("Delete the history of %s kept here? This cannot be undone.",Name))) return;
      await $impl.Change("clear",pas.JS.New(["buffer",B.id]),"");
      if ((pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.id === B.id)) pas.myirc_main.Redraw();
    };
    $impl.Leave = function (B) {
      if (B.kind === "channel") if (!window.confirm(window.t("Leave %s? Its history kept here is deleted.",B.name))) return;
      $impl.Change("close",pas.JS.New(["buffer",B.id]),"");
    };
    $impl.DeleteNetwork = function (N) {
      if (!window.confirm(window.t("Delete %s? You are disconnected from it, and its channels, messages and history kept here are gone for good.",N.name))) return;
      $impl.Change("network/delete",pas.JS.New(["id",N.id]),"");
    };
    $impl.ForgetLogin = function (N) {
      if (!window.confirm(window.t("Stop logging in to %s automatically? You will then log in with your password each time you connect.",N.name))) return;
      $impl.Change("login/forget",pas.JS.New(["id",N.id]),window.t("The certificate is deleted. This site no longer logs in to %s for you.",N.name));
    };
    $impl.Number = function (N) {
      var Result = "";
      if (N > 99) {
        Result = "99+"}
       else Result = String(N);
      return Result;
    };
    $impl.NetKey = function (N) {
      var Result = "";
      Result = "irc-" + String(N.id);
      return Result;
    };
    $impl.IsService = function (B) {
      var Result = false;
      Result = (B.kind === "query") && (new RegExp("^(nick|chan|sasl|memo|host|group|bot|oper|help|info|stat|alis)serv$|^alis$","i")).test(B.name);
      return Result;
    };
    $impl.ForMe = function (B) {
      var Result = 0;
      Result = B.mentions;
      if ($impl.IsService(B)) {
        Result = 0}
       else if (B.kind === "query") Result = B.unread;
      return Result;
    };
    $impl.Dot = function (N) {
      var Result = null;
      Result = pas.myirc_shared.El("span","dot " + pas.myirc_main.StateDot(N),undefined);
      Result.title = pas.myirc_main.StateWords(N);
      Result.setAttribute("role","img");
      Result.setAttribute("aria-label",pas.myirc_main.StateWords(N));
      return Result;
    };
    $impl.WindowRow = function (B, N) {
      var Result = null;
      var Name = "";
      var Sign = "";
      var Waiting = 0;
      var More = null;
      var Add = null;
      var Badge = null;
      var Here = false;
      Result = pas.chat_shared.Link(pas.myirc_main.WindowUrl(B.id),"room",undefined);
      Result.dataset["buffer"] = String(B.id);
      Here = (pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.id === B.id);
      if (Here) Result.classList.add("active");
      if (B.muted) Result.classList.add("quiet");
      Name = B.name;
      Sign = "";
      if (B.kind === "server") {
        Name = N.name;
        Result.classList.add("ircnet");
        Result.title = window.t("Open the server window");
      } else if (B.kind === "channel") {
        if (!B.joined) Result.classList.add("gone");
        if (Name.charAt(0) === "#") {
          Sign = "#";
          Name = Name.slice(1);
        };
      };
      if (B.kind === "server") {
        Result.appendChild(pas.chat_sidebar.FoldButton("",$impl.NetKey(N),false))}
       else if (B.kind === "query") {
        Result.appendChild(pas.chat_shared.Avatar(Name,"","tiny"))}
       else Result.appendChild(pas.myirc_shared.El("span","sigil",Sign));
      Result.appendChild(pas.myirc_shared.El("bdi","name",Name));
      if (B.kind === "server") Result.appendChild($impl.Dot(N));
      if (B.problem !== "") Result.title = B.problem;
      if (!B.muted && !(Here && pas.myirc_shared.Visible())) {
        Waiting = $impl.ForMe(B);
        if (B.unread > 0) Result.classList.add("unread");
        if (Waiting > 0) {
          Badge = pas.myirc_shared.El("span","badge mention",$impl.Number(Waiting));
          if (B.kind !== "query") Badge.textContent = "@" + $impl.Number(Waiting);
          Badge.title = window.tn(Waiting,"%d for you","%d for you");
          Result.appendChild(Badge);
        } else if (B.unread > 0) {
          Badge = pas.myirc_shared.El("span","badge",$impl.Number(B.unread));
          Badge.title = window.tn(B.unread,"%d unread message","%d unread messages");
          Result.appendChild(Badge);
        };
      };
      More = pas.myirc_shared.IconBtn("down",window.t("More"),"rowmenu");
      pas.myirc_shared.Hear(More,"click",function (E) {
        E.preventDefault();
        E.stopPropagation();
        pas.chat_shared.PopMenu(More,$mod.WindowItems(B,N),undefined);
      });
      Result.appendChild(More);
      if (B.kind !== "server") return Result;
      Add = pas.myirc_shared.IconBtn("plus",window.t("Join a channel on %s",N.name),"small");
      pas.myirc_shared.Hear(Add,"click",function (E) {
        E.preventDefault();
        E.stopPropagation();
        pas.myirc_forms.JoinForm(N);
      });
      Result.appendChild(Add);
      return Result;
    };
  };
},["chat_sidebar","myirc_main","myirc_forms"]);
rtl.module("myirc_search",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.SearchButton = function () {
    var Result = null;
    Result = pas.myirc_shared.IconBtn("search",window.t("Search in %s",pas.myirc_shared.Cur.name),"searchbtn");
    Result.dataset["words"] = window.t("Search");
    pas.myirc_shared.Hear(Result,"click",function (E) {
      $impl.Open();
    });
    return Result;
  };
  $mod.$implcode = function () {
    $impl.AROUND = 6;
    $impl.Open = function () {
      var B = null;
      var Box = null;
      var Results = null;
      var Input = null;
      var Timer = 0;
      var Asked = 0;
      function Hit(L, Beside) {
        var Result = null;
        var Who = null;
        var Words = null;
        var Cls = "";
        Cls = "irchit";
        if (Beside) Cls = Cls + " near";
        Result = pas.myirc_shared.El("div",Cls,undefined);
        Result.dataset["id"] = String(L.id);
        Who = pas.myirc_shared.El("div","hitwho",undefined);
        Who.append(pas.myirc_shared.El("bdi",pas.myirc_shared.NickClass(L.nick),pas.myirc_shared.PlainText(L.nick)),pas.myirc_shared.El("time","",window.dateTimeText(L.at)));
        Words = pas.myirc_shared.El("div","words",undefined);
        Words.dir = "auto";
        pas.myirc_shared.PutText(Words,L.text);
        Result.append(Who,Words);
        return Result;
      };
      function Near(Rest) {
        var Result = undefined;
        Result = pas.chat_shared.Get("/api/myirc/lines?buffer=" + String(B.id) + Rest + "&limit=" + String(6));
        return Result;
      };
      async function Around$1(Node, L) {
        var Before = null;
        var After = null;
        var Part = null;
        function Add(List, Into) {
          var I = 0;
          for (var $l = 0, $end = List.length - 1; $l <= $end; $l++) {
            I = $l;
            if ((List[I].id !== L.id) && pas.myirc_lines.IsTalk(List[I])) Into.appendChild(Hit(List[I],true));
          };
        };
        if (pas.myirc_lines.ShowLine(L.id) || Node.classList.contains("open")) return;
        Node.classList.add("open");
        try {
          Before = await Near("&before=" + String(L.id));
          After = await Near("&after=" + String(L.id));
          if (!Node.isConnected) return;
          Part = pas.myirc_shared.El("div",undefined,undefined);
          Add(Before.lines,Part);
          Node.before(Part);
          Part = pas.myirc_shared.El("div",undefined,undefined);
          Add(After.lines,Part);
          Node.after(Part);
        } catch ($e) {
          Node.classList.remove("open");
          pas.chat_shared.Failed($e);
        };
      };
      async function Show(Words, Before, Turn) {
        var Url = "";
        var Found = null;
        var Older = null;
        var I = 0;
        function Add(L) {
          var Node = null;
          Node = Hit(L,false);
          Node.title = window.t("Show what was said around it");
          pas.myirc_shared.Hear(Node,"click",function (E) {
            if (E.target.closest("a") === null) Around$1(Node,L);
          });
          Results.appendChild(Node);
        };
        Url = "/api/myirc/search?buffer=" + String(B.id) + "&q=" + pas.chat_shared.Enc(Words);
        if (Before > 0) Url = Url + "&before=" + String(Before);
        try {
          Found = await pas.chat_shared.Get(Url);
          if (Turn !== Asked) return;
          if (Before === 0) Results.replaceChildren();
          if ((Before === 0) && (Found.lines.length === 0)) Results.appendChild(pas.myirc_shared.El("p","notice",window.t("Nothing found.")));
          for (var $l = 0, $end = Found.lines.length - 1; $l <= $end; $l++) {
            I = $l;
            Add(Found.lines[I]);
          };
          if (!Found.more) return;
          Older = pas.myirc_shared.Button("small-link irchitmore",window.t("Show older ones"),function () {
            Older.remove();
            Show(Words,Found.lines[Found.lines.length - 1].id,Turn);
          });
          Results.appendChild(Older);
        } catch ($e) {
          if (Turn === Asked) pas.chat_shared.Failed($e);
        };
      };
      function Run() {
        var Words = "";
        Words = Input.value.trim();
        Asked += 1;
        if (Words.length < 2) {
          Results.replaceChildren()}
         else Show(Words,0,Asked);
      };
      B = pas.myirc_shared.Cur;
      Timer = 0;
      Asked = 0;
      Box = pas.chat_shared.OpenPanel(window.t("Search"),"search");
      Input = pas.myirc_shared.El("input",undefined,undefined);
      Input.type = "search";
      Input.placeholder = window.t("Search in %s",B.name);
      Input.setAttribute("aria-label",Input.placeholder);
      pas.myirc_shared.Hear(Box.querySelector("header .iconbtn"),"click",function (E) {
        pas.myirc_people.ShowPeople();
      });
      Results = pas.myirc_shared.El("div","threadlist irchits",undefined);
      Box.append(Input,Results);
      pas.myirc_shared.Hear(Input,"input",function (E) {
        window.clearTimeout(Timer);
        Timer = window.setTimeout(function () {
          Run();
        },300);
      });
      Input.focus();
    };
  };
},["myirc_lines","myirc_people"]);
rtl.module("myirc_main",["System","JS","Web","chat_shared","myirc_shared"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  this.LoadList = async function () {
    var B = null;
    await $impl.Fetch();
    if (pas.myirc_shared.Shown() && !$impl.Opening) {
      B = null;
      if (pas.myirc_shared.Cur !== null) B = pas.myirc_shared.FindBuffer(pas.myirc_shared.Cur.id);
      if (B !== null) {
        if (pas.myirc_shared.Visible()) {
          B.unread = 0;
          B.mentions = 0;
        };
        pas.myirc_shared.Cur = B;
        pas.myirc_shared.CurNet = pas.myirc_shared.NetOf(B);
        pas.chat_shared.S.title = pas.myirc_list.ShownName(B,pas.myirc_shared.CurNet);
        $mod.DrawHead();
        $impl.DrawCard();
        pas.myirc_compose.DrawHint();
      } else if ((pas.myirc_shared.Cur !== null) || ($impl.FirstWindow() !== null)) {
        pas.chat_shared.Route("/my-irc","replace");
        return;
      } else $impl.DrawCard();
    };
    pas.chat_shared.RenderSide();
  };
  this.LoadListSoon = function () {
    if ($impl.Timer === 0) $impl.Timer = window.setTimeout(rtl.createSafeCallback($impl,"Refresh"),200);
  };
  this.Show = async function (Id) {
    var Generation = 0.0;
    var B = null;
    Generation = pas.chat_shared.S.generation;
    $impl.Opening = true;
    pas.chat_shared.S.view = "irc";
    pas.chat_shared.S.title = window.t("My IRC");
    document.body.classList.add("irc-view");
    $mod.DrawHead();
    pas.myirc_lines.PutLines();
    try {
      if ((pas.myirc_shared.Data === null) || (pas.myirc_shared.FindBuffer(Id) === null)) await $impl.Fetch();
    } catch ($e) {
      if (Generation !== pas.chat_shared.S.generation) return;
      $impl.Opening = false;
      throw $e;
    };
    if (Generation !== pas.chat_shared.S.generation) return;
    $impl.Opening = false;
    B = pas.myirc_shared.FindBuffer(Id);
    if (B === null) B = $impl.FirstWindow();
    pas.myirc_shared.Cur = B;
    pas.myirc_shared.CurNet = pas.myirc_shared.NetOf(B);
    if (B !== null) {
      pas.myirc_shared.Store("last",String(B.id));
      pas.chat_shared.S.title = pas.myirc_list.ShownName(B,pas.myirc_shared.CurNet);
      if (B.id !== Id) window.history.replaceState(new Object(),"",$mod.WindowUrl(B.id));
    };
    $mod.Redraw();
  };
  this.Leave = function () {
    if (!pas.myirc_shared.Shown()) return;
    $impl.Opening = false;
    pas.myirc_shared.Cur = null;
    pas.myirc_shared.CurNet = null;
    document.body.classList.remove("irc-view");
    document.body.classList.remove("irc-empty");
    pas.myirc_compose.ShowBox();
    pas.myirc_people.ShowPeople();
    pas.myirc_lines.ShowLines();
  };
  this.OpenWindow = function (Id) {
    if ((pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.id === Id)) {
      pas.myirc_lines.GoDown();
      pas.myirc_compose.FocusBox();
    } else pas.chat_shared.Route($mod.WindowUrl(Id),true);
  };
  this.OpenWhenListed = async function (Id) {
    try {
      if (pas.myirc_shared.FindBuffer(Id) === null) await $mod.LoadList();
    } catch ($e) {
      pas.chat_shared.Failed($e);
    };
    if (pas.myirc_shared.FindBuffer(Id) !== null) $mod.OpenWindow(Id);
  };
  this.Redraw = function () {
    $impl.HeadWas = "";
    $impl.HelpWas = "";
    $mod.DrawHead();
    $impl.DrawCard();
    pas.myirc_compose.ShowBox();
    pas.myirc_people.ShowPeople();
    pas.myirc_lines.ShowLines();
  };
  this.SetActive = async function (N, Active) {
    var Value = "";
    if (Active) {
      Value = "1"}
     else Value = "0";
    try {
      await pas.myirc_shared.Ask("/api/myirc/network/active",pas.JS.New(["id",N.id,"on",Value]));
      await $mod.LoadList();
    } catch ($e) {
      pas.chat_shared.Failed($e);
    };
  };
  this.WindowUrl = function (Id) {
    var Result = "";
    Result = "/my-irc/" + String(Id);
    return Result;
  };
  this.DrawHead = function () {
    var Head = null;
    var Menu = null;
    var Titles = null;
    var Name = null;
    var Tools = null;
    var More = null;
    var Topic = null;
    var Now = "";
    var Words = "";
    Head = pas.myirc_shared.Find("#roomhead");
    Menu = pas.myirc_shared.IconBtn("menu",window.t("Channels"),"menubtn");
    pas.myirc_shared.Hear(Menu,"click",pas.chat_shared.ToggleMenu);
    if (pas.myirc_shared.Cur === null) {
      $impl.HeadWas = "";
      Titles = pas.myirc_shared.El("div","titles",undefined);
      Titles.appendChild(pas.myirc_shared.El("h1","",window.t("My IRC")));
      Head.replaceChildren(Menu,Titles);
      return;
    };
    Words = pas.myirc_shared.Cur.topic;
    if (pas.myirc_shared.Cur.kind === "server") {
      Words = $impl.ServerTopic(pas.myirc_shared.CurNet)}
     else if ((pas.myirc_shared.Cur.kind === "query") && (Words === "")) Words = window.t("A private conversation on %s. IRC does not encrypt it from end to end.",pas.myirc_shared.CurNet.name);
    Now = JSON.stringify(Array.of(pas.myirc_shared.Cur.id,pas.myirc_shared.Cur.name,pas.myirc_shared.CurNet.name,Words,pas.myirc_shared.Cur.muted));
    if (Now === $impl.HeadWas) return;
    $impl.HeadWas = Now;
    Name = pas.myirc_shared.El("h1",undefined,undefined);
    Name.appendChild(pas.myirc_shared.El("bdi","roomname",pas.myirc_list.ShownName(pas.myirc_shared.Cur,pas.myirc_shared.CurNet)));
    if (pas.myirc_shared.Cur.kind !== "server") Name.appendChild(pas.myirc_shared.El("span","kindtag asis",pas.myirc_shared.CurNet.name));
    if (pas.myirc_shared.Cur.muted) Name.appendChild(pas.myirc_shared.El("span","kindtag",window.t("muted")));
    Topic = pas.myirc_shared.El("p","topic",undefined);
    Topic.dir = "auto";
    pas.myirc_shared.PutText(Topic,Words);
    if ((Words === "") && (pas.myirc_shared.Cur.kind === "channel")) Topic.textContent = window.t("No topic is set.");
    pas.myirc_shared.Hear(Topic,"click",function (E) {
      if (E.target.closest("a") === null) pas.myirc_shared.SetClass(Topic,"open",!Topic.classList.contains("open"));
    });
    Titles = pas.myirc_shared.El("div","titles",undefined);
    Titles.append(Name,Topic);
    Tools = pas.myirc_shared.El("div","headtools",undefined);
    if (pas.myirc_shared.Cur.kind !== "server") Tools.appendChild(pas.myirc_search.SearchButton());
    if (pas.myirc_shared.Cur.kind === "channel") Tools.appendChild(pas.myirc_people.PeopleButton());
    More = pas.myirc_shared.IconBtn("down",window.t("More"),"");
    pas.myirc_shared.Hear(More,"click",function (E) {
      pas.myirc_shared.MessageMenu(More,pas.myirc_list.WindowItems(pas.myirc_shared.Cur,pas.myirc_shared.CurNet),null,0,0);
    });
    Tools.appendChild(More);
    Head.replaceChildren(Menu,Titles,Tools);
  };
  this.StateWords = function (N) {
    var Result = "";
    Result = N.status;
    if (Result !== "") return Result;
    var $tmp = N.state;
    if ($tmp === "on") {
      Result = window.t("Connected")}
     else if ($tmp === "queued") {
      Result = window.t("Waiting for its turn to connect")}
     else if ($tmp === "connecting") {
      Result = window.t("Connecting...")}
     else if ($tmp === "waiting") {
      Result = window.t("Waiting to try again")}
     else {
      Result = window.t("Not connected");
    };
    return Result;
  };
  this.StateDot = function (N) {
    var Result = "";
    if (N.state === "on") {
      Result = "online"}
     else if (N.state === "off") {
      Result = ""}
     else Result = "away";
    return Result;
  };
  $mod.$implcode = function () {
    $impl.Asked = 0;
    $impl.Answered = 0;
    $impl.Opening = false;
    $impl.Timer = 0;
    $impl.HeadWas = "";
    $impl.HelpWas = "";
    $impl.ServerTopic = function (N) {
      var Result = "";
      Result = $mod.StateWords(N);
      if (N.state !== "on") return Result;
      Result = Result + ". " + window.t("You are %s.",N.me);
      if (N.account !== "") Result = Result + " " + window.t("Logged in as %s.",N.account);
      if (N.certificate) Result = Result + " " + window.t("The site logs you in automatically.");
      if (!pas.myirc_shared.SameName(N.me,N.nick)) Result = Result + " " + window.t("The nick you want is %s.",N.nick);
      return Result;
    };
    $impl.DrawCard = function () {
      var Card = null;
      var Now = "";
      Card = pas.myirc_shared.Find("#card");
      Now = "";
      if (rtl.length(pas.myirc_shared.Data.networks) === 0) {
        Now = "none"}
       else if ((pas.myirc_shared.Cur !== null) && (pas.myirc_shared.Cur.kind === "server") && (pas.myirc_shared.CurNet.account === "") && (!pas.myirc_shared.CurNet.certificate || (pas.myirc_shared.CurNet.state === "on"))) Now = "help " + String(pas.myirc_shared.CurNet.id) + pas.myirc_shared.CurNet.host;
      if (Now === $impl.HelpWas) return;
      $impl.HelpWas = Now;
      Card.replaceChildren();
      pas.myirc_shared.SetClass(document.body,"irc-empty",Now === "none");
      if (Now === "none") {
        Card.appendChild(pas.myirc_forms.NoNetworks())}
       else if (Now !== "") Card.appendChild(pas.myirc_forms.FirstSteps(pas.myirc_shared.CurNet));
    };
    $impl.FirstWindow = function () {
      var Result = null;
      var N = null;
      var B = null;
      var Last = "";
      Last = pas.myirc_shared.Stored("last");
      for (var $in = pas.myirc_shared.Data.networks, $l = 0, $end = rtl.length($in) - 1; $l <= $end; $l++) {
        N = $in[$l];
        for (var $in1 = N.buffers, $l1 = 0, $end1 = rtl.length($in1) - 1; $l1 <= $end1; $l1++) {
          B = $in1[$l1];
          if (String(B.id) === Last) return B;
        };
      };
      for (var $in2 = pas.myirc_shared.Data.networks, $l2 = 0, $end2 = rtl.length($in2) - 1; $l2 <= $end2; $l2++) {
        N = $in2[$l2];
        for (var $in3 = N.buffers, $l3 = 0, $end3 = rtl.length($in3) - 1; $l3 <= $end3; $l3++) {
          B = $in3[$l3];
          if ((B.mentions > 0) && !B.muted) return B;
        };
      };
      Result = null;
      for (var $in4 = pas.myirc_shared.Data.networks, $l4 = 0, $end4 = rtl.length($in4) - 1; $l4 <= $end4; $l4++) {
        N = $in4[$l4];
        for (var $in5 = N.buffers, $l5 = 0, $end5 = rtl.length($in5) - 1; $l5 <= $end5; $l5++) {
          B = $in5[$l5];
          if ((B.kind === "channel") || (Result === null)) {
            Result = B;
            if (B.kind === "channel") return Result;
          };
        };
      };
      return Result;
    };
    $impl.Fetch = async function () {
      var Mine = 0;
      var Got = null;
      $impl.Asked += 1;
      Mine = $impl.Asked;
      window.clearTimeout($impl.Timer);
      $impl.Timer = 0;
      try {
        Got = await pas.chat_shared.Get("/api/myirc");
      } catch ($e) {
        if (rtl.trunc($e["status"]) === 403) pas.myirc_shared.Data = null;
        throw $e;
      };
      if (Mine < $impl.Answered) return;
      $impl.Answered = Mine;
      pas.myirc_shared.Data = Got;
    };
    $impl.Refresh = async function () {
      try {
        await $mod.LoadList();
      } catch ($e) {
      };
    };
  };
},["myirc_list","myirc_lines","myirc_people","myirc_compose","myirc_forms","myirc_search"]);
rtl.module("MyIrcPage",["System","JS","Web"],function () {
  "use strict";
  var $mod = this;
  var $impl = $mod.$impl;
  $mod.$implcode = function () {
    $impl.ALONE = 15000;
    $impl.AskAll = async function () {
      try {
        await pas.myirc_main.LoadList();
      } catch ($e) {
        pas.chat_shared.RenderSide();
        return;
      };
      pas.myirc_lines.CatchUp();
      pas.myirc_people.PeopleChanged();
    };
    $impl.Heard = function (Note) {
      var B = null;
      if (Note.t === "hello") {
        pas.myirc_shared.LiveOn = true;
        $impl.AskAll();
      } else if (Note.t === "closed") {
        pas.myirc_shared.LiveOn = false;
        pas.myirc_lines.Away();
      };
      if ((Note.t !== "irc") || (pas.myirc_shared.Data === null)) return;
      if (Note.do === "list") {
        pas.myirc_main.LoadListSoon()}
       else if (Note.do === "people") {
        if ((pas.myirc_shared.Cur !== null) && (Note.buffer === pas.myirc_shared.Cur.id)) pas.myirc_people.PeopleChanged();
      } else if (Note.do === "line") {
        B = pas.myirc_shared.FindBuffer(Note.buffer);
        if (B === null) {
          pas.myirc_main.LoadListSoon();
          return;
        };
        B.last = Note.line.id;
        B.unread = Note.unread;
        B.mentions = Note.mentions;
        if (B === pas.myirc_shared.Cur) pas.myirc_lines.Arrived(Note.line);
        pas.myirc_list.ListSoon();
      };
    };
    $impl.Seen = function (E) {
      if (!pas.myirc_shared.Visible()) {
        pas.myirc_lines.Hidden();
        return;
      };
      pas.myirc_lines.MarkRead();
      pas.myirc_list.ListSoon();
      $impl.AskAll();
    };
    $impl.Number = function (Words) {
      var Result = 0;
      if ((new RegExp("^[1-9]\\d{0,14}$")).test(String(Words))) {
        Result = rtl.trunc(JSON.parse(Words))}
       else Result = 0;
      return Result;
    };
    $impl.Owns = function (Path) {
      var Result = false;
      Result = (new RegExp("^\\/my-irc(\\/|$)")).test(Path);
      return Result;
    };
    $impl.ViewPart = async function (View, Target) {
      var Result = false;
      if (View !== "irc") return false;
      await pas.myirc_main.Show($impl.Number(Target));
      pas.chat_shared.RenderSide();
      Result = true;
      return Result;
    };
    $impl.OpenPart = async function (Parts) {
      var Result = false;
      if (!pas.chat_shared.Same(Parts[1],"my-irc")) return false;
      await pas.myirc_main.Show($impl.Number(Parts[2]));
      Result = true;
      return Result;
    };
    $impl.StartPart = function () {
      document.addEventListener("visibilitychange",$impl.Seen);
      window.setInterval(function () {
        if (!pas.myirc_shared.LiveOn && pas.myirc_shared.Visible()) $impl.AskAll();
      },15000);
      if (document.body.dataset["view"] !== "irc") $impl.AskAll();
    };
  };
  $mod.$init = function () {
    pas.chat_shared.Me.my_irc = true;
    pas.myirc_lines.StartLines();
    pas.myirc_compose.StartCompose();
    pas.chat_shared.Extras.groups.unshift(pas.JS.New(["key","myirc","tab",window.t("My IRC"),"path","/my-irc","draw",pas.myirc_list.DrawList]));
    pas.chat_shared.C.parts.push(pas.JS.New(["start",$impl.StartPart,"view",$impl.ViewPart,"open",$impl.OpenPart,"owns",$impl.Owns,"leave",pas.myirc_main.Leave,"heard",$impl.Heard]));
  };
},["chat_shared","myirc_shared","myirc_main","myirc_list","myirc_lines","myirc_people","myirc_compose"]);

rtl.run('MyIrcPage');
}
