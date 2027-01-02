unit chat_panels;

{ The side panel: a thread, pinned messages, people, a new channel, and the searches. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared;

procedure OpenThread(Id: double); async;
procedure AddThread(Messages: TJSArray);
procedure OpenPins; async;
procedure OpenMembers; async;
procedure RestPeople;
// Whether the people of an IRC channel stand beside it: the window is wide
// and the reader has not closed them.
function PeopleRest: boolean;
function RankHead(const Rank: string; Count: NativeInt): TEl;
function RankMark(const Rank: string): TEl;
procedure KeepResting(const Choice: string);
procedure HereChanged;
procedure Command(const Text: string); async;
procedure NewRoom;
procedure OpenSearchAll;
procedure OpenSearch;

implementation

uses chat_rooms, chat_messages, chat_answer, chat_sync, chat_composer, chat_private;

type
  // Someone in the list of who is here, or of a channel's members.
  TPerson = class external name 'Object'(TJSObject)
    name: string;
    avatar: JSValue;
    away: JSValue;
    online: JSValue;
    owner: JSValue;
    roles: JSValue;
    rank: string;   // on IRC: operator, voice or nothing
  end;
  TPersonArray = array of TPerson;

  // Who is in a channel on IRC; count is -1 while that is not known.
  TPresent = class external name 'Object'(TJSObject)
    count: NativeInt;
    people: TPersonArray;
  end;


  TLoadOlder = reference to procedure;

function ParseJson(Text: JSValue): JSValue; external name 'JSON.parse';

var
  // The words of the search of all chats stay while the reader looks at a hit and comes back.
  AllWords: string = '';

procedure OpenThread(Id: double); async;
var
  Box, List, Area: TEl;
  Messages: TJSArray;
begin
  Box := OpenPanel(T('Thread'), 'thread');
  S.thread := Id;
  S.threadMessages.clear;
  List := El('div', 'threadlist');
  Box.appendChild(List);
  KeepPinned(List);
  if SiteBase.path <> '/m/' + String(JSValue(Id)) then
    window.history.replaceState(TJSObject.new, '', '/m/' + String(JSValue(Id)));
  try
    Messages := await(TJSArray, Get('/api/thread?id=' + String(JSValue(Id))));
    if S.thread <> Id then Exit;
    AddThread(Messages);
  except
    Failed(JSExceptValue);
  end;
  Area := El('div', 'panelcomposer');
  Box.appendChild(Area);
  RenderComposer(Area, Id);
end;

procedure AddThread(Messages: TJSArray);
var
  List, Root, Count: TEl;
  Stick: boolean;
  I: NativeInt;
begin
  List := Find('.threadlist', Panel);
  if not Truthy(List) then Exit;
  Stick := List.pinned or NearBottom(List);
  for I := 0 to Messages.length - 1 do Upsert(TMsg(Messages[I]), List, S.threadMessages, True);
  Root := TEl(List.querySelector('.msg'));
  if Truthy(Root) and not Truthy(Find('.threadcount', List)) then Root.after(El('div', 'threadcount'));
  Count := Find('.threadcount', List);
  if Truthy(Count) then Count.textContent := TN(S.threadMessages.size - 1, '%d replies', '%d replies');
  Regroup(List);
  if Stick then List.scrollTop := List.scrollHeight;
end;

procedure OpenPins; async;
var
  Box, Holder: TEl;
  List: TJSArray;
  I: NativeInt;
begin
  Box := OpenPanel(T('Pinned'), 'pins');
  try
    List := await(TJSArray, Get('/api/pins?room=' + Enc(S.room)));
    if not Truthy(List.length) then
      Box.appendChild(El('p', 'notice',
        T('Nothing is pinned here. The channel''s owner and moderators pin messages that should stay in view.')));
    Holder := El('div', 'threadlist');
    for I := 0 to List.length - 1 do Holder.appendChild(RenderMessage(TMsg(List[I]), True));
    Box.appendChild(Holder);
  except
    Failed(JSExceptValue);
  end;
end;

// A member's standing at a glance: green here, yellow here but away, gray
// not here. The title says it in words for a screen reader.
function StatusDot(Online, Away: JSValue): TEl;
var
  State: string;
begin
  if Online then
  begin
    if Away then State := 'away' else State := 'online';
  end
  else State := 'off';
  Result := El('span', 'dot ' + State);
  if State = 'online' then Result.title := T('Online')
  else if State = 'away' then Result.title := T('Away')
  else Result.title := T('Not here');
end;

function SmallFace(P: TPerson): string;
begin
  if P.away then Result := 'small away' else Result := 'small';
end;

// The members in the open room now, one line each, into List.
procedure FillHere(List: TEl);
var
  I: NativeInt;
  P: TPerson;
  Who: TJSHTMLAnchorElement;
  Row: TEl;
begin
  List.replaceChildren;
  for I := 0 to S.here.length - 1 do
  begin
    P := TPerson(S.here[I]);
    Who := Link('/u/' + Enc(P.name), 'who');
    Who.append(Avatar(P.name, P.avatar, SmallFace(P)), StatusDot(True, P.away), El('span', '', P.name));
    Row := El('div', 'person');
    Row.appendChild(Who);
    if P.away then Row.appendChild(El('span', 'role', T('away')));
    List.appendChild(Row);
  end;
  if S.here.length = 0 then List.appendChild(El('p', 'notice', T('Nobody else is here right now')));
end;

// The list beside a relayed channel follows who comes and goes.
procedure HereChanged;
var
  List: TEl;
begin
  List := Find('#panel .herelist');
  if List = nil then Exit;
  FillHere(List);
  Find('#panel .herecount').textContent := String(JSValue(S.here.length));
end;

// Keeps the reader's choice to have the two lists beside the channel or not.
procedure KeepResting(const Choice: string);
begin
  try
    window.localStorage.setItem('irc-people', Choice);
  except
  end;
end;

// A relayed channel's people: those on IRC, and below them those here.
procedure OpenBridged(const Cls: string);
var
  Box, There, List, Head: TEl;
  Room: string;

  procedure Show; async;
  var
    Data: TPresent;
    N: NativeInt;

    procedure AddRank(const Rank: string);
    var
      P: TPerson;
      Row, Who: TEl;
      Found: TJSArray;
      I: NativeInt;
    begin
      Found := TJSArray(JSValue(Data.people)).filter(function(One: JSValue; Index: NativeInt; All: TJSArray): boolean begin Result := TPerson(One).rank = Rank; end);
      if Found.length = 0 then Exit;
      List.appendChild(RankHead(Rank, Found.length));
      for I := 0 to Found.length - 1 do
      begin
        P := TPerson(Found[I]);
        Row := El('div', 'person');
        Who := El('span', 'who');
        Who.append(RankMark(Rank), El('span', 'nick', P.name));
        Row.appendChild(Who);
        List.appendChild(Row);
      end;
    end;

  begin
    if not document.hidden then
      try
        Data := await(TPresent, Get('/api/room/people?room=' + Enc(Room)));
        if not List.isConnected then Exit;
        if Data.count < 0 then There.textContent := '' else There.textContent := String(JSValue(Data.count));
        N := List.scrollTop;
        List.replaceChildren;
        if Data.count < 0 then List.appendChild(El('p', 'notice', T('The list from IRC has not arrived yet.')))
        else if Me.name = '' then List.appendChild(El('p', 'notice', T('Sign in to see their names.')));
        AddRank('operator');
        AddRank('voice');
        AddRank('');
        List.scrollTop := N;
      except
        // the next round asks again
      end;
    window.setTimeout(procedure
      begin
        if List.isConnected then Show;
      end, 30000);
  end;

  function Heading(const Words, CountCls: string): TEl;
  begin
    Head := El('h4', '', Words + ' ');
    Result := El('span', 'dim ' + CountCls);
    Head.appendChild(Result);
    Box.appendChild(Head);
  end;

begin
  Room := S.room;
  Box := OpenPanel(T('People'), Cls);
  Find('header .iconbtn', Box).addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent) begin KeepResting('off'); end));
  There := Heading('IRC ' + S.info.bridge_from, 'irccount');
  List := El('div', 'memberlist irclist');
  Box.appendChild(List);
  Heading(string(TJSHTMLElement(document.body).dataset['site']), 'herecount');
  Box.appendChild(El('div', 'memberlist herelist'));
  HereChanged;
  Show;
