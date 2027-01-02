unit myirc_main;

{ Which window is shown: the list asked for, a window opened, and what is
  over its lines (its name, its topic, its buttons). }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// Asks for the networks and windows, and draws what changed.
procedure LoadList; async;
// The same a moment later, once for many changes.
procedure LoadListSoon;
// Shows My IRC in the chat's place, with the window asked for, or the one
// shown last.
procedure Show(Id: NativeInt); async;
// The page goes elsewhere.
procedure Leave;
procedure OpenWindow(Id: NativeInt);
// Opens a window the list may not have yet.
procedure OpenWhenListed(Id: NativeInt); async;
// The window shown, started over.
procedure Redraw;
procedure SetActive(N: TNetwork; Active: boolean); async;
function WindowUrl(Id: NativeInt): string;
procedure DrawHead;
function StateWords(N: TNetwork): string;
function StateDot(N: TNetwork): string;

implementation

uses myirc_list, myirc_lines, myirc_people, myirc_compose, myirc_forms, myirc_search;

var
  Asked: NativeInt = 0;       // counts the requests for the list
  Answered: NativeInt = 0;    // the latest one answered: an older answer is dropped
  Opening: boolean = False;   // Show is still finding the window
  Timer: NativeInt = 0;
  HeadWas: string = '';       // what the head was drawn from
  HelpWas: string = '';

function WindowUrl(Id: NativeInt): string;
begin
  Result := '/my-irc/' + Txt(Id);
end;

function StateDot(N: TNetwork): string;
begin
  if N.state = 'on' then Result := 'online'
  else if N.state = 'off' then Result := ''
  else Result := 'away';
end;

// The server's own words say more than the state does, when it has any.
function StateWords(N: TNetwork): string;
begin
  Result := N.status;
  if Result <> '' then Exit;
  case N.state of
    'on': Result := T('Connected');
    'queued': Result := T('Waiting for its turn to connect');
    'connecting': Result := T('Connecting...');
    'waiting': Result := T('Waiting to try again');
  else
    Result := T('Not connected');
  end;
end;

// ------------------------------------------------------------------ head

function ServerTopic(N: TNetwork): string;
begin
  Result := StateWords(N);
  if N.state <> 'on' then Exit;
  Result := Result + '. ' + T('You are %s.', N.me);
  if N.account <> '' then Result := Result + ' ' + T('Logged in as %s.', N.account);
  if N.certificate then Result := Result + ' ' + T('The site logs you in automatically.');
  if not SameName(N.me, N.nick) then Result := Result + ' ' + T('The nick you want is %s.', N.nick);
end;

procedure DrawHead;
var
  Head, Menu, Titles, Name, Tools, More, Topic: TEl;
  Now, Words: string;
begin
  Head := Find('#roomhead');
  Menu := IconBtn('menu', T('Channels'), 'menubtn');
  Hear(Menu, 'click', ToggleMenu);
  if Cur = nil then
  begin
    // no window yet: on a phone the left column is still reached from here
    HeadWas := '';
    Titles := El('div', 'titles');
    Titles.appendChild(El('h1', '', T('My IRC')));
    Head.replaceChildren(Menu, Titles);
    Exit;
  end;
  Words := Cur.topic;
  if Cur.kind = 'server' then Words := ServerTopic(CurNet)
  else if (Cur.kind = 'query') and (Words = '') then Words := T('A private conversation on %s. IRC does not encrypt it from end to end.', CurNet.name);
  Now := ToJson(TJSArray._of(Cur.id, Cur.name, CurNet.name, Words, Cur.muted));
  if Now = HeadWas then Exit;
  HeadWas := Now;
  Name := El('h1');
  Name.appendChild(El('bdi', 'roomname', ShownName(Cur, CurNet)));
  if Cur.kind <> 'server' then Name.appendChild(El('span', 'kindtag asis', CurNet.name));
  if Cur.muted then Name.appendChild(El('span', 'kindtag', T('muted')));
  Topic := El('p', 'topic');
  Topic.dir := 'auto';
  PutText(Topic, Words);
  if (Words = '') and (Cur.kind = 'channel') then Topic.textContent := T('No topic is set.');
  // a long topic opens under a click
  Hear(Topic, 'click', procedure(E: TJSEvent)
    begin
      if TJSElement(E.target).closest('a') = nil then SetClass(Topic, 'open', not Topic.classList.contains('open'));
    end);
  Titles := El('div', 'titles');
  Titles.append(Name, Topic);
  Tools := El('div', 'headtools');
  if Cur.kind <> 'server' then Tools.appendChild(SearchButton);
  if Cur.kind = 'channel' then Tools.appendChild(PeopleButton);
  More := IconBtn('down', T('More'));
  Hear(More, 'click', procedure(E: TJSEvent) begin MessageMenu(More, WindowItems(Cur, CurNet)); end);
  Tools.appendChild(More);
  Head.replaceChildren(Menu, Titles, Tools);
end;

// What the card between the head and the lines says: first steps on a network
// where the member is not logged in, or what there is before any network.
procedure DrawCard;
var
  Card: TEl;
  Now: string;
