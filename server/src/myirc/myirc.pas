unit MyIrc;

{ My IRC: a member's own IRC client on the site, always connected, seen by
  that member alone.  This unit has the tables, the settings and what the
  page asks; MyIrcLinks keeps the connections.  docs/API.md lists the
  requests. }

{$mode objfpc}{$H+}

interface

implementation

uses
  Classes, SysUtils, Variants, Math, fpjson, httpdefs, httproute,
  ChatMessages, SiteDb, SiteSql, SiteUsers, SiteRoles, SiteAdmin, SiteParts, SiteBackup, SiteGuard, SiteFetch, SiteNotices, SiteWords, WebPages, MyIrcWords, MyIrcLinks, MyIrcCerts;

type
  { What the member asked cannot be done; Code is the answer's }
  ERefused = class(Exception)
    Code: integer;
  end;

  TBuffer = record
    Id, NetworkId: integer;
    Kind, Name: string;
    NoReactions: boolean;
  end;

const
  Reactions: array[0..4, 0..1] of string = (('liked', 'liked'), ('loved', 'loved'), ('laughed', 'laughed at'), ('cheered', 'cheered'),
    ('notamused', 'was not amused at'));
  MostLines = 10;          // lines sent in one go
  LongestText = 8000;
  MostAhead = 300;         // lines waiting for their turn; more would be said far too late
  MostTalks = 200;         // conversations of one network

procedure Refuse(Code: integer; const Words: string);
var
  E: ERefused;
begin
  E := ERefused.Create(Say(Words));
  E.Code := Code;
  raise E;
end;

{ A list setting: Name host port; Name host port }
function Servers: TJSONArray;
var
  One: string;
  W: TStringArray;
begin
  Result := TJSONArray.Create;
  for One in Setting('irc_servers', 'Libera.Chat irc.libera.chat 6697').Split([';', #10]) do
  begin
    W := Trim(One).Split([' '], TStringSplitOptions.ExcludeEmpty);
    if (Length(W) >= 3) and ValidHost(W[High(W) - 1]) and (StrToIntDef(W[High(W)], 0) > 0) then
      Result.Add(TJSONObject.Create(['name', string.Join(' ', W, 0, Length(W) - 2), 'host', LowerCase(W[High(W) - 1]), 'port', StrToInt(W[High(W)])]));
  end;
end;

{ -------------------------------------------------------------- what is theirs }

procedure NeedNetwork(const Me: TMember; Id: integer);
begin
  if IntValue('SELECT COUNT(*) FROM irc_networks WHERE id = :i AND user_id = :u', [Id, Me.Id]) = 0 then
    Refuse(404, 'There is no such network of yours.');
end;

function NeedBuffer(const Me: TMember; Id: integer): TBuffer;
begin
  Result := Default(TBuffer);
  with Query('SELECT b.id, b.network_id, b.kind, b.name, b.no_reactions FROM irc_buffers b JOIN irc_networks n ON n.id = b.network_id' +
    ' WHERE b.id = :i AND n.user_id = :u', [Id, Me.Id]) do
  try
    if not EOF then
    begin
      Result.Id := Fields[0].AsInteger;
      Result.NetworkId := Fields[1].AsInteger;
      Result.Kind := Fields[2].AsString;
      Result.Name := Fields[3].AsString;
      Result.NoReactions := Fields[4].AsInteger = 1;
    end;
  finally
    Free;
  end;
  if Result.Id = 0 then
    Refuse(404, 'There is no such window of yours.');
end;

procedure DropBuffer(Id: integer);
begin
  Exec('DELETE FROM irc_lines WHERE buffer_id = :b', [Id]);
  Exec('DELETE FROM irc_buffers WHERE id = :b', [Id]);
end;

procedure DropNetwork(Id: integer);
begin
  Exec('DELETE FROM irc_lines WHERE buffer_id IN (SELECT id FROM irc_buffers WHERE network_id = :n)', [Id]);
  Exec('DELETE FROM irc_buffers WHERE network_id = :n', [Id]);
  Exec('DELETE FROM irc_ignores WHERE network_id = :n', [Id]);
  Exec('DELETE FROM irc_logins WHERE network_id = :n', [Id]);
  Exec('DELETE FROM irc_networks WHERE id = :n', [Id]);
end;

{ ------------------------------------------------------------------ the list }

function NetworksJson(const Me: TMember): TJSONArray;
var
  Ids: array of integer;
  Net, B: TJSONObject;
  Buffers: TJSONArray;
  State, Words, Nick, Account, Problem: string;
  I, J: integer;
  Joined: boolean;
begin
  Result := TJSONArray.Create;
  Ids := nil;
  with Query('SELECT id, name, host, port, nick, alt, realname, active FROM irc_networks WHERE user_id = :u ORDER BY id', [Me.Id]) do
  try
    while not EOF do
    begin
      Ids := Concat(Ids, [Fields[0].AsInteger]);
      Result.Add(TJSONObject.Create(['id', Fields[0].AsInteger, 'name', Fields[1].AsString, 'host', Fields[2].AsString, 'port', Fields[3].AsInteger,
        'nick', Fields[4].AsString, 'alt', Fields[5].AsString, 'realname', Fields[6].AsString, 'active', Fields[7].AsInteger = 1]));
      Next;
    end;
  finally
    Free;
  end;
  for I := 0 to High(Ids) do
  begin
    Net := Result.Objects[I];
    LinkState(Ids[I], State, Words, Nick, Account);
    if (State = 'off') and Net.Booleans['active'] then
    begin
      State := 'queued';
      Words := 'Waiting for a turn to connect';
    end;
    Net.Add('state', State);
    Net.Add('status', Words);
    Net.Add('me', Nick);
    Net.Add('account', Account);
    Net.Add('certificate', HasCertificate(Ids[I]));
    Buffers := TJSONArray.Create;
    Net.Add('buffers', Buffers);
    with Query('SELECT id, kind, name, topic, unread, mentions, muted, no_reactions, last_id, read_id FROM irc_buffers WHERE network_id = :n' +
      ' ORDER BY CASE kind WHEN ''server'' THEN 0 WHEN ''channel'' THEN 1 ELSE 2 END, fold', [Ids[I]]) do
    try
      while not EOF do
      begin
        Buffers.Add(TJSONObject.Create(['id', Fields[0].AsInteger, 'kind', Fields[1].AsString, 'name', Fields[2].AsString, 'topic', Fields[3].AsString,
          'unread', Fields[4].AsInteger, 'mentions', Fields[5].AsInteger, 'muted', Fields[6].AsInteger = 1, 'reactions', Fields[7].AsInteger = 0,
          'last', Fields[8].AsInteger, 'read', Fields[9].AsInteger]));
        Next;
      end;
    finally
      Free;
    end;
    for J := 0 to Buffers.Count - 1 do
    begin
      B := Buffers.Objects[J];
      Problem := '';
      if B.Strings['kind'] = 'channel' then
        Joined := ChannelState(Ids[I], B.Strings['name'], Problem)
      else
        Joined := State = 'on';
      B.Add('joined', Joined);
      B.Add('problem', Problem);
    end;
  end;
end;

procedure Answer(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Data: TJSONObject;
  List: TJSONArray;
  I: integer;
begin
  Data := TJSONObject.Create(['nets_max', SettingInt('irc_networks_each', 3), 'any_server', Setting('irc_any_server', '0') = '1']);
  Data.Add('servers', Servers);
  List := TJSONArray.Create;
  for I := 0 to High(Reactions) do
    List.Add(TJSONObject.Create(['id', Reactions[I, 0], 'words', Reactions[I, 1]]));
  Data.Add('reactions', List);
  Data.Add('networks', NetworksJson(Me));
  // the member is still about: the connection is kept
  Exec('UPDATE irc_networks SET seen = :t WHERE user_id = :u AND seen < :b', [UnixNow, Me.Id, UnixNow - 3600]);
  SendJSON(AResponse, Data);
end;

{ --------------------------------------------------------------- the networks }

function Ok: TJSONObject;
begin
  Result := TJSONObject.Create(['ok', True]);
end;

procedure SaveNetwork(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Id, Port, I: integer;
  Name, Host, Nick, Alt, RealName: string;
  List: TJSONArray;
  Known, Same: boolean;
begin
  with ARequest.ContentFields do
  begin
    Id := StrToIntDef(Values['id'], 0);
    Name := Trim(Values['name']);
    Host := LowerCase(Trim(Values['host']));
    Port := StrToIntDef(Values['port'], 0);
    Nick := Trim(Values['nick']);
    Alt := Trim(Values['alt']);
    RealName := Trim(OneLine(Values['realname']));
  end;
  Same := False;
  if Id > 0 then
  begin
    NeedNetwork(Me, Id);
    Same := IntValue('SELECT COUNT(*) FROM irc_networks WHERE id = :i AND host = :h AND port = :p', [Id, Host, Port]) > 0;
  end;
  if not ValidHost(Host) or (Port < 1) or (Port > 65535) then
    Refuse(400, 'Type the address of the IRC server and its port.');
  if not ValidNick(Nick) then
    Refuse(400, 'A nick is up to 30 letters, digits and _-[]{}|^, and does not start with a digit.');
  if (Alt <> '') and not ValidNick(Alt) then
    Refuse(400, 'An IRC network would not accept that fallback nick.');
  if (Name <> OneLine(Name)) or (Length(Name) > 40) then
    Refuse(400, 'A name for the network is 40 characters at most.');
  if Name = '' then
    Name := Host;
  if Length(RealName) > 100 then
    Refuse(400, 'The real name is 100 characters at most.');
  if RealName = '' then
    RealName := Nick;
  Known := False;
  List := Servers;
  try
    for I := 0 to List.Count - 1 do
      Known := Known or ((List.Objects[I].Strings['host'] = Host) and (List.Objects[I].Integers['port'] = Port));
  finally
    List.Free;
  end;
  // one the site took off its list stays as it is
  if not Known and not Same then
  begin
    if Setting('irc_any_server', '0') <> '1' then
      Refuse(400, 'This site only connects to the servers on its list.');
    if not Config.ReadBool('myirc', 'allow_local', False) and not ResolvesPublic('https://' + Host + '/') then
      Refuse(400, 'That server was not found on the internet.');
  end;
  if Id = 0 then
  begin
    if IntValue('SELECT COUNT(*) FROM irc_networks WHERE user_id = :u', [Me.Id]) >= SettingInt('irc_networks_each', 3) then
      Refuse(400, 'You have reached the limit of networks for one member.');
    Exec('INSERT INTO irc_networks (user_id, name, host, port, nick, alt, realname, active, seen) VALUES (:u, :n, :h, :p, :k, :a, :r, 1, :s)',
      [Me.Id, Name, Host, Port, Nick, Alt, RealName, UnixNow]);
    Id := LastId;
    BufferFor(Id, 'server', Name);
  end
  else
  begin
    Exec('UPDATE irc_networks SET name = :n, host = :h, port = :p, nick = :k, alt = :a, realname = :r, seen = :s WHERE id = :i',
      [Name, Host, Port, Nick, Alt, RealName, UnixNow, Id]);
    Exec('UPDATE irc_buffers SET name = :n, fold = :f WHERE network_id = :i AND kind = ''server''', [Name, FoldName(Name), Id]);
    // the certificate is known to the old server only
    if not Same then
      DropCertificate(Id);
    EndLink(Id, 'Changing servers');
  end;
  SyncLinks;
  RingList(Me.Id);
  SendJSON(AResponse, TJSONObject.Create(['id', Id]));
end;

procedure SetActive(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Id: integer;
  On: boolean;
begin
  Id := StrToIntDef(ARequest.ContentFields.Values['id'], 0);
  On := ARequest.ContentFields.Values['on'] = '1';
  NeedNetwork(Me, Id);
  Exec('UPDATE irc_networks SET active = :a, seen = :s WHERE id = :i', [Ord(On), UnixNow, Id]);
  // asked to connect: now, not when its wait is over
  if not LinkReady(Id) or not On then
    EndLink(Id);
  SyncLinks;
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

procedure DeleteNetwork(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Id: integer;
begin
  Id := StrToIntDef(ARequest.ContentFields.Values['id'], 0);
  NeedNetwork(Me, Id);
  DropNetwork(Id);
  EndLink(Id);
  SyncLinks;
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

{ ------------------------------------------------------------------ the lines }

procedure Lines(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
  Before, After, Limit, I: integer;
  Rows, List: TJSONArray;
  More: boolean;
  Where, Order: string;
begin
  with ARequest.QueryFields do
  begin
    B := NeedBuffer(Me, StrToIntDef(Values['buffer'], 0));
    Before := StrToIntDef(Values['before'], 0);
    After := StrToIntDef(Values['after'], -1);
    Limit := EnsureRange(StrToIntDef(Values['limit'], 100), 1, 200);
  end;
  Where := ' AND id > :x';
  Order := ' ORDER BY id DESC';
  I := 0;
  if After >= 0 then
  begin
    Order := ' ORDER BY id';
    I := After;
  end
  else if Before > 0 then
  begin
    Where := ' AND id < :x';
    I := Before;
  end;
  Rows := TJSONArray.Create;
  with Query('SELECT id, at_unix, kind, nick, body, self, mention FROM irc_lines WHERE buffer_id = :b' + Where + Order + ' LIMIT :n', [B.Id, I, Limit + 1]) do
  try
    while not EOF do
    begin
      Rows.Add(LineJson(Fields[0].AsInteger, Fields[1].AsLargeInt, Fields[2].AsString, Fields[3].AsString, Fields[4].AsString, Fields[5].AsInteger = 1,
        Fields[6].AsInteger = 1));
      Next;
    end;
  finally
    Free;
  end;
  More := Rows.Count > Limit;
  if More then
    Rows.Delete(Limit);
  if After < 0 then
  begin
    List := TJSONArray.Create;
    while Rows.Count > 0 do
      List.Add(Rows.Extract(Rows.Count - 1));
    Rows.Free;
    Rows := List;
  end;
  SendJSON(AResponse, TJSONObject.Create(['lines', Rows, 'more', More]));
end;

{ GET search?buffer=&q=&before=  what was said in one window with the words
  in it, or by a nick with them: the newest first, fifty at a time }
procedure Search(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
const
  AtOnce = 50;
var
  B: TBuffer;
  Before, I: integer;
  Words: string;
  Rows: TJSONArray;
  More: boolean;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.QueryFields.Values['buffer'], 0));
  Words := CutText(Trim(ARequest.QueryFields.Values['q']), 200);
  if Length(Words) < 2 then
    Refuse(400, 'Type two letters or more.');
  Before := StrToIntDef(ARequest.QueryFields.Values['before'], 0);
  if Before < 1 then
    Before := MaxInt;
  // % and _ are looked for as they are
  for I := 1 to 3 do
    Words := StringReplace(Words, '!%_'[I], '!' + '!%_'[I], [rfReplaceAll]);
  Words := '%' + Words + '%';
  Rows := TJSONArray.Create;
  with Query('SELECT id, at_unix, kind, nick, body, self, mention FROM irc_lines WHERE buffer_id = :b AND id < :x' +
    ' AND kind IN (''msg'', ''action'', ''notice'') AND (body LIKE :w ESCAPE ''!'' OR nick LIKE :v ESCAPE ''!'') ORDER BY id DESC LIMIT :n',
    [B.Id, Before, Words, Words, AtOnce + 1]) do
  try
    while not EOF do
    begin
      Rows.Add(LineJson(Fields[0].AsInteger, Fields[1].AsLargeInt, Fields[2].AsString, Fields[3].AsString, Fields[4].AsString, Fields[5].AsInteger = 1,
        Fields[6].AsInteger = 1));
      Next;
    end;
  finally
    Free;
  end;
  More := Rows.Count > AtOnce;
  if More then
    Rows.Delete(AtOnce);
  SendJSON(AResponse, TJSONObject.Create(['lines', Rows, 'more', More]));
end;

procedure People(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.QueryFields.Values['buffer'], 0));
  SendJSON(AResponse, TJSONObject.Create(['people', PeopleIn(B.NetworkId, B.Name)]));
end;

{ Which list of a channel a request is about: bans, or quiets }
function MaskAsked(const Me: TMember; const Values: TStrings; out Mode: string): TBuffer;
begin
  Result := NeedBuffer(Me, StrToIntDef(Values.Values['buffer'], 0));
  if Result.Kind <> 'channel' then
    Refuse(400, 'Only a channel has a list of bans.');
  Mode := 'b';
  if Values.Values['list'] = 'quiets' then
    Mode := 'q';
end;

{ GET masks?buffer=&list=  the list asked for with POST, as far as it came }
procedure ShowMasks(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
  Mode: string;
begin
  B := MaskAsked(Me, ARequest.QueryFields, Mode);
  SendJSON(AResponse, MaskList(B.NetworkId, B.Name, Mode));
end;

{ POST masks  buffer, list, and in remove the masks to take off it first,
  one on each line }
procedure ReadMasks(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
const
  MostAtOnce = 60;
  InOneLine = 3;   // what every network takes
var
  B: TBuffer;
  Mode, Mask, Signs, Line: string;
  Gone: TStringArray;
  Count: integer;
begin
  B := MaskAsked(Me, ARequest.ContentFields, Mode);
  if (Mode = 'q') and not KnowsQuiet(B.NetworkId) then
    Refuse(400, 'This network has no way to quiet one person.');
  Gone := StringReplace(ARequest.ContentFields.Values['remove'], #13, '', [rfReplaceAll]).Split([#10], TStringSplitOptions.ExcludeEmpty);
  if Length(Gone) > MostAtOnce then
    Refuse(400, 'Remove 60 at most at a time.');
  for Mask in Gone do
    if (Length(Mask) > 300) or (Mask[1] = ':') or (OneLine(Mask) <> Mask) or (Pos(' ', Mask) > 0) then
      Refuse(400, 'That is not an address on the list.');
  if LinesWaiting(B.NetworkId) > MostAhead then
    Refuse(429, 'Many of your lines are still waiting to be sent: an IRC network accepts one line every two seconds. Try again in a few minutes.');
  AnswerIn(B.NetworkId, B.Id);
  Signs := '';
  Line := '';
  Count := 0;
  for Mask in Gone do
  begin
    // a line of IRC ends at 512 bytes
    if (Count = InOneLine) or ((Count > 0) and (Length(Line) + Length(Mask) > 350)) then
    begin
      SendLines(B.NetworkId, ['MODE ' + B.Name + ' -' + Signs + Line]);
      Signs := '';
      Line := '';
      Count := 0;
    end;
    Signs := Signs + Mode;
    Line := Line + ' ' + Mask;
    Inc(Count);
  end;
  if Count > 0 then
    SendLines(B.NetworkId, ['MODE ' + B.Name + ' -' + Signs + Line]);
  if not AskMasks(B.NetworkId, B.Name, Mode) then
    Refuse(409, 'This network is not connected.');
  SendJSON(AResponse, Ok);
end;

procedure MarkRead(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
  Line, Before: integer;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.ContentFields.Values['buffer'], 0));
  Line := StrToIntDef(ARequest.ContentFields.Values['line'], 0);
  Before := IntValue('SELECT unread + mentions FROM irc_buffers WHERE id = :b', [B.Id]);
  Exec('UPDATE irc_buffers SET read_id = :l WHERE id = :b AND read_id < :m', [Line, B.Id, Line]);
  Exec('UPDATE irc_buffers SET unread = (SELECT COUNT(*) FROM irc_lines l WHERE l.buffer_id = irc_buffers.id AND l.id > irc_buffers.read_id AND l.self = 0' +
    ' AND l.kind IN (''msg'', ''action'', ''notice'')), mentions = (SELECT COUNT(*) FROM irc_lines l WHERE l.buffer_id = irc_buffers.id' +
    ' AND l.id > irc_buffers.read_id AND l.self = 0 AND l.mention = 1) WHERE id = :b', [B.Id]);
  MarkNoticeKeySeen(Me.Id, 'irc-' + IntToStr(B.Id));
  // the member's other open pages take their badges off
  if IntValue('SELECT unread + mentions FROM irc_buffers WHERE id = :b', [B.Id]) <> Before then
    RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

procedure SetFlag(const Me: TMember; ARequest: TRequest; AResponse: TResponse; const Column: string; Value: boolean);
var
  B: TBuffer;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.ContentFields.Values['buffer'], 0));
  Exec('UPDATE irc_buffers SET ' + Column + ' = :v WHERE id = :b', [Ord(Value), B.Id]);
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

procedure ClearBuffer(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.ContentFields.Values['buffer'], 0));
  Exec('DELETE FROM irc_lines WHERE buffer_id = :b', [B.Id]);
  Exec('UPDATE irc_buffers SET unread = 0, mentions = 0, read_id = last_id WHERE id = :b', [B.Id]);
  MarkNoticeKeySeen(Me.Id, 'irc-' + IntToStr(B.Id));
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

{ -------------------------------------------------------------------- talking }

{ Sends words to a channel or a person, cut to the line length, and keeps
  them in the window they belong to. }
procedure Talk(const Me: TMember; NetworkId, BufferId: integer; const Kind, Target, Text: string);
var
  Piece, Verb, State, Words, Nick, Account, Said: string;
  Extra: integer;
begin
  if Trim(Text) = '' then
    Exit;
  LinkState(NetworkId, State, Words, Nick, Account);
  Verb := 'PRIVMSG';
  Extra := 0;
  if Kind = 'notice' then
    Verb := 'NOTICE';
  if Kind = 'action' then
    Extra := 9;
  for Piece in CutMessage(Text, RoomFor(NetworkId, Verb, Target) - Extra) do
  begin
    Said := Piece;
    if Kind = 'action' then
      Said := #1'ACTION ' + Piece + #1;
    if not SendLines(NetworkId, [Verb + ' ' + Target + ' :' + Said]) then
      Refuse(409, 'This network is not connected.');
    // that they are away or take no messages is said where it was written
    if (BufferId > 0) and not IsChannelName(Target) then
      AnswerIn(NetworkId, BufferId);
    if BufferId > 0 then
      KeepLine(Me.Id, BufferId, UnixNow, Kind, Nick, WithoutPassword(Target, Piece), True, False);
  end;
end;

{ A window for a person, made when it is missing }
function QueryWith(const Me: TMember; NetworkId: integer; const Nick: string): integer;
begin
  if not ValidNick(Nick) then
    Refuse(400, 'That is not a valid nick.');
  if IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''query'' AND fold <> :f', [NetworkId, FoldName(Nick)]) >= MostTalks then
    Refuse(400, 'You have too many conversations open there. Close some first.');
  Result := BufferFor(NetworkId, 'query', Nick);
  RingList(Me.Id);
end;

procedure NeedReady(NetworkId: integer);
begin
  if not LinkReady(NetworkId) then
    Refuse(409, 'This network is not connected.');
end;

{ One command; gives the window to show next, or 0 }
function Command(const Me: TMember; const B: TBuffer; const Typed: string): integer;
var
  Name, Rest, First, After, Chan, State, Words, Nick, Account: string;
  W: TStringArray;
  N: integer;

  procedure Need(Yes: boolean; const Usage: string);
  begin
    if not Yes then
      Refuse(400, Usage);
  end;

  procedure Send(const Line: string);
  begin
    AnswerIn(B.NetworkId, B.Id);
    if not SendLines(B.NetworkId, [Line]) then
      Refuse(409, 'This network is not connected.');
  end;

  { Against somebody in the channel: by the address they come from, as
    another nick is taken in a moment; a mask is used as it is typed. }
  procedure Against(const Mode: string; Kick: boolean);
  begin
    Need(ValidChannel(Chan) and (First <> ''), '/' + Name + ' nick');
    if not ValidNick(First) then
    begin
      Need(not Kick and (Pos(' ', Rest) = 0), '/' + Name + ' nick');
      Send('MODE ' + Chan + ' ' + Mode + ' ' + First);
      Exit;
    end;
    AnswerIn(B.NetworkId, B.Id);
    if not SetByHost(B.NetworkId, Chan, First, Mode, After, Kick) then
      Refuse(409, 'This network is not connected.');
  end;

  procedure Service(const Nick, Words: string);
  begin
    Need(Words <> '', 'Type what to tell ' + Nick + ' after the command.');
    Result := QueryWith(Me, B.NetworkId, Nick);
    Talk(Me, B.NetworkId, Result, 'msg', Nick, Words);
  end;

begin
  Result := 0;
  N := Pos(' ', Typed + ' ');
  Name := LowerCase(Copy(Typed, 2, N - 2));
  Rest := Trim(Copy(Typed, N + 1, MaxInt));
  W := Rest.Split([' '], TStringSplitOptions.ExcludeEmpty);
  First := '';
  After := '';
  if Length(W) > 0 then
  begin
    First := W[0];
    After := Trim(Copy(Rest, Length(First) + 1, MaxInt));
  end;
  // the channel a command is about: named first, or the one it is typed in
  Chan := B.Name;
  if ValidChannel(First) and (Name <> 'list') then
  begin
    Chan := First;
    if (Name <> 'join') and (Name <> 'j') then
    begin
      Rest := After;
      First := '';
      if Length(W) > 1 then
        First := W[1];
      After := Trim(Copy(Rest, Length(First) + 1, MaxInt));
    end;
  end;
  case Name of
    'close':
    begin
      Result := -1;
      Exit;
    end;
    'ignore', 'unignore':
    begin
      if First = '' then
      begin
        After := '';
        with Query('SELECT nick FROM irc_ignores WHERE network_id = :n ORDER BY fold', [B.NetworkId]) do
        try
          while not EOF do
          begin
            After := After + ' ' + Fields[0].AsString;
            Next;
          end;
        finally
          Free;
        end;
        if After = '' then
          After := ' ' + Say('nobody');
        KeepLine(Me.Id, B.Id, UnixNow, 'info', '', Say('You ignore:') + After, False, False);
        Exit;
      end;
      Need(ValidNick(First), 'That is not a valid nick.');
      Exec('DELETE FROM irc_ignores WHERE network_id = :n AND fold = :f', [B.NetworkId, FoldName(First)]);
      if Name = 'ignore' then
      begin
        Need(IntValue('SELECT COUNT(*) FROM irc_ignores WHERE network_id = :n', [B.NetworkId]) < 500, 'You ignore 500 people already.');
        Exec('INSERT INTO irc_ignores (network_id, nick, fold) VALUES (:n, :k, :f)', [B.NetworkId, First, FoldName(First)]);
        KeepLine(Me.Id, B.Id, UnixNow, 'info', '', Format(Say('You ignore %s now.'), [First]), False, False);
      end
      else
        KeepLine(Me.Id, B.Id, UnixNow, 'info', '', Format(Say('You no longer ignore %s.'), [First]), False, False);
      IgnoresChanged(B.NetworkId);
      Exit;
    end;
  end;
  NeedReady(B.NetworkId);
  case Name of
    'join', 'j':
    begin
      if (First <> '') and not IsChannelName(First) then
        First := '#' + First;
      Need(ValidChannel(First) and (Pos(' ', After) = 0) and (Length(After) <= 50), '/join #channel [key]');
      Need(IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND fold <> :f', [B.NetworkId, FoldName(First)]) <
        SettingInt('irc_channels_each', 50), 'You have reached the limit of channels for one member.');
      Result := BufferFor(B.NetworkId, 'channel', First);
      // the key it was joined with before, unless there is a new one
      if After = '' then
        After := VarToStr(Value('SELECT chan_key FROM irc_buffers WHERE id = :b', [Result]));
      Exec('UPDATE irc_buffers SET wanted = 1, chan_key = :k WHERE id = :b', [After, Result]);
      RingList(Me.Id);
      Send(Trim('JOIN ' + First + ' ' + After));
    end;
    'part', 'leave':
    begin
      Need(ValidChannel(Chan), '/part [#channel] [reason]');
      Exec('UPDATE irc_buffers SET wanted = 0 WHERE network_id = :n AND kind = ''channel'' AND fold = :f', [B.NetworkId, FoldName(Chan)]);
      Send('PART ' + Chan + ' :' + Rest);
    end;
    'msg', 'm':
    begin
      if ValidChannel(Chan) and (Length(W) > 0) and (W[0] = Chan) then
      begin
        Need(Rest <> '', '/msg who words');
        N := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND fold = :f', [B.NetworkId, FoldName(Chan)]);
        Talk(Me, B.NetworkId, N, 'msg', Chan, Rest);
        Result := N;
      end
      else
      begin
        Need(After <> '', '/msg who words');
        Result := QueryWith(Me, B.NetworkId, First);
        Talk(Me, B.NetworkId, Result, 'msg', First, After);
      end;
    end;
    'query', 'q':
    begin
      Need(First <> '', '/query who [words]');
      Result := QueryWith(Me, B.NetworkId, First);
      Talk(Me, B.NetworkId, Result, 'msg', First, After);
    end;
    'notice':
    begin
      if (Length(W) > 0) and ValidChannel(W[0]) then
      begin
        Need(Rest <> '', '/notice who words');
        Talk(Me, B.NetworkId, IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND fold = :f', [B.NetworkId, FoldName(Chan)]),
          'notice', Chan, Rest);
      end
      else
      begin
        Need(ValidNick(First) and (After <> ''), '/notice who words');
        Talk(Me, B.NetworkId, B.Id, 'notice', First, After);
      end;
    end;
    'me':
    begin
      Need(B.Kind <> 'server', '/me works in a channel or a private chat.');
      Need(Trim(Copy(Typed, 4, MaxInt)) <> '', '/me words');
      Talk(Me, B.NetworkId, B.Id, 'action', B.Name, Trim(Copy(Typed, 4, MaxInt)));
    end;
    'nick':
    begin
      Need(ValidNick(First), '/nick new');
      AnswerIn(B.NetworkId, B.Id);
      WantNick(B.NetworkId, First);
    end;
    'topic':
    begin
      Need(ValidChannel(Chan), '/topic [#channel] [words]');
      if Rest = '' then
        Send('TOPIC ' + Chan)
      else
        Send('TOPIC ' + Chan + ' :' + Rest);
    end;
    'whois', 'w':
    begin
      if (First = '') and (B.Kind = 'query') then
        First := B.Name;
      Need(ValidNick(First), '/whois nick');
      Send('WHOIS ' + First);
    end;
    'away', 'back':
    begin
      AnswerIn(B.NetworkId, B.Id);
      if Name = 'back' then
        Rest := '';
      SetAway(B.NetworkId, Copy(Rest, 1, 200));
    end;
    'names':
    begin
      Need(ValidChannel(Chan), '/names [#channel]');
      Send('NAMES ' + Chan);
    end;
    'list': Send(Trim('LIST ' + First));
    'kick':
    begin
      Need(ValidChannel(Chan) and ValidNick(First), '/kick nick [reason]');
      Send('KICK ' + Chan + ' ' + First + ' :' + After);
    end;
    'ban': Against('+b', False);
    'unban': Against('-b', False);
    'kickban', 'kb': Against('+b', True);
    'quiet', 'unquiet', 'quiets':
    begin
      Need(KnowsQuiet(B.NetworkId), 'This network has no way to quiet one person. /ban keeps them out, and /mode +m lets only those with a voice talk.');
      case Name of
        'quiet': Against('+q', False);
        'unquiet': Against('-q', False);
        else
          Need(ValidChannel(Chan), '/quiets [#channel]');
          Send('MODE ' + Chan + ' +q');
      end;
    end;
    'bans':
    begin
      Need(ValidChannel(Chan), '/bans [#channel]');
      Send('MODE ' + Chan + ' +b');
    end;
    'op', 'deop', 'voice', 'devoice':
    begin
      Need(ValidChannel(Chan) and ValidNick(First), '/' + Name + ' nick');
      case Name of
        'op': Send('MODE ' + Chan + ' +o ' + First);
        'deop': Send('MODE ' + Chan + ' -o ' + First);
        'voice': Send('MODE ' + Chan + ' +v ' + First);
        'devoice': Send('MODE ' + Chan + ' -v ' + First);
      end;
    end;
    'mode':
    begin
      LinkState(B.NetworkId, State, Words, Nick, Account);
      // the member's own modes: /mode mynick +i
      if (First <> '') and (FoldName(First) = FoldName(Nick)) then
        Chan := '';
      if ValidChannel(Chan) then
        Send(Trim('MODE ' + Chan + ' ' + Rest))
      else
        Send(Trim('MODE ' + Rest));
    end;
    'invite':
    begin
      // the channel may come second, as on other programs
      if ValidNick(First) and ValidChannel(After) then
        Chan := After;
      Need(ValidChannel(Chan) and ValidNick(First), '/invite nick');
      Send('INVITE ' + First + ' ' + Chan);
    end;
    'ns', 'nickserv': Service('NickServ', Trim(Copy(Typed, N + 1, MaxInt)));
    'cs', 'chanserv': Service('ChanServ', Trim(Copy(Typed, N + 1, MaxInt)));
    'quote', 'raw':
    begin
      Rest := Trim(Copy(Typed, N + 1, MaxInt));
      Need(Rest <> '', '/quote line');
      Need(Length(Rest) <= 500, 'An IRC line is 500 characters at most.');
      Need(not (Rest[1] in [':', '@']), 'Start with the command, such as /quote WHO #channel.');
      // these would fall out with what the site keeps about the connection
      case UpperCase(Copy(Rest, 1, Pos(' ', Rest + ' ') - 1)) of
        'QUIT': Refuse(400, 'Use Disconnect in the network''s menu.');
        'NICK': Refuse(400, 'Use /nick.');
        'CAP', 'USER': Refuse(400, 'The site sends that command itself, so you cannot send it.');
      end;
      KeepLine(Me.Id, B.Id, UnixNow, 'info', '', '> ' + RawWithoutPassword(Rest), True, False);
      Send(Rest);
    end;
    else
      Refuse(400, 'There is no such command here. /quote sends a line as it is.');
  end;
end;

{ Leaves a channel or closes a conversation, and takes it out of the list }
procedure CloseWindow(const Me: TMember; const B: TBuffer);
begin
  if B.Kind = 'server' then
    Refuse(400, 'Delete the network instead.');
  if B.Kind = 'channel' then
    SendLines(B.NetworkId, ['PART ' + B.Name]);
  ForgetChannel(B.NetworkId, B.Name);
  DropBuffer(B.Id);
  MarkNoticeKeySeen(Me.Id, 'irc-' + IntToStr(B.Id));
  RingList(Me.Id);
end;

procedure SayThere(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
  Text, Line: string;
  All: TStringArray;
  Open: integer;
  Data: TJSONObject;
begin
  B := NeedBuffer(Me, StrToIntDef(ARequest.ContentFields.Values['buffer'], 0));
  Text := StringReplace(ARequest.ContentFields.Values['text'], #13, '', [rfReplaceAll]);
  Text := StringReplace(Text, #0, '', [rfReplaceAll]);
  if Trim(Text) = '' then
    Refuse(400, 'Type something first.');
  if Length(Text) > LongestText then
    Refuse(400, 'That is too long for IRC.');
  All := Text.Split([#10], TStringSplitOptions.ExcludeEmpty);
  if Length(All) > MostLines then
    Refuse(400, 'You can send at most ten lines at a time. More looks like flooding to an IRC network.');
  if LinesWaiting(B.NetworkId) > MostAhead then
    Refuse(429, 'Many of your lines are still waiting to be sent: an IRC network accepts one line every two seconds. Try again in a few minutes.');
  Open := 0;
  if Text.StartsWith('/') and not Text.StartsWith('//') then
  begin
    if Length(All) > 1 then
      Refuse(400, 'One command at a time.');
    Open := Command(Me, B, TrimRight(All[0]));
    if Open < 0 then
    begin
      CloseWindow(Me, B);
      Open := 0;
    end;
  end
  else
  begin
    if B.Kind = 'server' then
      Refuse(400, 'You can only type commands in this window, such as /join #channel.');
    NeedReady(B.NetworkId);
    for Line in All do
      if Line.StartsWith('//') then
        Talk(Me, B.NetworkId, B.Id, 'msg', B.Name, Copy(Line, 2, MaxInt))
      else
        Talk(Me, B.NetworkId, B.Id, 'msg', B.Name, Line);
  end;
  Data := Ok;
  if Open > 0 then
    Data.Add('open', Open);
  SendJSON(AResponse, Data);
end;

procedure CloseThere(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
begin
  CloseWindow(Me, NeedBuffer(Me, StrToIntDef(ARequest.ContentFields.Values['buffer'], 0)));
  SendJSON(AResponse, Ok);
end;

procedure React(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  B: TBuffer;
  Line, BufferId, I: integer;
  Words, Nick, Body: string;
begin
  Line := StrToIntDef(ARequest.ContentFields.Values['line'], 0);
  Words := '';
  for I := 0 to High(Reactions) do
    if Reactions[I, 0] = ARequest.ContentFields.Values['kind'] then
      Words := Reactions[I, 1];
  BufferId := IntValue('SELECT buffer_id FROM irc_lines WHERE id = :i', [Line]);
  B := NeedBuffer(Me, BufferId);
  if Words = '' then
    Refuse(400, 'That is not one of the reactions.');
  if B.NoReactions or (B.Kind = 'server') then
    Refuse(400, 'Reactions are switched off in this window.');
  Nick := '';
  with Query('SELECT nick, body FROM irc_lines WHERE id = :i AND self = 0 AND kind IN (''msg'', ''action'')', [Line]) do
  try
    if not EOF then
    begin
      Nick := Fields[0].AsString;
      Body := Fields[1].AsString;
    end;
  finally
    Free;
  end;
  if Nick = '' then
    Refuse(400, 'You can only react to what someone else said.');
  NeedReady(B.NetworkId);
  Talk(Me, B.NetworkId, B.Id, 'action', B.Name, Words + ' what ' + Nick + ' said: "' + FirstWords(Body, 60) + '"');
  SendJSON(AResponse, Ok);
end;

{ The member is logged in there: from now on a certificate does it }
procedure KeepLogin(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Id: integer;
  State, Words, Nick, Account, Old, Fresh: string;
begin
  Id := StrToIntDef(ARequest.ContentFields.Values['id'], 0);
  NeedNetwork(Me, Id);
  NeedReady(Id);
  LinkState(Id, State, Words, Nick, Account);
  if Account = '' then
    Refuse(409, 'Log in to your account there first: /msg NickServ IDENTIFY account password');
  try
    Fresh := MakeCertificate(Id, Old);
  except
    on X: ESiteKey do
      Refuse(503, X.Message);
  end;
  AnswerIn(Id, QueryWith(Me, Id, 'NickServ'));
  if Old <> '' then
    SendLines(Id, ['PRIVMSG NickServ :CERT DEL ' + Old]);
  SendLines(Id, ['PRIVMSG NickServ :CERT ADD ' + Fresh]);
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

procedure ForgetLogin(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
var
  Id: integer;
  Old: string;
begin
  Id := StrToIntDef(ARequest.ContentFields.Values['id'], 0);
  NeedNetwork(Me, Id);
  Old := DropCertificate(Id);
  if Old <> '' then
    SendLines(Id, ['PRIVMSG NickServ :CERT DEL ' + Old]);
  RingList(Me.Id);
  SendJSON(AResponse, Ok);
end;

{ ------------------------------------------------------------------- requests }

type
  THandler = procedure(const Me: TMember; ARequest: TRequest; AResponse: TResponse);

procedure Mute(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
begin
  SetFlag(Me, ARequest, AResponse, 'muted', ARequest.ContentFields.Values['on'] = '1');
end;

procedure AllowReactions(const Me: TMember; ARequest: TRequest; AResponse: TResponse);
begin
  SetFlag(Me, ARequest, AResponse, 'no_reactions', ARequest.ContentFields.Values['on'] <> '1');
end;

{ Every request comes through here: who may, then the work, then why not }
procedure Serve(ARequest: TRequest; AResponse: TResponse);
const
  Gets: array[0..4] of record Name: string; Run: THandler; end = ((Name: ''; Run: @Answer), (Name: 'lines'; Run: @Lines), (Name: 'people'; Run: @People),
    (Name: 'search'; Run: @Search), (Name: 'masks'; Run: @ShowMasks));
  Posts: array[0..12] of record Name: string; Run: THandler; end = ((Name: 'network'; Run: @SaveNetwork), (Name: 'network/active'; Run: @SetActive),
    (Name: 'network/delete'; Run: @DeleteNetwork), (Name: 'login/keep'; Run: @KeepLogin), (Name: 'login/forget'; Run: @ForgetLogin), (Name: 'say'; Run: @SayThere), (Name: 'read'; Run: @MarkRead), (Name: 'close'; Run: @CloseThere),
    (Name: 'mute'; Run: @Mute), (Name: 'reactions'; Run: @AllowReactions), (Name: 'react'; Run: @React), (Name: 'clear'; Run: @ClearBuffer), (Name: 'masks'; Run: @ReadMasks));
var
  Me: TMember;
  What: string;
  Run: THandler;
  I: integer;
begin
  CheckConnection;
  // a member's own words: no copy in the browser's cache
  AResponse.CacheControl := 'private, no-store';
  What := Trim(ARequest.PathInfo);
  if Pos('?', What) > 0 then
    What := Copy(What, 1, Pos('?', What) - 1);
  What := Copy(What, Length('/api/myirc/') + 1, MaxInt).TrimRight(['/']);
  Run := nil;
  if ARequest.Method = 'POST' then
  begin
    for I := 0 to High(Posts) do
      if Posts[I].Name = What then
        Run := Posts[I].Run;
  end
  else
    for I := 0 to High(Gets) do
      if Gets[I].Name = What then
        Run := Gets[I].Run;
  if (ARequest.Method = 'POST') and FromAnotherSite(ARequest) then
  begin
    SendText(AResponse, 403, Say('Send this form from this site.'));
    Exit;
  end;
  if not NeedMember(ARequest, AResponse, Me) then
    Exit;
  if not Can(Me, 'use-irc') then
  begin
    SendText(AResponse, 403, Say('My IRC is for members an admin approved. Ask an admin of this site.'));
    Exit;
  end;
  {$ifdef CGI}
  Run := nil;
  {$endif}
  if (Run = nil) or not PartOn('chat') then
  begin
    SendText(AResponse, 404, Say('There is nothing here.'));
    Exit;
  end;
  try
    Run(Me, ARequest, AResponse);
  except
    on E: ERefused do
      SendText(AResponse, E.Code, E.Message);
  end;
end;

{ A banned member and one whose address is not confirmed may not }
function MayUse(const Me: TMember): boolean;
begin
  Result := (Me.Id > 0) and not Me.Banned and Me.Verified and Can(Me, 'use-irc');
end;

function PartIsOn: boolean;
begin
  Result := PartOn('myirc') and PartOn('chat');
end;

{ GET /my-irc and /my-irc/:window  the site's page, which shows the window }
procedure ShowMyIrc(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
  Window, Words: string;
begin
  CheckConnection;
  Window := ARequest.RouteParams['window'];
  // the address before the page was the chat's own
  if ARequest.QueryFields.Values['b'] <> '' then
  begin
    SeeOther(AResponse, '/my-irc/' + IntToStr(StrToInt64Def(ARequest.QueryFields.Values['b'], 0)));
    Exit;
  end;
  Me := CurrentMember(ARequest);
  if Me.Id = 0 then
  begin
    SeeOther(AResponse, '/signin?next=/my-irc');
    Exit;
  end;
  if MayUse(Me) then
  begin
    SendApp(ARequest, AResponse, 'irc', IntToStr(StrToInt64Def(Window, 0)), Say('My IRC'), '', 0);
    Exit;
  end;
  Words := Say('My IRC is for members an admin approved. Ask an admin of this site.');
  if not Me.Banned and not Me.Verified then
    Words := Say('Confirm your email first: the link is in the mail we sent you.');
  SendPage(AResponse, PartPage(ARequest, Me, Say('My IRC'), '<p>' + E(Words) + '</p>'));
end;

{ The relayed rooms of channels the member is in with their own account }
function InBoth(const Me: TMember): string;
var
  Own: TStringList;

  // irc.libera.chat and irc.eu.libera.chat are one network
  function Place(const Host, Channel: string): string;
  var
    W: TStringArray;
    Site: string;
  begin
    Site := LowerCase(Host);
    W := Site.Split(['.']);
    if (Length(W) > 2) and not (W[High(W)][1] in ['0'..'9']) then
      Site := W[High(W) - 1] + '.' + W[High(W)];
    Result := Site + ' ' + Channel;
  end;

begin
  Result := '';
  {$ifndef CGI}
  if not PartIsOn or not MayUse(Me) then
    Exit;
  Own := TStringList.Create;
  try
    with Query('SELECT n.host, b.fold FROM irc_networks n JOIN irc_buffers b ON b.network_id = n.id' +
      ' WHERE n.user_id = :u AND n.active = 1 AND b.kind = ''channel'' AND b.wanted = 1', [Me.Id]) do
    try
      while not EOF do
      begin
        Own.Add(Place(Fields[0].AsString, Fields[1].AsString));
        Next;
      end;
    finally
      Free;
    end;
    if Own.Count = 0 then
      Exit;
    with Query('SELECT r.host, c.remote, c.room_id FROM chat_bridge_channels c JOIN chat_bridges r ON r.id = c.bridge_id', []) do
    try
      while not EOF do
      begin
        if Own.IndexOf(Place(Fields[0].AsString, FoldName(Fields[1].AsString))) >= 0 then
          Result := Result + ',' + Fields[2].AsString;
        Next;
      end;
    finally
      Free;
    end;
    if Result <> '' then
      Result := Result + ',';
  finally
    Own.Free;
  end;
  {$endif}
end;

{ The chat's page loads the script and the style for those who may use it only }
procedure AddToMe(const Me: TMember; Answer: TJSONObject);
begin
  {$ifndef CGI}
  if PartIsOn and MayUse(Me) then
  begin
    AddMemberFile(Answer, '/static/myirc.css');
    AddMemberFile(Answer, '/static/myirc.js');
  end;
  {$endif}
end;

{ ------------------------------------------------------------------- upkeep }

{ Old lines go: joins and the like after a few days, the talk after the
  limit, a few thousand at a time. }
procedure Tidy;
const
  Most = 5000;
  MostInWindow = 100000;
var
  Ids, Cut: string;
  N, Round, Id: integer;

  function FullOnes: specialize TArray<integer>;
  begin
    Result := nil;
    with Query('SELECT buffer_id FROM irc_lines GROUP BY buffer_id HAVING COUNT(*) > :m', [MostInWindow]) do
    try
      while not EOF do
      begin
        Result := Concat(Result, [Fields[0].AsInteger]);
        Next;
      end;
    finally
      Free;
    end;
  end;

  function Some(const Where: string; Before: int64): boolean;
  begin
    Ids := '';
    N := 0;
    with Query('SELECT id FROM irc_lines WHERE at_unix < :t' + Where + ' LIMIT :n', [Before, Most]) do
    try
      while not EOF do
      begin
        if Ids <> '' then
          Ids := Ids + ',';
        Ids := Ids + IntToStr(Fields[0].AsInteger);
        Inc(N);
        Next;
      end;
    finally
      Free;
    end;
    Result := N > 0;
    if Result then
      Exec('DELETE FROM irc_lines WHERE id IN (' + Ids + ')', []);
  end;

begin
  if Restoring then
    Exit;
  Cut := ' AND kind NOT IN (''msg'', ''action'', ''notice'')';
  for Round := 1 to 20 do
    if not Some('', UnixNow - Max(1, SettingInt('irc_keep_days', 30)) * 86400) and not Some(Cut, UnixNow - Max(1, SettingInt('irc_status_days', 3)) * 86400) then
      Break;
  // one window does not fill the database by itself
  for Id in FullOnes do
    Exec('DELETE FROM irc_lines WHERE buffer_id = :b AND id < :i', [Id, IntValue('SELECT id FROM irc_lines WHERE buffer_id = :c ORDER BY id DESC LIMIT 1 OFFSET ' +
      IntToStr(MostInWindow), [Id])]);
  // a member who has not been back for long: the connection ends, the rest stays
  Exec('UPDATE irc_networks SET active = 0 WHERE active = 1 AND seen < :t', [UnixNow - Max(1, SettingInt('irc_idle_days', 90)) * 86400]);
end;

{ The account is being closed: all of it is the member's alone }
procedure Forget(UserId: integer);
var
  Ids: array of integer;
  Id: integer;
begin
  Ids := nil;
  with Query('SELECT id FROM irc_networks WHERE user_id = :u', [UserId]) do
  try
    while not EOF do
    begin
      Ids := Concat(Ids, [Fields[0].AsInteger]);
      Next;
    end;
  finally
    Free;
  end;
  for Id in Ids do
    DropNetwork(Id);
  EndLinksOf(UserId);
end;

initialization
  RegisterPart('myirc', 'My IRC: members use their own IRC accounts here, always connected (needs the chat)', False);
  RegisterPartPaths('myirc', ['/my-irc', '/api/myirc']);
  // nobody but admins at first: an admin gives a member the role
  RegisterPermission('use-irc', 'Use their own IRC account on the site (My IRC)', 'admin');
  RegisterRole('my-irc', 'May use My IRC, their own IRC client here', 'use-irc');
  RegisterSetting('irc_servers', 'IRC servers members may choose: a name, the address and the TLS port, with ; between two',
    'Libera.Chat irc.libera.chat 6697; OFTC irc.oftc.net 6697', 'longtext', 'My IRC');
  RegisterSetting('irc_any_server', 'Members may type another IRC server', '0', 'yesno', 'My IRC');
  RegisterSetting('irc_networks_each', 'IRC networks a member can have', '3', 'number', 'My IRC');
  RegisterSetting('irc_channels_each', 'Channels a member can be in on one network', '50', 'number', 'My IRC');
  RegisterSetting('irc_keep_days', 'Days what was said is kept', '30', 'number', 'My IRC');
  RegisterSetting('irc_status_days', 'Days joins, leaves and the like are kept', '3', 'number', 'My IRC');
  RegisterSetting('irc_idle_days', 'Days without a visit after which a member is disconnected', '90', 'number', 'My IRC');
  RegisterSetting('irc_connect_gap', 'Seconds between two connections to the same server', '5', 'number', 'My IRC');
  RegisterMemberPref('irc_away', 'My IRC: show me as away while I am away here or have no page of this site open', True, @PartIsOn);
  RegisterMeHook(@AddToMe);
  ReadElsewhere := @InBoth;
  RegisterTable('CREATE TABLE IF NOT EXISTS irc_networks (id INT AUTO_INCREMENT PRIMARY KEY, user_id INT NOT NULL, name VARCHAR(40) NOT NULL,' +
    ' host VARCHAR(190) NOT NULL, port INT NOT NULL, nick VARCHAR(30) NOT NULL, alt VARCHAR(30) NOT NULL DEFAULT '''',' +
    ' realname VARCHAR(100) NOT NULL DEFAULT '''', active TINYINT NOT NULL DEFAULT 1, seen BIGINT NOT NULL DEFAULT 0, INDEX (user_id)) CHARACTER SET utf8mb4');
  RegisterTable('CREATE TABLE IF NOT EXISTS irc_buffers (id INT AUTO_INCREMENT PRIMARY KEY, network_id INT NOT NULL, kind VARCHAR(10) NOT NULL,' +
    ' name VARCHAR(80) NOT NULL, fold VARCHAR(80) NOT NULL, wanted TINYINT NOT NULL DEFAULT 0, chan_key VARCHAR(50) NOT NULL DEFAULT '''',' +
    ' topic VARCHAR(1000) NOT NULL DEFAULT '''', unread INT NOT NULL DEFAULT 0, mentions INT NOT NULL DEFAULT 0, last_id INT NOT NULL DEFAULT 0,' +
    ' read_id INT NOT NULL DEFAULT 0, muted TINYINT NOT NULL DEFAULT 0, no_reactions TINYINT NOT NULL DEFAULT 0, INDEX (network_id, fold)) CHARACTER SET utf8mb4');
  RegisterTable('CREATE TABLE IF NOT EXISTS irc_lines (id INT AUTO_INCREMENT PRIMARY KEY, buffer_id INT NOT NULL, at_unix BIGINT NOT NULL,' +
    ' kind VARCHAR(10) NOT NULL, nick VARCHAR(60) NOT NULL, body TEXT NOT NULL, self TINYINT NOT NULL DEFAULT 0, mention TINYINT NOT NULL DEFAULT 0,' +
    ' INDEX (buffer_id, id), INDEX (at_unix)) CHARACTER SET utf8mb4');
  RegisterTable('CREATE TABLE IF NOT EXISTS irc_ignores (network_id INT NOT NULL, nick VARCHAR(60) NOT NULL, fold VARCHAR(60) NOT NULL,' +
    ' PRIMARY KEY (network_id, fold)) CHARACTER SET utf8mb4');
  RegisterTable('CREATE TABLE IF NOT EXISTS irc_logins (network_id INT NOT NULL PRIMARY KEY, certificate TEXT NOT NULL, secret TEXT NOT NULL,' +
    ' fingerprint VARCHAR(128) NOT NULL) CHARACTER SET utf8mb4');
  RegisterCloseMemberHook(@Forget);
  RegisterRequestLimit('irc', 'My IRC: lines and commands sent', 120, 60, 1);
  LimitRoute('irc', '/api/myirc/say', 'POST');
  LimitRoute('irc', '/api/myirc/react', 'POST');
  LimitRoute('irc', '/api/myirc/masks', 'POST');
  RegisterRequestLimit('ircnet', 'My IRC: networks added or changed', 30, 20, 10);
  LimitRoute('ircnet', '/api/myirc/login/keep', 'POST');
  LimitRoute('ircnet', '/api/myirc/network', 'POST');
  LimitRoute('ircnet', '/api/myirc/network/active', 'POST');
  {$ifndef CGI}
  RegisterPartStart('myirc', @SyncLinks);
  RegisterChore(@SyncLinks, 1);
  RegisterAfterRestore(@StartAgain);
  {$endif}
  RegisterChore(@Tidy, 60);
  HTTPRouter.RegisterRoute('/my-irc', rmGet, @ShowMyIrc);
  HTTPRouter.RegisterRoute('/my-irc/:window', rmGet, @ShowMyIrc);
  HTTPRouter.RegisterRoute('/api/myirc', rmGet, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/lines', rmGet, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/people', rmGet, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/search', rmGet, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/masks', rmGet, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/masks', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/network', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/network/active', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/network/delete', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/login/keep', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/login/forget', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/say', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/read', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/close', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/mute', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/reactions', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/react', rmPost, @Serve);
  HTTPRouter.RegisterRoute('/api/myirc/clear', rmPost, @Serve);
end.