end;

// Over those of one rank in a channel on IRC, with how many they are.
function RankHead(const Rank: string; Count: NativeInt): TEl;
var
  Words: string;
begin
  if Rank = 'operator' then Words := T('Operators')
  else if Rank = 'voice' then Words := T('Voice')
  else Words := T('Everyone else');
  Result := El('h5', '', Words + ' ' + String(JSValue(Count)));
end;

// What IRC writes before the name of somebody of that rank.
function RankMark(const Rank: string): TEl;
begin
  Result := El('b', 'rank');
  if Rank = 'operator' then Result.textContent := '@'
  else if Rank = 'voice' then
  begin
    Result.textContent := '+';
    Result.classList.add('voice');
  end;
end;

// On a wide window a relayed channel opens with its people beside it.
function PeopleRest: boolean;
var
  Choice: JSValue;
begin
  Choice := nil;
  try
    Choice := window.localStorage.getItem('irc-people');
  except
  end;
  Result := (window.innerWidth >= 1100) and not Same(Choice, 'off');
end;

procedure RestPeople;
begin
  if PeopleRest and Find('#panel').hidden then OpenBridged('members bridged resting');
end;

// Who is here now, then who is in a private room (with invite and take-out)
// or holds a role in a public one.
procedure OpenMembers; async;
var
  Info: TRoomInfo;
  Box, Here, List, Form: TEl;
  Name: TJSHTMLInputElement;
  Go: TEl;

  procedure Show; async; forward;

  procedure AddMember(P: TPerson);
  var
    Who: TJSHTMLAnchorElement;
    Row, Out: TEl;
  begin
    Row := El('div', 'person');
    Who := Link('/u/' + Enc(P.name), 'who');
    Who.append(Avatar(P.name, P.avatar, SmallFace(P)), StatusDot(P.online, P.away), El('span', '', P.name));
    Row.appendChild(Who);
    if P.owner then Row.appendChild(El('span', 'role', T('owner')));
    if P.roles then
      Row.appendChild(El('span', 'role', TJSString(P.roles).replace('room-moderator', T('moderator'))));
    if Info.&private and MayHere('kick') and not Truthy(P.owner) and (P.name <> Me.name) then
    begin
      Out := El('button', 'small-link', T('Remove'));
      TJSHTMLButtonElement(TJSElement(Out))._type := 'button';
      Out.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent) async
        begin
          await(Command('/kick ' + P.name));
          Show;
        end));
      Row.appendChild(Out);
    end;
    List.appendChild(Row);
  end;

  procedure Show; async;
  var
    People: TJSArray;
    N: NativeInt;
  begin
    try
      People := await(TJSArray, Get('/api/room/members?room=' + Enc(Info.slug)));
      List.replaceChildren;
      if not Truthy(People.length) then
        if Info.owner then
          List.appendChild(El('p', 'notice', T('%s owns this channel. Nobody else holds a role in it.', Info.owner)))
        else
          List.appendChild(El('p', 'notice', T('Nobody holds a role in this channel. Site moderators look after it.')));
      for N := 0 to People.length - 1 do AddMember(TPerson(People[N]));
    except
      Failed(JSExceptValue);
    end;
  end;

