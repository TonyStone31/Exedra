unit myirc_list;

{ My IRC in the chat's left column: its networks and their windows, what is
  unread in them, and the menu of each.  A group like the others there, which
  chat_sidebar asks to draw itself. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// Draws the group into Nav, narrowed to the words typed, and says how many
// mentions and private messages wait in it.
function DrawGroup(Nav: TEl; const Words: string): NativeInt;
procedure KeepLogin(N: TNetwork);
// The left column drawn again a moment later, once for many changes.
procedure ListSoon;
function WindowItems(B: TBuffer; N: TNetwork): TJSArray;
function ShownName(B: TBuffer; N: TNetwork): string;

implementation

uses chat_sidebar, myirc_main, myirc_forms;

const
  GROUP = 'myirc';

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
  if not Confirm(T('Stop logging in to %s by itself? You then log in with your password after each connect.', N.name)) then Exit;
  Change('login/forget', new(['id', N.id]), T('The certificate is gone. This site no longer logs in to %s for you.', N.name));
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
    if N.certificate then Items.push(Item(T('Stop logging in by itself'), procedure begin ForgetLogin(N); end, 'lock'))
    else if (N.state = 'on') and (N.account <> '') then
      Items.push(Item(T('Stay logged in without a password'), procedure begin KeepLogin(N); end, 'lock'));
    Items.push(Item(T('Join a channel'), procedure begin JoinForm(N); end, 'plus'));
    Items.push(Item(T('Change this network'), procedure begin NetworkForm(N); end, 'edit'));
  end;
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

function WindowRow(B: TBuffer; N: TNetwork): TEl;
var
  Name, Sign: string;
  Waiting: NativeInt;
  More, Badge: TEl;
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
    Name := T('Server');
    Sign := '*';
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
  if B.kind = 'query' then Result.appendChild(Avatar(Name, '', 'tiny')) else Result.appendChild(El('span', 'sigil', Sign));
  Result.appendChild(El('bdi', 'name', Name));
  if B.problem <> '' then Result.title := B.problem;
  // what is open and looked at is read; a muted one keeps quiet
  if not B.muted and not (Here and Visible) then
  begin
    Waiting := B.mentions;
    // everything in a private conversation is for the member
    if B.kind = 'query' then Waiting := B.unread;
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
end;

// A network's state: green while connected, amber while it is being tried.
function Dot(N: TNetwork): TEl;
begin
  Result := El('span', 'dot ' + StateDot(N));
  Result.title := StateWords(N);
  Result.setAttribute('role', 'img');
  Result.setAttribute('aria-label', StateWords(N));
end;

// What can be added: a channel on each network, and a network.
function AddItems: TJSArray;
var
  Items: TJSArray;
  N: TNetwork;

  procedure Join(N: TNetwork);
  begin
    Items.push(Item(T('Join a channel on %s', N.name), procedure begin JoinForm(N); end, 'plus'));
  end;

begin
  Items := TJSArray.new;
  for N in Data.networks do Join(N);
  if Length(Data.networks) < Data.nets_max then
    Items.push(Item(T('Add a network'), procedure begin NetworkForm(nil); end, 'plus'));
  Result := Items;
end;

function Head(Waiting: NativeInt): TEl;
var
  Badge, Add: TEl;
begin
  Result := TEl(GroupHead(T('My IRC'), GROUP));
  if Length(Data.networks) = 1 then Result.appendChild(Dot(Data.networks[0]));
  if GroupFolded(GROUP) and (Waiting > 0) then
  begin
    Badge := El('span', 'badge mention', Number(Waiting));
    Badge.title := T('Mentions and private messages');
    Result.appendChild(Badge);
  end;
  if AddItems.length = 0 then Exit;
  Add := IconBtn('plus', T('Join a channel or add a network'), 'small');
  Hear(Add, 'click', procedure(E: TJSEvent) begin PopMenu(Add, AddItems); end);
  Result.appendChild(Add);
end;

function DrawGroup(Nav: TEl; const Words: string): NativeInt;
var
  Rows: TJSDocumentFragment;
  N: TNetwork;
  B: TBuffer;
  Line: TEl;
  Here, Named, Folded: boolean;
begin
  Result := 0;
  if Data = nil then Exit;
  Folded := GroupFolded(GROUP);
  Rows := document.createDocumentFragment;
  for N in Data.networks do
  begin
    Named := Length(Data.networks) = 1;
    for B in N.buffers do
    begin
      Here := (Cur <> nil) and (Cur.id = B.id);
      if not B.muted and not (Here and Visible) then
        if B.kind = 'query' then Result := Result + B.unread else Result := Result + B.mentions;
      // folded, only the window shown is listed; words typed look in all of them
      if Words <> '' then
      begin
        if not TJSString(TJSString(B.name).toLowerCase).includes(Words) then Continue;
      end
      else if Folded and not Here then Continue;
      if not Named then
      begin
        Line := El('div', 'ircnet');
        Line.append(El('bdi', '', N.name), Dot(N));
        Rows.appendChild(Line);
        Named := True;
      end;
      Rows.appendChild(WindowRow(B, N));
    end;
  end;
  Nav.appendChild(Head(Result));
  Nav.appendChild(Rows);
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
