unit myirc_list;

{ My IRC in the chat's left column: its networks and their windows, what is
  unread in them, and the menu of each.  A tab of its own there, whose list
  chat_sidebar asks for. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// Draws the list into Nav, narrowed to the words typed, and says how many
// mentions and private messages wait in it; -1 while it is not known.
function DrawList(Nav: TEl; const Words: string): NativeInt;
procedure KeepLogin(N: TNetwork);
// The left column drawn again a moment later, once for many changes.
procedure ListSoon;
function WindowItems(B: TBuffer; N: TNetwork): TJSArray;
function ShownName(B: TBuffer; N: TNetwork): string;

implementation

uses chat_sidebar, myirc_main, myirc_forms;

var
  Timer: NativeInt = 0;

function ShownName(B: TBuffer; N: TNetwork): string;
begin
  if (B.kind = 'server') and (N <> nil) then Result := N.name else Result := B.name;
end;

// --------------------------------------------------------------- changes

procedure Change(const What: string; Fields: TJSObject; const Done: string); async;
begin
  try
    await(JSValue, Ask('/api/myirc/' + What, Fields));
    if Done <> '' then Toast(Done);
  except
    Failed(JSExceptValue);
  end;
  LoadList;
end;

function OneIf(Yes: boolean): string;
begin
  if Yes then Result := '1' else Result := '0';
end;

procedure Clear(B: TBuffer; const Name: string); async;
begin
  if not Confirm(T('Delete the history of %s kept here? This cannot be undone.', Name)) then Exit;
  await(JSValue, Change('clear', new(['buffer', B.id]), ''));
  if (Cur <> nil) and (Cur.id = B.id) then Redraw;
end;

procedure Leave(B: TBuffer);
begin
  if B.kind = 'channel' then
    if not Confirm(T('Leave %s? Its history kept here is deleted.', B.name)) then Exit;
  Change('close', new(['buffer', B.id]), '');
end;

procedure DeleteNetwork(N: TNetwork);
begin
  if not Confirm(T('Delete %s? You are disconnected from it, and its channels, messages and history kept here are gone for good.', N.name)) then Exit;
  Change('network/delete', new(['id', N.id]), '');
end;

// From the next connection on the site logs in with a certificate of the member's own.
procedure KeepLogin(N: TNetwork);
begin
  if not Confirm(T('Stay logged in to %s as %s?'#10#10'This site makes a certificate for you and adds it to your account there through NickServ. From the next connection on it logs you in, and your password is still not stored. Whoever runs this site could use the certificate too; you can take it back in this menu, or with NickServ''s CERT DEL from any IRC client.', N.name, N.account)) then Exit;
  Change('login/keep', new(['id', N.id]), T('Your certificate was sent to NickServ. Its answer is in the NickServ or server window.'));
end;

procedure ForgetLogin(N: TNetwork);
begin
  if not Confirm(T('Stop logging in to %s automatically? You will then log in with your password each time you connect.', N.name)) then Exit;
  Change('login/forget', new(['id', N.id]), T('The certificate is deleted. This site no longer logs in to %s for you.', N.name));
end;

function WindowItems(B: TBuffer; N: TNetwork): TJSArray;
var
  Items: TJSArray;
begin
  Items := TJSArray.new;
  Result := Items;
  if B.kind = 'server' then
  begin
    if N.active then Items.push(Item(T('Disconnect'), procedure begin SetActive(N, False); end, 'close'))
    else Items.push(Item(T('Connect'), procedure begin SetActive(N, True); end, 'beam'));
    if N.certificate then Items.push(Item(T('Stop logging in automatically'), procedure begin ForgetLogin(N); end, 'lock'))
    else if (N.state = 'on') and (N.account <> '') then
      Items.push(Item(T('Stay logged in without a password'), procedure begin KeepLogin(N); end, 'lock'));
    Items.push(Item(T('Join a channel'), procedure begin JoinForm(N); end, 'plus'));
    Items.push(Item(T('Change this network'), procedure begin NetworkForm(N); end, 'edit'));
  end;
  if (B.kind = 'channel') and B.joined then Items.push(Item(T('Banned people'), procedure begin ShowBans(B); end, 'lock'));
  if B.muted then Items.push(Item(T('Stop muting'), procedure begin Change('mute', new(['buffer', B.id, 'on', '0']), ''); end, 'bell'))
  else Items.push(Item(T('Mute'), procedure begin Change('mute', new(['buffer', B.id, 'on', '1']), ''); end, 'bell'));
  if B.kind <> 'server' then
  begin
    if B.reactions then
      Items.push(Item(T('Turn reactions off here'), procedure begin Change('reactions', new(['buffer', B.id, 'on', OneIf(False)]), ''); end, 'react'))
    else
      Items.push(Item(T('Turn reactions on here'), procedure begin Change('reactions', new(['buffer', B.id, 'on', OneIf(True)]), ''); end, 'react'));
  end;
  Items.push(Item(T('Clear history'), procedure begin Clear(B, ShownName(B, N)); end, 'trash', 'bad'));
  if B.kind = 'channel' then Items.push(Item(T('Leave channel'), procedure begin Leave(B); end, 'close', 'bad'))
  else if B.kind = 'query' then Items.push(Item(T('Close conversation'), procedure begin Leave(B); end, 'close', 'bad'))
  else Items.push(Item(T('Delete this network'), procedure begin DeleteNetwork(N); end, 'trash', 'bad'));
end;

// --------------------------------------------------------------- drawing

function Number(N: NativeInt): string;
begin
  if N > 99 then Result := '99+' else Result := Txt(N);
end;

function NetKey(N: TNetwork): string;
begin
  Result := 'irc-' + Txt(N.id);
end;

// The network's own robots, which answer a command: nobody is waiting there.
function IsService(B: TBuffer): boolean;
begin
  Result := (B.kind = 'query') and TJSRegexp.new('^(nick|chan|sasl|memo|host|group|bot|oper|help|info|stat|alis)serv$|^alis$', 'i').test(B.name);
end;

// How much in a window is for the member: everything in a private
// conversation, the mentions anywhere else.
function ForMe(B: TBuffer): NativeInt;
begin
  Result := B.mentions;
  if IsService(B) then Result := 0
  else if B.kind = 'query' then Result := B.unread;
end;

// A network's state: green while connected, amber while it is being tried.
function Dot(N: TNetwork): TEl;
begin
  Result := El('span', 'dot ' + StateDot(N));
  Result.title := StateWords(N);
  Result.setAttribute('role', 'img');
  Result.setAttribute('aria-label', StateWords(N));
end;

function WindowRow(B: TBuffer; N: TNetwork): TEl;
var
  Name, Sign: string;
  Waiting: NativeInt;
  More, Add, Badge: TEl;
  Here: boolean;
begin
  Result := TEl(TJSObject(Link(WindowUrl(B.id), 'room')));
  Result.dataset['buffer'] := Txt(B.id);
  Here := (Cur <> nil) and (Cur.id = B.id);
  if Here then Result.classList.add('active');
  if B.muted then Result.classList.add('quiet');
  Name := B.name;
  Sign := '';
  if B.kind = 'server' then
  begin
    // the network itself, which its channels are under
    Name := N.name;
    Result.classList.add('ircnet');
    Result.title := T('Open the server window');
  end
  else if B.kind = 'channel' then
  begin
    if not B.joined then Result.classList.add('gone');
    if TJSString(Name).charAt(0) = '#' then
    begin
      Sign := '#';
      Name := TJSString(Name).slice(1);
    end;
  end;
  if B.kind = 'server' then Result.appendChild(FoldButton('', NetKey(N)))
  else if B.kind = 'query' then Result.appendChild(Avatar(Name, '', 'tiny'))
  else Result.appendChild(El('span', 'sigil', Sign));
  Result.appendChild(El('bdi', 'name', Name));
  if B.kind = 'server' then Result.appendChild(Dot(N));
  if B.problem <> '' then Result.title := B.problem;
  // what is open and looked at is read; a muted one keeps quiet
  if not B.muted and not (Here and Visible) then
  begin
    Waiting := ForMe(B);
    if B.unread > 0 then Result.classList.add('unread');
    if Waiting > 0 then
    begin
      Badge := El('span', 'badge mention', Number(Waiting));
      if B.kind <> 'query' then Badge.textContent := '@' + Number(Waiting);
      Badge.title := TN(Waiting, '%d for you', '%d for you');
      Result.appendChild(Badge);
    end
    else if B.unread > 0 then
    begin
      Badge := El('span', 'badge', Number(B.unread));
      Badge.title := TN(B.unread, '%d unread message', '%d unread messages');
      Result.appendChild(Badge);
    end;
  end;
  More := IconBtn('down', T('More'), 'rowmenu');
  Hear(More, 'click', procedure(E: TJSEvent)
    begin
      E.preventDefault;
      E.stopPropagation;
      PopMenu(More, WindowItems(B, N));
    end);
  Result.appendChild(More);
  if B.kind <> 'server' then Exit;
  Add := IconBtn('plus', T('Join a channel on %s', N.name), 'small');
  Hear(Add, 'click', procedure(E: TJSEvent)
    begin
      E.preventDefault;
      E.stopPropagation;
      JoinForm(N);
    end);
  Result.appendChild(Add);
end;

function DrawList(Nav: TEl; const Words: string): NativeInt;
var
  N: TNetwork;
  B: TBuffer;
  Row, Badge: TEl;
  Folded: boolean;
  Unseen: NativeInt;    // under what is folded

  function Here(B: TBuffer): boolean;
  begin
    Result := (Cur <> nil) and (Cur.id = B.id);
  end;

  function Quiet(B: TBuffer): boolean;
  begin
    Result := B.muted or Here(B) and Visible;
  end;

  function Fits(B: TBuffer): boolean;
  begin
    Result := (Words = '') or TJSString(TJSString(ShownName(B, N)).toLowerCase).includes(Words);
  end;

  procedure AddBadge(Row: TEl; Count: NativeInt; const Cls, Title: string);
  begin
    if Count = 0 then Exit;
    Badge := El('span', 'badge' + Cls, Number(Count));
    Badge.title := Title;
    Row.querySelector('.rowmenu, .groupfold').before(Badge);
  end;

  // People the member writes with, and the network's services, each under a
  // heading of their own.
  procedure Queries(Services: boolean; const Title, Key: string);
  var
    Q: TBuffer;
    Head: TEl;
    Closed: boolean;
    Count: NativeInt;
  begin
    Head := nil;
    Count := 0;
    Closed := (Words = '') and GroupFolded(Key, Services);
    for Q in N.buffers do
    begin
      if (Q.kind <> 'query') or (IsService(Q) <> Services) or not Fits(Q) then Continue;
      if Head = nil then
      begin
        Head := TEl(GroupHead(Title, Key, Services));
        Head.classList.add('ircsub');
        Nav.appendChild(Head);
      end;
      if Closed and not Quiet(Q) then Count := Count + Q.unread;
      if not Closed or Here(Q) then Nav.appendChild(WindowRow(Q, N));
    end;
    if Count = 0 then Exit;
    Badge := El('span', 'badge', Number(Count));
    if not Services then Badge.classList.add('mention');
    Badge.title := TN(Count, '%d unread message', '%d unread messages');
    Head.appendChild(Badge);
  end;

begin
  if Data = nil then Exit(-1);
  Result := 0;
  for N in Data.networks do
  begin
    Folded := (Words = '') and GroupFolded(NetKey(N));
    Unseen := 0;
    for B in N.buffers do
      if not Quiet(B) then
      begin
        Result := Result + ForMe(B);
        if Folded and (B.kind <> 'server') then Unseen := Unseen + ForMe(B);
      end;
    // words typed: the network is named over what they find in it
    Row := nil;
    for B in N.buffers do
      if Fits(B) then Row := Nav;
    if Row = nil then Continue;
    Row := nil;
    for B in N.buffers do
      if B.kind = 'server' then Row := WindowRow(B, N);
    if Row <> nil then
    begin
      AddBadge(Row, Unseen, ' mention', T('Mentions and private messages'));
      Nav.appendChild(Row);
    end;
    for B in N.buffers do
      if (B.kind = 'channel') and Fits(B) and (not Folded or Here(B)) then Nav.appendChild(WindowRow(B, N));
    if Folded then
    begin
      for B in N.buffers do
        if (B.kind = 'query') and Here(B) then Nav.appendChild(WindowRow(B, N));
      Continue;
    end;
    Queries(False, T('Private'), NetKey(N) + '-private');
    Queries(True, T('Services'), NetKey(N) + '-services');
  end;
  if (Words <> '') or (Length(Data.networks) >= Data.nets_max) then Exit;
  Row := Button('small-link ircaddnet', '', procedure begin NetworkForm(nil); end);
  Row.append(TEl(Icon('plus')), El('span', '', T('Add a network')));
  Nav.appendChild(Row);
end;

procedure ListSoon;
begin
  if Timer = 0 then Timer := window.setTimeout(procedure
    begin
      Timer := 0;
      RenderSide;
    end, 150);
end;

end.