begin
  Info := S.info;
  if Truthy(Info.bridge) then
  begin
    KeepResting('on');
    OpenBridged('members bridged');
    Exit;
  end;
  Box := OpenPanel(T('People'), 'members');
  if Truthy(S.here.length) then Box.appendChild(El('h4', '', T('Here now')))
  else Box.appendChild(El('h4', '', T('Nobody else is here right now')));
  Here := El('div', 'memberlist');
  if Truthy(S.here.length) then FillHere(Here);
  Box.appendChild(Here);
  if Info.&private then Box.appendChild(El('h4', '', T('In this channel')))
  else Box.appendChild(El('h4', '', T('Channel moderators')));
  List := El('div', 'memberlist');
  Box.appendChild(List);
  await(Show);
  if Info.&private and MayHere('invite') then
  begin
    Form := El('form', 'invite');
    Name := TJSHTMLInputElement(TJSElement(El('input')));
    Name.placeholder := T('Invite someone by name');
    Go := El('button', 'primary', T('Invite'));
    Form.append(Name, Go);
    Form.addEventListener('submit', TJSRawEventHandler(procedure(E: TJSEvent) async
      begin
        E.preventDefault;
        if TJSString(Name.value).trim = '' then Exit;
        await(Command('/invite ' + TJSString(Name.value).trim));
        Name.value := '';
        Show;
      end));
    Box.appendChild(Form);
  end;
  if Info.&private then
    Box.appendChild(El('p', 'hint',
      T('Commands work too: /invite name, /kick name, /op name makes a channel moderator.')))
  else
    Box.appendChild(El('p', 'hint',
      T('The owner names channel moderators with /op name. /mute name [minutes] quiets someone here.')));