begin
  Card := Find('#card');
  Now := '';
  if Length(Data.networks) = 0 then Now := 'none'
  else if (Cur <> nil) and (Cur.kind = 'server') and (CurNet.account = '') and (not CurNet.certificate or (CurNet.state = 'on')) then Now := 'help ' + Txt(CurNet.id) + CurNet.host;
  if Now = HelpWas then Exit;
  HelpWas := Now;
  Card.replaceChildren;
  SetClass(document.body, 'irc-empty', Now = 'none');
  if Now = 'none' then Card.appendChild(NoNetworks)
  else if Now <> '' then Card.appendChild(FirstSteps(CurNet));
end;

// --------------------------------------------------------------- windows

// The window to show when none was asked for: the one shown last, else one
// with something for the member, else a channel, else a network's own.
function FirstWindow: TBuffer;
var
  N: TNetwork;
  B: TBuffer;
  Last: string;
begin
  Last := Stored('last');
  for N in Data.networks do
    for B in N.buffers do
      if Txt(B.id) = Last then Exit(B);
  for N in Data.networks do
    for B in N.buffers do
      if (B.mentions > 0) and not B.muted then Exit(B);
  Result := nil;
  for N in Data.networks do
    for B in N.buffers do
      if (B.kind = 'channel') or (Result = nil) then
      begin
        Result := B;
        if B.kind = 'channel' then Exit;
      end;
end;

procedure OpenWindow(Id: NativeInt);
begin
  if (Cur <> nil) and (Cur.id = Id) then
  begin
    GoDown;
    FocusBox;
  end
  else Route(WindowUrl(Id), True);
end;

procedure Redraw;
begin
  HeadWas := '';
  HelpWas := '';
  DrawHead;
  DrawCard;
  ShowBox;
  ShowPeople;
  ShowLines;
end;

// The list as the server has it now, into Data.
procedure Fetch; async;
var
  Mine: NativeInt;
  Got: TData;
begin
  Inc(Asked);
  Mine := Asked;
  window.clearTimeout(Timer);
  Timer := 0;
  try
    Got := TData(await(JSValue, Get('/api/myirc')));
  except
    // no longer for this member, or switched off
    if NativeInt(TJSObject(JSExceptValue)['status']) = 403 then Data := nil;
    raise;
  end;
  if Mine < Answered then Exit;
  Answered := Mine;
  Data := Got;
end;

procedure Show(Id: NativeInt); async;
var
  Generation: double;
  B: TBuffer;
begin
  Generation := S.generation;
  Opening := True;
  S.view := 'irc';
  S.title := T('My IRC');
  document.body.classList.add('irc-view');
  DrawHead;
  PutLines;
  try
    if (Data = nil) or (FindBuffer(Id) = nil) then await(JSValue, Fetch);
  except
    if Generation <> S.generation then Exit;
    Opening := False;
    raise;
  end;
  if Generation <> S.generation then Exit;
  Opening := False;
  B := FindBuffer(Id);
  if B = nil then B := FirstWindow;
  Cur := B;
  CurNet := NetOf(B);
  if B <> nil then
  begin
    Store('last', Txt(B.id));
    S.title := ShownName(B, CurNet);
    if B.id <> Id then window.history.replaceState(TJSObject.new, '', WindowUrl(B.id));
  end;
  Redraw;
end;

procedure Leave;
begin
  if not Shown then Exit;
  Opening := False;
  Cur := nil;
  CurNet := nil;
  document.body.classList.remove('irc-view');
  document.body.classList.remove('irc-empty');
  ShowBox;
  ShowPeople;
  ShowLines;
end;

procedure LoadList; async;
var
  B: TBuffer;
begin
  await(JSValue, Fetch);
  if Shown and not Opening then
  begin
    B := nil;
    if Cur <> nil then B := FindBuffer(Cur.id);
    if B <> nil then
    begin
      // read here already, whatever the answer on its way still said
      if Visible then
      begin
        B.unread := 0;
        B.mentions := 0;
      end;
      Cur := B;
      CurNet := NetOf(B);
      S.title := ShownName(B, CurNet);
      DrawHead;
      DrawCard;
      DrawHint;
    end
    // the window shown is gone, or there is a first one now
    else if (Cur <> nil) or (FirstWindow <> nil) then
    begin
      Route('/my-irc', 'replace');
      Exit;
    end
    else DrawCard;
  end;
  RenderSide;
end;

procedure Refresh; async;
begin
  try
    await(JSValue, LoadList);
  except
    // the next change asks again
  end;
end;

procedure LoadListSoon;
begin
  if Timer = 0 then Timer := window.setTimeout(@Refresh, 200);
end;

procedure OpenWhenListed(Id: NativeInt); async;
begin
  try
    if FindBuffer(Id) = nil then await(JSValue, LoadList);
  except
    Failed(JSExceptValue);
  end;
  if FindBuffer(Id) <> nil then OpenWindow(Id);
end;

procedure SetActive(N: TNetwork; Active: boolean); async;
var
  Value: string;
begin
  if Active then Value := '1' else Value := '0';
  try
    await(JSValue, Ask('/api/myirc/network/active', new(['id', N.id, 'on', Value])));
    await(JSValue, LoadList);
  except
    Failed(JSExceptValue);
  end;
end;

end.
