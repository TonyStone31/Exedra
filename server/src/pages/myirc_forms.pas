unit myirc_forms;

{ The forms and the help of My IRC: a network, a channel to join, the first
  steps on a network, and the commands. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// N is nil for a new network.
procedure NetworkForm(N: TNetwork);
procedure JoinForm(N: TNetwork);
// Who is banned or quieted in a channel, and for its operators a way to lift it.
procedure ShowBans(B: TBuffer);
procedure ShowCommands;
// What a page with no network yet shows.
function NoNetworks: TEl;
// How to log in, register and recover an account.
function FirstSteps(N: TNetwork): TEl;

implementation

uses myirc_main, myirc_compose;

type
  TCheck = reference to procedure;
  TOpened = record
    Box: TEl;       // the dialog
    Form: TEl;
    Wrong: TEl;     // where a refusal is said: a toast would be under the dialog
  end;

// A dialog with a form in it.  Done sends it; the dialog stays open when that raises.
function OpenDialog(const Title, Send: string; Fields: array of TEl; Done: TCheck): TOpened;
var
  Box, Form, Wrong, Tools, Yes, Head: TEl;
  Field: TEl;
begin
  Box := El('dialog', 'ircdialog');
  Form := El('form');
  Form.setAttribute('novalidate', '');
  Wrong := El('p', 'ircwrong');
  Wrong.setAttribute('role', 'alert');
  Wrong.hidden := True;
  Head := El('h2', '', Title);
  Head.id := 'ircdialog-title';
  Box.setAttribute('aria-labelledby', Head.id);
  Form.appendChild(Head);
  for Field in Fields do Form.appendChild(Field);
  Tools := El('div', 'dialogtools');
  if Send <> '' then
  begin
    Yes := El('button', 'primary', Send);
    Yes.kind := 'submit';
    Tools.append(Yes, Button('', T('Cancel'), procedure begin Box.close; end));
  end
  else Tools.appendChild(Button('', T('Close'), procedure begin Box.close; end));
  Form.append(Wrong, Tools);
  Box.appendChild(Form);
  Hear(Form, 'submit', procedure(E: TJSEvent)
    begin
      E.preventDefault;
      if Done <> nil then Done();
    end);
  Hear(Box, 'close', procedure(E: TJSEvent) begin Box.remove; end);
  document.body.appendChild(Box);
  Box.showModal;
  Result.Box := Box;
  Result.Form := Form;
  Result.Wrong := Wrong;
end;

procedure Say(const D: TOpened; const Words: string);
begin
  D.Wrong.textContent := Words;
  D.Wrong.hidden := Words = '';
end;

function Why(Err: JSValue): string;
begin
  Result := Txt(TJSObject(Err)['message']);
end;

function Input(const Value, Hint: string; Most: NativeInt = 60): TEl;
begin
  Result := El('input');
  Result.kind := 'text';
  Result.value := Value;
  Result.setAttribute('placeholder', Hint);
  Result.setAttribute('maxlength', Txt(Most));
  Result.setAttribute('autocomplete', 'off');
  Result.setAttribute('autocapitalize', 'off');
  Result.setAttribute('spellcheck', 'false');
end;

function Field(const Caption: string; Control: TEl; const Note: string = ''): TEl;
begin
  Result := El('label');
  Result.append(El('span', 'caption', Caption), Control);
  if Note <> '' then Result.appendChild(El('small', '', Note));
end;

// The member's name here, as far as IRC takes it for a nick.
function OwnNick: string;
var
  Me: TEl;
begin
  Me := Find('#account .me');
  Result := '';
  if Me = nil then Exit;
  Me := TEl(Me.querySelector('span:last-child'));
  if Me = nil then Exit;
  Result := TJSString(Me.textContent).replace(TJSRegexp.new('[^A-Za-z0-9_\-\[\]\\`^{}|]', 'g'), '');
  Result := TJSString(TJSString(Result).replace(TJSRegexp.new('^[0-9\-]+'), '')).slice(0, 16);
end;

// ------------------------------------------------------------- a network

procedure NetworkForm(N: TNetwork);
var
  D: TOpened;
  Choice, Name, Host, Port, Nick, Alt, Real, Own: TEl;
  I, Picked: NativeInt;
  Sending: boolean;
  Title, Send: string;
  Old: TNetwork;

  procedure AddChoice(const Value, Words: string);
  var
    One: TEl;
  begin
    One := El('option', '', Words);
    One.value := Value;
    Choice.appendChild(One);
  end;

  procedure ShowOwn;
  begin
    Own.hidden := Choice.value <> 'own';
  end;

  procedure Submit; async;
  var
    Fields: TJSObject;
    S: TServer;
    Got: TJSObject;
    New_: TNetwork;
    B: TBuffer;
  begin
    if Sending then Exit;
    Say(D, '');
    Fields := new(['id', 0, 'nick', TJSString(Nick.value).trim, 'alt', TJSString(Alt.value).trim, 'realname', TJSString(Real.value).trim]);
    if Old <> nil then Fields['id'] := Old.id;
    if Choice.value = 'own' then
    begin
      Fields['host'] := TJSString(Host.value).trim;
      Fields['port'] := TJSString(Port.value).trim;
      Fields['name'] := TJSString(Name.value).trim;
      if Txt(Fields['name']) = '' then Fields['name'] := Fields['host'];
    end
    else if Choice.value = 'same' then
    begin
      Fields['name'] := Old.name;
      Fields['host'] := Old.host;
      Fields['port'] := Old.port;
    end
    else
    begin
      S := Data.servers[NativeInt(ParseJson(Choice.value))];
      Fields['name'] := S.name;
      Fields['host'] := S.host;
      Fields['port'] := S.port;
    end;
    if Txt(Fields['host']) = '' then
    begin
      Say(D, T('Type the address of the server.'));
      Exit;
    end;
    if Txt(Fields['nick']) = '' then
    begin
      Say(D, T('Type the nick you want.'));
      Exit;
    end;
    Sending := True;
    try
      Got := TJSObject(await(JSValue, Ask('/api/myirc/network', Fields)));
      D.Box.close;
      await(JSValue, LoadList);
      if Old = nil then
        for New_ in Data.networks do
          if New_.id = NativeInt(Got['id']) then
          begin
            B := ServerOf(New_);
            if B <> nil then OpenWindow(B.id);
          end;
    except
      if D.Box.isConnected then Say(D, Why(JSExceptValue)) else Failed(JSExceptValue);
    end;
    Sending := False;
  end;

begin
  Old := N;
  Sending := False;
  Choice := El('select');
  Picked := -1;
  for I := 0 to Length(Data.servers) - 1 do
  begin
    AddChoice(Txt(I), Data.servers[I].name + ' (' + Data.servers[I].host + ')');
    if (N <> nil) and (Data.servers[I].host = N.host) and (Data.servers[I].port = N.port) then Picked := I;
  end;
  // one typed in before, or taken off the site's list since
  if (N <> nil) and (Picked < 0) and not Data.any_server then AddChoice('same', N.name + ' (' + N.host + ')');
  if Data.any_server then AddChoice('own', T('Another server...'));
  if TJSObject(JSValue(Choice.children))['length'] = 0 then
  begin
    Toast(T('The people running this site have not listed any IRC network yet.'), True);
    Exit;
  end;
  if Picked >= 0 then Choice.value := Txt(Picked)
  else if N <> nil then
    if Data.any_server then Choice.value := 'own' else Choice.value := 'same';

  Name := Input('', T('such as My network'));
  Host := Input('', 'irc.example.org', 200);
  Port := Input('6697', '6697', 5);
  Port.setAttribute('inputmode', 'numeric');
  Nick := Input(OwnNick, '');
  Alt := Input('', T('none'));
  Real := Input('', T('none'));
  if N <> nil then
  begin
    Name.value := N.name;
    Host.value := N.host;
    Port.value := Txt(N.port);
    Nick.value := N.nick;
    Alt.value := N.alt;
    Real.value := N.realname;
  end;
  Own := El('div', 'ownserver');
  Own.append(Field(T('Its address'), Host), Field(T('Port'), Port, T('The connection is always encrypted (TLS), usually on port 6697.')), Field(T('What to call it'), Name));
  ShowOwn;
  Hear(Choice, 'change', procedure(E: TJSEvent) begin ShowOwn; end);
  if N = nil then
  begin
    Title := T('Add a network');
    Send := T('Connect');
  end
  else
  begin
    Title := T('Change %s', N.name);
    Send := T('Save');
  end;
  D := OpenDialog(Title, Send, [
    Field(T('Network'), Choice), Own,
    Field(T('Nick'), Nick, T('The name others see.')),
    Field(T('Fallback nick'), Alt, T('Used while your first nick is taken. Leave it empty to wait until your first nick is free.')),
    Field(T('Real name'), Real, T('Optional. Everyone on the network can see it.')),
    El('p', 'dialognote', T('Your IRC password is not asked for and not stored. You log in by writing to NickServ; the server window shows how. Once logged in, you can have the site do it from then on, with a certificate.'))],
    procedure begin Submit; end);
end;

// ------------------------------------------------------------- a channel

procedure JoinForm(N: TNetwork);
var
  D: TOpened;
  Name, Key: TEl;
  Sending: boolean;

  procedure Submit; async;
  var
    Words: string;
    B: TBuffer;
    Got: TJSObject;
  begin
    Words := TJSString(Name.value).trim;
    if Sending then Exit;
    if (Words = '') or TJSRegexp.new('[\s,]').test(Words) then
    begin
      Say(D, T('A channel''s name is one word, such as #pascal.'));
      Exit;
    end;
    if Pos(Words[1], '#&+!') = 0 then Words := '#' + Words;
    for B in N.buffers do
      if (B.kind = 'channel') and B.joined and SameName(B.name, Words) then
      begin
        D.Box.close;
        OpenWindow(B.id);
        Exit;
      end;
    Sending := True;
    try
      Words := '/join ' + Words;
      if TJSString(Key.value).trim <> '' then Words := Words + ' ' + TJSString(Key.value).trim;
      Got := TJSObject(await(JSValue, Ask('/api/myirc/say', new(['buffer', ServerOf(N).id, 'text', Words]))));
      D.Box.close;
      if Truthy(Got['open']) then OpenWhenListed(NativeInt(Got['open'])) else LoadListSoon;
    except
      if D.Box.isConnected then Say(D, Why(JSExceptValue));
    end;
    Sending := False;
  end;

begin
  if ServerOf(N) = nil then Exit;
  Sending := False;
  Name := Input('#', '#pascal', 200);
  Key := Input('', T('none'));
  D := OpenDialog(T('Join a channel on %s', N.name), T('Join'), [Field(T('Channel'), Name),
    Field(T('Key'), Key, T('Only for a channel that asks for one.'))], procedure begin Submit; end);
  Name.focus;
  TJSHTMLInputElement(TJSObject(Name)).setSelectionRange(1, 1);
end;

// ---------------------------------------------------------------- bans

type
  TMask = class external name 'Object'(TJSObject)
    mask: string;
    by: string;
    at: string;
  end;
  TMasks = class external name 'Object'(TJSObject)
    state: string;
    problem: string;
    runs: boolean; external name 'operator';
    quiets: boolean;
    items: array of TMask;
  end;

procedure ShowBans(B: TBuffer);
var
  D: TOpened;
  Which, Note, List: TEl;
  Round: NativeInt;

  function Kind: string;
  begin
    Result := Which.value;
  end;

  procedure Load(const Remove: string); async; forward;

  procedure Put(Got: TMasks);
  var
    M: TMask;
    Row, Words: TEl;
    Said: string;

    procedure AddButton(const Mask: string);
    begin
      Row.appendChild(Button('', T('Remove'), procedure begin Load(Mask); end));
      Row.lastElementChild.setAttribute('aria-label', T('Remove %s', Mask));
    end;

  begin
    TEl(Which.parentElement).hidden := not Got.quiets;
    List.textContent := '';
    for M in Got.items do
    begin
      Row := El('li');
      Words := El('div');
      Words.appendChild(El('b', '', M.mask));
      Said := '';
      if M.by <> '' then Said := T('by %s', M.by);
      if M.at <> '' then Said := string(TJSString(Said + ' ' + TJSDate.new(M.at).toLocaleDateString).trim);
      if Said <> '' then Words.appendChild(El('small', '', Said));
      Row.appendChild(Words);
      if Got.runs then AddButton(M.mask);
      List.appendChild(Row);
    end;
    if (Length(Got.items) = 0) and (Got.problem = '') then Note.textContent := T('Nobody is on this list.')
    else if not Got.runs then Note.textContent := T('Only the channel''s operators can remove a line.')
    else Note.textContent := T('Each line is an address. * stands for anything.');
    Say(D, Got.problem);
  end;

  procedure Load(const Remove: string); async;
  var
    Mine: NativeInt;
    Got: TMasks;
    Asked: TJSObject;
    Node: TJSNode;
    I: NativeInt;
  begin
    Inc(Round);
    Mine := Round;
    Say(D, '');
    Note.textContent := T('Asking the network…');
    if Remove = '' then List.textContent := '';
    for I := 0 to List.querySelectorAll('button').length - 1 do
    begin
      Node := List.querySelectorAll('button').item(I);
      TEl(Node).disabled := True;
    end;
    try
      Asked := new(['buffer', B.id, 'list', Kind]);
      if Remove <> '' then Asked['remove'] := Remove;
      await(JSValue, Ask('/api/myirc/masks', Asked));
      repeat
        await(JSValue, TJSPromise.new(procedure(Done, Fail: TJSPromiseResolver) begin window.setTimeout(TJSTimerCallBack(Done), 400); end));
        if (Mine <> Round) or not D.Box.isConnected then Exit;
        Got := TMasks(await(JSValue, Get('/api/myirc/masks?buffer=' + Txt(B.id) + '&list=' + Kind)));
      until Got.state <> 'waiting';
      if (Mine <> Round) or not D.Box.isConnected then Exit;
      if Got.state = 'none' then Got.problem := T('This network is not connected.');
      Put(Got);
    except
      if (Mine = Round) and D.Box.isConnected then
      begin
        Note.textContent := '';
        List.textContent := '';
        Say(D, Why(JSExceptValue));
      end;
    end;
  end;

  function Choice(const Value, Words: string): TEl;
  begin
    Result := El('option', '', Words);
    Result.value := Value;
  end;

begin
  Round := 0;
  Which := El('select');
  Which.append(Choice('bans', T('Banned: cannot join')), Choice('quiets', T('Quiet: can read but not talk')));
  Note := El('small');
  Note.setAttribute('role', 'status');
  List := El('ul', 'ircbans');
  D := OpenDialog(T('Banned people in %s', B.name), '', [Field(T('List'), Which), Note, List], nil);
  TEl(Which.parentElement).hidden := True;
  Hear(Which, 'change', procedure(E: TJSEvent) begin Load(''); end);
  Load('');
end;

// ---------------------------------------------------------------- help

function Step(const Title, Words: string; const Lines: array of string; const After: string = ''): TEl;
var
  Line: string;
begin
  Result := El('li');
  Result.append(El('b', '', Title), document.createTextNode(' ' + Words));
  for Line in Lines do Result.appendChild(El('code', '', Line));
  if After <> '' then Result.appendChild(El('span', '', After));
end;

function FirstSteps(N: TNetwork): TEl;
var
  Key: string;
  List: TEl;
begin
  Key := 'steps-' + Txt(N.id);
  Result := El('details', 'ircsteps');
  Result.open := Stored(Key) = '';
  Result.appendChild(El('summary', '', T('First steps: your account on %s', N.name)));
  Result.appendChild(El('p', '', T('You are not logged in to an account there. Many channels let you in without one. To use one, type these in the box below, with your own account, password and address filled in:')));
  List := El('ul');
  List.append(
    Step(T('Log in.'), T('Your password is not stored here:'), ['/msg NickServ IDENTIFY account password']),
    Step(T('Register.'), T('With the nick you use now:'), ['/msg NickServ REGISTER password email'], T('The network mails you what to do next.')),
    Step(T('Reset a lost password.'), T('The network mails you a way to set a new one:'), ['/msg NickServ SENDPASS account'],
      T('This works on Libera.Chat; other networks may name it differently: /msg NickServ HELP lists what yours has.')));
  Result.append(List, El('p', '', T('Once you are logged in, a line over the message box offers to stay logged in without a password. The menu of this window has it too.')));
  Hear(Result, 'toggle', procedure(E: TJSEvent)
    begin
      if Result.open then Store(Key, '') else Store(Key, 'closed');
    end);
end;

function NoNetworks: TEl;
begin
  Result := El('div', 'ircempty');
  Result.append(El('h1', '', T('My IRC')),
    El('p', '', T('Your own IRC client on this site. It stays connected while you are away and keeps what was said, and only you see it.')),
    El('p', '', T('Your IRC password is not stored. The server window shows how to log in.')));
  if Length(Data.servers) + Ord(Data.any_server) = 0 then
    Result.appendChild(El('p', 'dim', T('The people running this site have not listed any IRC network yet.')))
  else if Data.nets_max > 0 then
    Result.appendChild(Button('primary', T('Add a network'), procedure begin NetworkForm(nil); end));
end;

procedure ShowCommands;
var
  List: TEl;

  procedure Add(const Command, Words: string);
  begin
    List.append(El('dt', '', Command), El('dd', '', Words));
  end;

begin
  List := El('dl', 'irccommands');
  Add('/join #channel [key]', T('join a channel'));
  Add('/part [reason]', T('leave this channel'));
  Add('/msg nick words', T('send a private message'));
  Add('/query nick', T('open a private conversation'));
  Add('/me words', T('say what you do'));
  Add('/notice nick words', T('send a notice'));
  Add('/nick name', T('change your nick'));
  Add('/whois nick', T('ask who someone is'));
  Add('/away [words], /back', T('say that you are away, or back'));
  Add('/names, /list [pattern]', T('who is here, or which channels there are'));
  Add('/ignore [nick], /unignore nick', T('stop seeing what someone says, or see it again'));
  Add('/topic words', T('change the topic'));
  Add('/op, /deop, /voice, /devoice nick', T('give someone a rank, or take it away'));
  Add('/kick nick [reason], /kickban nick [reason]', T('remove someone, or remove and ban them'));
  Add('/ban, /unban nick or mask, /bans', T('ban someone, lift a ban, or list the bans'));
  Add('/quiet, /unquiet nick', T('let someone read but not talk, if the network supports it'));
  Add('/invite nick [#channel], /mode +m', T('invite someone, or change how the channel works'));
  Add('/ns words, /cs words', T('write to NickServ or ChanServ'));
  Add('/quote line', T('send a raw line to the server'));
  Add('/close', T('close this window'));
  Add('//words', T('say something that starts with a slash'));
  OpenDialog(T('Commands'), '', [List], nil);
end;

end.