end;

// Runs a slash command in the open room, showing its answer as a toast.
procedure Command(const Text: string); async;
var
  Answer: TJSObject;
begin
  try
    Answer := TJSObject(ParseJson(await(JSValue, Post('/api/post', new(['room', S.room, 'body', Text])))));
    if Answer['info'] then Toast(Answer['info']);
    SyncNow;
  except
    Failed(JSExceptValue);
  end;
end;

// Opening a room: public channels for those allowed, private rooms for members.
procedure NewRoom;
var
  Box, Form, NameLabel, TopicLabel, Kind, Go: TEl;
  Name, Topic, Priv: TJSHTMLInputElement;
begin
  Box := OpenPanel(T('Open a channel'), 'newroom');
  Body.classList.remove('menu');
  Form := El('form', 'settings');
  NameLabel := El('label');
  NameLabel.appendChild(El('span', '', T('Name')));
  Name := TJSHTMLInputElement(TJSElement(El('input')));
  Name.placeholder := T('lowercase-with-hyphens');
  Name.maxLength := 40;
  NameLabel.appendChild(Name);
  TopicLabel := El('label');
  TopicLabel.appendChild(El('span', '', T('What it is for')));
  Topic := TJSHTMLInputElement(TJSElement(El('input')));
  TopicLabel.appendChild(Topic);
  Kind := El('label', 'check');
  Priv := TJSHTMLInputElement(TJSElement(El('input')));
  Priv._type := 'checkbox';
  Priv.checked := not May('create-channel');
  Priv.disabled := not May('create-channel') or not May('create-private');
  Kind.append(Priv, document.createTextNode(T(' Private: only people invited see it')));
  Go := El('button', 'primary', T('Open it'));
  Form.append(NameLabel, TopicLabel, Kind, Go);
  Box.appendChild(Form);
  Name.focus;
  Name.addEventListener('input', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      Name.value := TJSString(TJSString(Name.value).toLowerCase).replace(TJSRegexp.new('[^a-z0-9-]+', 'g'), '-');
    end));
  Form.addEventListener('submit', TJSRawEventHandler(procedure(E: TJSEvent) async
    var
      Made: TJSObject;
      Flag: string;
    begin
      E.preventDefault;
      try
        if Priv.checked then Flag := '1' else Flag := '0';
        Made := TJSObject(ParseJson(await(JSValue, Post('/api/room/create', new([
          'slug', TJSString(Name.value).replace(TJSRegexp.new('^-+|-+$', 'g'), ''),
          'topic', Topic.value, 'private', Flag])))));
        RoomsWanted := True;
        Route('/p/' + Enc(Made['slug']), True);
      except
        Failed(JSExceptValue);
      end;
    end));
end;

// Whether every word of a search starts a word in Text, as the server finds them.
function StartsWords(const Text, Words: string): boolean;
var
  List: TJSArray;
  I: NativeInt;
  W, Pattern: string;
begin
  List := TJSArray(JSValue(TJSString(Words).split(TJSRegexp.new('\s+'))));
  Result := False;
  for I := 0 to List.length - 1 do
  begin
    W := String(List[I]);
    if W = '' then Continue;
    Pattern := String(TJSString(W).replace(TJSRegexp.new('[.*+?^${}()|[\]\\]', 'g'), '\$&'));
    if TJSRegexp.new('^[\p{L}\p{N}]', 'u').test(W) then Pattern := '(^|[^\p{L}\p{N}])' + Pattern;
    if not TJSRegexp.new(Pattern, 'iu').test(Text) then Exit(False);
    Result := True;
  end;
end;

// A hit found by the name of a file it carries shows which file.
procedure MarkFoundFiles(Node: TEl; const Words: string);
var
  Names: TJSNodeList;
  I: NativeInt;
begin
  Names := Node.querySelectorAll('.fname');
  for I := 0 to Names.length - 1 do
    if StartsWords(String(Names.item(I).textContent), Words) then TEl(Names.item(I)).classList.add('found');
end;

// Under a full page of hits, a button that asks for the ones before them.
procedure AddOlder(Results: TEl; Load: TLoadOlder);
var
  More: TEl;
begin
  More := El('button', 'small-link older', T('Show more'));
  More.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      More.remove;
      Load();
    end));
  Results.appendChild(More);
end;

// A hit of a search opens its message, but for a click on a link or a button in it.
procedure OpensMessage(Node: TEl; M: TMsg);
begin
  Node.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      if Truthy(TJSElement(E.target).closest('a, button')) then Exit;
      Route('/m/' + String(JSValue(M.id)), True);
    end));
end;

// Every channel the reader may read, searched in the main area.
procedure OpenSearchAll;
var
  Head, MenuButton, Results: TEl;
  Input: TJSHTMLInputElement;
  Timer, Asked: NativeInt;

  procedure AddHit(M: TMsg; const Q: string);
  var
    Node, Header: TEl;
  begin
    Node := RenderMessage(M, True);
    Node.classList.add('result');
    // which channel it was said in
    Header := TEl(Node.querySelector('header'));
    if Truthy(Header) then Header.appendChild(El('span', 'where', '#' + M.room));
    MarkFoundFiles(Node, Q);
    OpensMessage(Node, M);
    Results.appendChild(Node);
  end;

  // The hits before message Before (0: the newest), under those shown.
  procedure Show(const Q: string; Before: double; Turn: NativeInt); async;
  var
    I: NativeInt;
    List: TJSArray;
    Ask: string;
  begin
    Ask := '/api/search?q=' + Enc(Q);
    if Before > 0 then Ask := Ask + '&before=' + String(JSValue(Before));
    try
      List := await(TJSArray, Get(Ask));
      if (Turn <> Asked) or not Results.isConnected then Exit;
      if Before = 0 then Results.replaceChildren;
      if (Before = 0) and not Truthy(List.length) then Results.appendChild(El('p', 'notice', T('Nothing found.')));
      for I := 0 to List.length - 1 do AddHit(TMsg(List[I]), Q);
      if List.length = 50 then
        AddOlder(Results, procedure
          begin
            Show(Q, TMsg(List[List.length - 1]).id, Turn);
          end);
    except
      Failed(JSExceptValue);
    end;
  end;

  procedure Run;
  begin
    AllWords := TJSString(Input.value).trim;
    Inc(Asked);
    if TJSString(AllWords).length < 2 then
    begin
      Results.replaceChildren;
      Exit;
    end;
    Show(AllWords, 0, Asked);
  end;

begin
  S.view := 'search';
  S.title := T('Search all chats');
  Head := Find('#roomhead');
  MenuButton := IconButton('menu', T('Channels'), 'menubtn');
  MenuButton.addEventListener('click', ToggleMenu);
  Head.append(MenuButton, El('div', 'titles'));
  Find('.titles', Head).appendChild(El('h1', '', S.title));
  Stream.className := 'findall-view';
  Stream.noPin := True;
  Input := TJSHTMLInputElement(TJSElement(El('input')));
  Input._type := 'search';
  Input.placeholder := T('Words to find');
  Input.value := AllWords;
  Results := El('div', 'findall-hits');
  Stream.append(Input, El('p', 'notice',
    T('This searches every channel you can read. To search a private conversation, open it and search there.')), Results);
  Timer := 0;
  Asked := 0;
  Input.addEventListener('input', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      window.clearTimeout(Timer);
      Timer := window.setTimeout(procedure begin Run; end, 300);
    end));
  Input.focus;
  if AllWords <> '' then Run;
end;

procedure OpenSearch;
var
  Box, Scope, Results: TEl;
  Input, Only: TJSHTMLInputElement;
  InDm: boolean;
  WithName: string;
  Timer, Asked: NativeInt;

  procedure AddFound(M, Payload: TJSObject; const Q: string);
  var
    Node: TEl;
  begin
    Node := RenderDm(M, Payload);
    Node.classList.add('result');
    Node.querySelector('.more').remove;
    Node.menu := nil;
    MarkFoundFiles(Node, Q);
    Node.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent)
      var
        There: TEl;
      begin
        if Truthy(TJSElement(E.target).closest('a, button')) then Exit;
        There := TEl(Stream.querySelector('.msg[data-id="' + String(M['id']) + '"]'));
        if not Truthy(There) or (S.dm <> WithName) then
        begin
          Toast(T('That message is older than the ones shown here.'));
          Exit;
        end;
        Flash(There);
      end));
    Results.appendChild(Node);
  end;

  procedure AddHit(M: TMsg; const Q: string);
  var
    Node: TEl;
  begin
    Node := RenderMessage(M, True);
    Node.classList.add('result');
    MarkFoundFiles(Node, Q);
    OpensMessage(Node, M);
    Results.appendChild(Node);
  end;

  // The hits before message Before (0: the newest), under those shown:
  // the conversation's come oldest first, 100 at a time; a channel's newest first, 50.
  procedure Show(const Q: string; Before: double; Turn: NativeInt); async;
  var
    Ask: string;
    Found: TJSArray;
    I, Full: NativeInt;
    Oldest: double;
    M, Payload: TJSObject;
    InConversation: boolean;
  begin
    InConversation := InDm and Only.checked;
    if InConversation then
    begin
      Ask := '/api/dm/search?with=' + Enc(WithName) + '&q=' + Enc(Q);
      Full := 100;
    end
    else
    begin
      Ask := '/api/search?q=' + Enc(Q);
      if Only.checked and not InDm then Ask := Ask + '&room=' + Enc(S.room);
      Full := 50;
    end;
    if Before > 0 then Ask := Ask + '&before=' + String(JSValue(Before));
    try
      Found := await(TJSArray, Get(Ask));
      if Turn <> Asked then Exit;
      if InConversation then Found.reverse;
      if Before = 0 then Results.replaceChildren;
      if (Before = 0) and not Truthy(Found.length) then Results.appendChild(El('p', 'notice', T('Nothing found.')));
      Oldest := 0;
      for I := 0 to Found.length - 1 do
      begin
        M := TJSObject(Found[I]);
        Oldest := double(M['id']);
        if InConversation then
        begin
          Payload := await(OpenSealed(M));
          if Turn <> Asked then Exit;
          AddFound(M, Payload, Q);
        end
        else AddHit(TMsg(M), Q);
      end;
      if Found.length = Full then
        AddOlder(Results, procedure
          begin
            Show(Q, Oldest, Turn);
          end);
    except
      Failed(JSExceptValue);
    end;
  end;

  procedure Run;
  var
    Q: string;
  begin
    Q := TJSString(Input.value).trim;
    Inc(Asked);
    if TJSString(Q).length < 2 then
    begin
      Results.replaceChildren;
      Exit;
    end;
    Show(Q, 0, Asked);
  end;

begin
  Box := OpenPanel(T('Search'), 'search');
  Input := TJSHTMLInputElement(TJSElement(El('input')));
  Input._type := 'search';
  Input.placeholder := T('Words to find');
  Scope := El('label', 'scope');
  Only := TJSHTMLInputElement(TJSElement(El('input')));
  Only._type := 'checkbox';
  InDm := S.view = 'dm';
  WithName := S.dm;
  Only.checked := (S.view = 'room') or InDm;
  if InDm then Scope.append(Only, document.createTextNode(T(' only in this conversation')))
  else Scope.append(Only, document.createTextNode(T(' only in this channel')));
  Results := El('div', 'threadlist');
  Box.append(Input, Scope, Results);
  // The server finds words only in what it can read.
  if InDm and S.dmLocked then
    Box.insertBefore(El('p', 'notice', T('Locked messages are not searched: the server cannot read them.')), Results);
  Input.focus;
  Timer := 0;
  Asked := 0;
  Input.addEventListener('input', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      window.clearTimeout(Timer);
      Timer := window.setTimeout(procedure begin Run; end, 300);
    end));
  Only.addEventListener('change', TJSRawEventHandler(procedure(E: TJSEvent) begin Run; end));
end;

end.
