unit ChatBridge;

{ Channels of an IRC network shown in channels here. One connection for each
  network, signed in as the relay's own account, copies what is said there.
  Reading only: this unit has nothing that sends a message to a channel.
  Requests are in docs/API.md. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

{ An IRC line in its parts. Who is the nick or server it came from. }
function ReadIrcLine(Line: string; out Who, Verb: string): TStringArray;
{ The words of a message: colors and other codes gone, always valid UTF-8. }
function CleanIrc(const Text: string): string;

implementation

uses
  Classes, Math, base64, fpjson, httpdefs, httproute, ssockets, SiteDb, SiteSql, SiteParts, SiteUsers, SiteRoles, SiteGuard,
  SiteGuardRules, SiteAdmin, SiteTls, SiteBackup, ChatRooms, ChatMessages, MyIrcWords, db;

const
  LongestWait = 300;     // seconds between tries when a network is away
  QuietAfter = 240000;   // milliseconds without a word before asking
  GoneAfter = 120000;    // and without an answer to that
  SignInWithin = 90000;  // and to be let in at all
  ReadWithin = 2000;     // and for the rest of a TLS record
  MostLine = 8704;       // bytes: 8191 of tags and 512 of IRC, as the standard has it
  MostBurst = 60;        // messages shown in one go; then two a second

type
  TBridge = record
    Id, Port: integer;
    Host, Nick, Password: string;
  end;

  TBridgeLink = class(TThread)
  private
    Id: integer;
    Setup: TBridge;
    Sock: TInetSocket;
    Seen: longint;               // the Changes this connection knows of
    Round: longint;              // the Restores it knows of
    Nick: string;
    SignedIn, Refused: boolean;
    Channels: TStringList;       // the network's names, each with its room id
    Rows: TStringList;           // the same names, each with its row's id
    Buffer: string;
    Heard, Asked: QWord;
    Gathered: TStringList;       // by channel, the names while they come in
    Partial: integer;            // reads in a row that gave half a record
    Allowed: double;             // messages it may still show now
    AllowedAt: QWord;
    Stale: TStringList;          // channels whose names are asked for again
    AskedNames: QWord;
    procedure Names(const Verb, Who: string; const Params: TStringArray);
    procedure Forget;
    procedure Send(const Line: string);
    procedure Refuse(const Why: string);
    procedure Handle(const Line: string);
    procedure ChannelSays(const Channel, Words: string);
    procedure ReadChannels;
    procedure FollowChannels;
    function MayShow: boolean;
    procedure Talk;
    procedure Rest(Seconds: integer);
  protected
    procedure Execute; override;
  public
    constructor Create(AId: integer);
    destructor Destroy; override;
  end;

var
  Lock: TRTLCriticalSection;
  Running: TStringList;    // the ids of the bridges that have a thread
  States: TStringList;     // how each bridge (b1) and channel (c1) stands
  Present: TStringList;    // who is in each channel there, by room id
  Changes: longint = 0;    // goes up with each change on the admin page
  Restores: longint = 0;   // and with each restore: every number may mean something else

function ReadIrcLine(Line: string; out Who, Verb: string): TStringArray;
var
  P: integer;
  Last: string;
  HasLast: boolean;
begin
  Who := '';
  Verb := '';
  if Line.StartsWith('@') then
    Delete(Line, 1, Pos(' ', Line + ' '));
  if Line.StartsWith(':') then
  begin
    P := Pos(' ', Line + ' ');
    Who := Copy(Line, 2, P - 2);
    Delete(Line, 1, P);
    P := Pos('!', Who);
    if P > 0 then
      SetLength(Who, P - 1);
  end;
  Last := '';
  P := Pos(' :', Line);
  HasLast := P > 0;
  if HasLast then
  begin
    Last := Copy(Line, P + 2, MaxInt);
    SetLength(Line, P - 1);
  end;
  Result := Line.Split([' '], TStringSplitOptions.ExcludeEmpty);
  if Length(Result) > 0 then
  begin
    Verb := UpperCase(Result[0]);
    Delete(Result, 0, 1);
  end;
  if HasLast then
    Result := Concat(Result, [Last]);
end;

function IsUtf8(const S: string): boolean;
var
  I, More: integer;
  B, Low, High: byte;
begin
  Result := False;
  I := 1;
  while I <= Length(S) do
  begin
    B := Ord(S[I]);
    Low := $80;
    High := $BF;
    case B of
      $00..$7F: More := 0;
      $C2..$DF: More := 1;
      $E0..$EF: More := 2;
      $F0..$F4: More := 3;
      else
        Exit;
    end;
    // the longer ways to write a short character, and what is past the last one
    case B of
      $E0: Low := $A0;
      $ED: High := $9F;
      $F0: Low := $90;
      $F4: High := $8F;
    end;
    while More > 0 do
    begin
      Inc(I);
      if (I > Length(S)) or not (Ord(S[I]) in [Low..High]) then
        Exit;
      Low := $80;
      High := $BF;
      Dec(More);
    end;
    Inc(I);
  end;
  Result := True;
end;

{ Skips up to Most characters of Kind after P. }
function Skip(const S: string; P, Most: integer; Kind: TSysCharSet): integer;
begin
  Result := P;
  while (Most > 0) and (Result < Length(S)) and (S[Result + 1] in Kind) do
  begin
    Inc(Result);
    Dec(Most);
  end;
end;

function CleanIrc(const Text: string): string;
const
  Digits = ['0'..'9'];
  Hex = ['0'..'9', 'a'..'f', 'A'..'F'];
var
  I, Q: integer;
  Source: string;
begin
  Source := Text;
  if not IsUtf8(Source) then
  begin
    // an old client: each byte is a Latin-1 character
    Source := '';
    for I := 1 to Length(Text) do
      if Ord(Text[I]) < $80 then
        Source := Source + Text[I]
      else
        Source := Source + Chr($C0 or (Ord(Text[I]) shr 6)) + Chr($80 or (Ord(Text[I]) and $3F));
  end;
  Result := '';
  I := 1;
  while I <= Length(Source) do
  begin
    case Source[I] of
      #3, #4:
      begin
        // a color, and maybe a second one after a comma
        if Source[I] = #3 then
          Q := Skip(Source, I, 2, Digits)
        else
          Q := Skip(Source, I, 6, Hex);
        if (Q > I) and (Q + 1 < Length(Source)) and (Source[Q + 1] = ',') then
          if (Source[I] = #3) and (Source[Q + 2] in Digits) then
            Q := Skip(Source, Q + 1, 2, Digits)
          else if (Source[I] = #4) and (Source[Q + 2] in Hex) then
            Q := Skip(Source, Q + 1, 6, Hex);
        I := Q;
      end;
      #9: Result := Result + ' ';
      #0..#2, #5..#8, #10..#31, #127: ;
      // the marks that turn the direction of text around can make a link look like another
      #$E2:
        if (I + 2 <= Length(Source)) and ((Ord(Source[I + 1]) = $80) and (Ord(Source[I + 2]) in [$AA..$AE]) or
          (Ord(Source[I + 1]) = $81) and (Ord(Source[I + 2]) in [$A6..$A9])) then
          Inc(I, 2)
        else
          Result := Result + Source[I];
      else
        Result := Result + Source[I];
    end;
    Inc(I);
  end;
  Result := Trim(Result);
end;

function CleanNick(const Nick: string): string;
begin
  Result := CutText(CleanIrc(Nick), 40);
end;

{ What no network lets a nick be: it could pass for more than a name }
function RealNick(const Nick: string): boolean;
var
  C: char;
begin
  Result := Nick <> '';
  for C in Nick do
    if C in [#0..' ', ':', '!', '@', #127] then
      Exit(False);
end;

{ How things stand, for the admin page }

procedure Say(const Key, Words: string);
begin
  EnterCriticalSection(Lock);
  try
    States.Values[Key] := Words;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function Said(const Key: string): string;
begin
  EnterCriticalSection(Lock);
  try
    Result := States.Values[Key];
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function ReadBridge(Id: integer; out Bridge: TBridge): boolean;
begin
  Bridge := Default(TBridge);
  with Query('SELECT host, port, nick, password FROM chat_bridges WHERE id = :i AND active = 1', [Id]) do
  try
    Result := not EOF;
    if Result then
    begin
      Bridge.Id := Id;
      Bridge.Host := Fields[0].AsString;
      Bridge.Port := Fields[1].AsInteger;
      Bridge.Nick := Fields[2].AsString;
      Bridge.Password := Fields[3].AsString;
    end;
  finally
    Free;
  end;
end;

{ Who is in a channel there: nicks in order, each with its rank: 2 an
  operator, 1 with a voice, 0 the rest }
function NewNames: TStringList;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := False;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
end;

{ The names kept for a room, or nil.  Only while the lock is held. }
function NamesIn(Room: TObject): TStringList;
var
  I: integer;
begin
  Result := nil;
  I := Present.IndexOf(IntToStr(PtrInt(Room)));
  if I >= 0 then
    Result := TStringList(Present.Objects[I]);
end;

procedure DropNames(Room: TObject);
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    I := Present.IndexOf(IntToStr(PtrInt(Room)));
    if I >= 0 then
      Present.Delete(I);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

{ TBridgeLink }

constructor TBridgeLink.Create(AId: integer);
begin
  Id := AId;
  Setup.Id := AId;
  Channels := TStringList.Create;
  Rows := TStringList.Create;
  Gathered := TStringList.Create(True);
  Stale := TStringList.Create;
  FreeOnTerminate := True;
  inherited Create(False);
end;

destructor TBridgeLink.Destroy;
begin
  Sock.Free;
  Stale.Free;
  Gathered.Free;
  Rows.Free;
  Channels.Free;
  inherited Destroy;
end;

procedure TBridgeLink.Send(const Line: string);
var
  Data: string;
begin
  Data := StringReplace(StringReplace(Line, #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]) + #13#10;
  Sock.WriteBuffer(Data[1], Length(Data));
end;

{ Trying again by itself would not help: an admin has to change something. }
procedure TBridgeLink.Refuse(const Why: string);
begin
  Refused := True;
  Say('b' + IntToStr(Setup.Id), Why);
end;

procedure TBridgeLink.ChannelSays(const Channel, Words: string);
var
  I: integer;
begin
  I := Rows.IndexOf(LowerCase(Channel));
  if I >= 0 then
    Say('c' + IntToStr(PtrInt(Rows.Objects[I])), Words);
end;

{ The channels to be in. One an operator there put the relay out of is left
  alone until an admin says otherwise. }
procedure TBridgeLink.ReadChannels;
begin
  Channels.Clear;
  Rows.Clear;
  with Query('SELECT c.remote, c.room_id, c.id FROM chat_bridge_channels c JOIN rooms r ON r.id = c.room_id' +
      ' WHERE c.bridge_id = :b AND c.held = '''' AND r.archived = 0', [Setup.Id]) do
  try
    while not EOF do
    begin
      Channels.AddObject(LowerCase(Fields[0].AsString), TObject(PtrInt(Fields[1].AsInteger)));
      Rows.AddObject(LowerCase(Fields[0].AsString), TObject(PtrInt(Fields[2].AsInteger)));
      Next;
    end;
  finally
    Free;
  end;
end;

{ Nobody is known to be there once the connection is gone. }
procedure TBridgeLink.Forget;
var
  I: integer;
begin
  for I := 0 to Channels.Count - 1 do
    DropNames(Channels.Objects[I]);
  Stale.Clear;
  Gathered.Clear;
end;

{ Keeps the list of who is in each channel: the whole list when it comes,
  then everyone who comes, goes or takes another nick. }
procedure TBridgeLink.Names(const Verb, Who: string; const Params: TStringArray);
const
  MostNames = 5000;
var
  Channel, Name: string;
  At, I, Rank: integer;
  List: TStringList;
begin
  if Length(Params) = 0 then
    Exit;
  Channel := LowerCase(Params[0]);
  if (Verb = '353') and (Length(Params) > 3) then
  begin
    Channel := LowerCase(Params[2]);
    if Channels.IndexOf(Channel) < 0 then
      Exit;
    At := Gathered.IndexOf(Channel);
    if At < 0 then
      At := Gathered.AddObject(Channel, NewNames);
    List := TStringList(Gathered.Objects[At]);
    for Name in Params[3].Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      Rank := 0;
      if Name[1] in ['~', '&', '@', '%'] then
        Rank := 2
      else if Name[1] = '+' then
        Rank := 1;
      if List.Count < MostNames then
        List.AddObject(CleanNick(Name.TrimLeft(['~', '&', '@', '%', '+'])), TObject(PtrInt(Rank)));
    end;
    Exit;
  end;
  if (Verb = '366') and (Length(Params) > 1) then
    Channel := LowerCase(Params[1]);
  At := Channels.IndexOf(Channel);
  if (At < 0) and (Verb <> 'QUIT') and (Verb <> 'NICK') then
    Exit;
  EnterCriticalSection(Lock);
  try
    case Verb of
      '366':
        if Gathered.IndexOf(Channel) >= 0 then
        begin
          List := NamesIn(Channels.Objects[At]);
          if List = nil then
          begin
            List := NewNames;
            Present.AddObject(IntToStr(PtrInt(Channels.Objects[At])), List);
          end;
          List.Assign(TStringList(Gathered.Objects[Gathered.IndexOf(Channel)]));
          Gathered.Delete(Gathered.IndexOf(Channel));
        end;
      'JOIN':
      begin
        List := NamesIn(Channels.Objects[At]);
        if (List <> nil) and (List.Count < MostNames) then
          List.Add(CleanNick(Who));
      end;
      'PART', 'KICK':
      begin
        List := NamesIn(Channels.Objects[At]);
        Name := Who;
        if (Verb = 'KICK') and (Length(Params) > 1) then
          Name := Params[1];
        if (List <> nil) and (List.IndexOf(CleanNick(Name)) >= 0) then
          List.Delete(List.IndexOf(CleanNick(Name)));
      end;
      'QUIT', 'NICK':
        for I := 0 to Channels.Count - 1 do
        begin
          List := NamesIn(Channels.Objects[I]);
          if List = nil then
            Continue;
          At := List.IndexOf(CleanNick(Who));
          if At < 0 then
            Continue;
          Rank := PtrInt(List.Objects[At]);
          List.Delete(At);
          if Verb = 'NICK' then
            List.AddObject(CleanNick(Params[0]), TObject(PtrInt(Rank)));
        end;
      'MODE':
        // someone was made an operator, or no longer is: ask who is who
        if (Length(Params) > 2) and (Params[1].IndexOfAny(['a', 'o', 'h', 'v']) >= 0) and (Stale.IndexOf(Channel) < 0) then
          Stale.Add(Channel);
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

{ After a change on the admin page: into the new channels, out of the rest. }
procedure TBridgeLink.FollowChannels;
var
  Before: TStringList;
  Name: string;
begin
  Before := TStringList.Create;
  try
    Before.Assign(Channels);
    ReadChannels;
    for Name in Before do
      if Channels.IndexOf(Name) < 0 then
      begin
        Send('PART ' + Name);
        DropNames(Before.Objects[Before.IndexOf(Name)]);
      end;
    for Name in Channels do
      if Before.IndexOf(Name) < 0 then
        Send('JOIN ' + Name);
  finally
    Before.Free;
  end;
end;

procedure TBridgeLink.Handle(const Line: string);
var
  Who, Verb, Text, Name: string;
  Params: TStringArray;
  At: integer;

  function Param(I: integer): string;
  begin
    Result := '';
    if I < Length(Params) then
      Result := Params[I];
  end;

  procedure Topic(const Channel, Words: string);
  begin
    At := Channels.IndexOf(LowerCase(Channel));
    if At >= 0 then
      Exec('UPDATE rooms SET topic = :t WHERE id = :r', [CutText(CleanIrc(Words), 500), PtrInt(Channels.Objects[At])]);
  end;

begin
  Params := ReadIrcLine(Line, Who, Verb);
  Text := '';
  if Length(Params) > 0 then
    Text := Params[High(Params)];
  case Verb of
    '353', '366', 'JOIN', 'PART', 'KICK', 'QUIT', 'NICK', 'MODE':
      Names(Verb, Who, Params);
  end;
  case Verb of
    'PING':
      Send('PONG :' + Text);
    'CAP':
      if Param(1) = 'ACK' then
        Send('AUTHENTICATE PLAIN')
      else if Param(1) = 'NAK' then
        Refuse('This network does not accept a password this way.');
    'AUTHENTICATE':
      if Param(0) = '+' then
        Send('AUTHENTICATE ' + EncodeStringBase64(#0 + Setup.Nick + #0 + Setup.Password));
    '903':
      Send('CAP END');
    '902', '904', '905', '906':
      Refuse('The network did not accept the nick and password.');
    '001':
    begin
      SignedIn := True;
      Nick := Param(0);
      Say('b' + IntToStr(Setup.Id), 'Connected as ' + Nick);
      ReadChannels;
      for Name in Channels do
        Send('JOIN ' + Name);
    end;
    '432':
      Refuse('The network does not allow that nick.');
    '433', '436':
      if not SignedIn then
      begin
        if Length(Nick) > Length(Setup.Nick) + 3 then
          raise Exception.Create('That nick is taken there.');
        Nick := Nick + '_';
        Send('NICK ' + Nick);
      end;
    'NICK':
      if SameText(Who, Nick) then
        Nick := Param(0);
    'JOIN':
      if SameText(Who, Nick) then
        ChannelSays(Param(0), 'Reading');
    '403', '405', '471', '473', '474', '475', '476', '477':
      ChannelSays(Param(1), 'The channel did not let the relay in: ' + CleanIrc(Text));
    'KICK':
      if SameText(Param(1), Nick) then
      begin
        Name := LowerCase(Param(0));
        At := Rows.IndexOf(Name);
        if At >= 0 then
        begin
          Exec('UPDATE chat_bridge_channels SET held = :h WHERE id = :i', [CutText('Removed by ' + CleanNick(Who) + ': ' + CleanIrc(Param(2)), 200), PtrInt(Rows.Objects[At])]);
          Rows.Delete(At);
          DropNames(Channels.Objects[Channels.IndexOf(Name)]);
          Channels.Delete(Channels.IndexOf(Name));
        end;
      end;
    '332':
      Topic(Param(1), Text);
    'TOPIC':
      Topic(Param(0), Text);
    'PRIVMSG', 'NOTICE':
    begin
      At := Channels.IndexOf(LowerCase(Param(0)));
      // a name with a dot is a server, not a person
      if (At >= 0) and (Length(Params) > 1) and (Pos('.', Who) = 0) and not SameText(Who, Nick) and RealNick(Who) and MayShow then
        if not Text.StartsWith(#1) then
          AddRelayed(RoomById(PtrInt(Channels.Objects[At])), CleanNick(Who), CleanIrc(Text), False)
        else if Text.StartsWith(#1'ACTION ') then
          AddRelayed(RoomById(PtrInt(Channels.Objects[At])), CleanNick(Who), CleanIrc(Copy(Text, 9, MaxInt)), True);
    end;
    'ERROR':
      if not Refused then
        raise Exception.Create('The network closed the connection: ' + CleanIrc(Text));
  end;
end;

{ A flood there is not one here: what is above that is left out }
function TBridgeLink.MayShow: boolean;
begin
  Allowed := Min(MostBurst, Allowed + (GetTickCount64 - AllowedAt) / 500);
  AllowedAt := GetTickCount64;
  Result := Allowed >= 1;
  if Result then
    Allowed := Allowed - 1;
end;

procedure TBridgeLink.Talk;
var
  Chunk: array[0..16383] of char;
  Piece, Line: string;
  Got, P: integer;
  Now: TBridge;
  Began, Opened: QWord;
  Missed: boolean;
begin
  Buffer := '';
  Partial := 0;
  Allowed := MostBurst;
  AllowedAt := GetTickCount64;
  Opened := AllowedAt;
  Missed := False;
  // reading never waits for ever, or nothing else here is looked at
  Sock.IOTimeout := ReadWithin;
  Nick := Setup.Nick;
  SignedIn := False;
  Asked := 0;
  Heard := GetTickCount64;
  if Setup.Password <> '' then
    Send('CAP REQ :sasl');
  Send('NICK ' + Nick);
  Send('USER relay 0 * :Relay for ' + Setting('name', 'Exedra') + ' ' + Setting('url', ''));
  while not (Terminated or Refused) do
  begin
    if Sock.CanRead(1000) then
    begin
      Began := GetTickCount64;
      Got := Sock.Read(Chunk, SizeOf(Chunk));
      // half a TLS record, or one without text: the rest comes later
      if (Got < 0) and (GetTickCount64 - Began >= ReadWithin - 100) and (Partial < 15) then
      begin
        Inc(Partial);
        Got := 0;
      end
      else if Got <= 0 then
        raise Exception.Create('The connection was lost.')
      else
      begin
        Partial := 0;
        Heard := GetTickCount64;
        Asked := 0;
      end;
      SetString(Piece, PChar(@Chunk[0]), Got);
      Buffer := Buffer + Piece;
      P := Pos(#10, Buffer);
      while (P > 0) and not Refused do
      begin
        Line := Copy(Buffer, 1, P - 1).TrimRight([#13]);
        Delete(Buffer, 1, P);
        // while a backup is put back the tables are not whole
        if (Restoring or (Round <> Restores)) and not Line.StartsWith('PING') then
          Missed := True
        else if (Line <> '') and (Length(Line) <= MostLine) then
        try
          CheckConnection;
          Handle(Line);
        except
          // one line the database does not take
          on E: EDatabaseError do
            Log('IRC relay: a line was not kept: ' + E.Message);
        end;
        P := Pos(#10, Buffer);
      end;
      DoneConnection;
      // no line is this long: not IRC
      if Length(Buffer) > 16384 then
        raise Exception.Create('That server is not an IRC server.');
    end;
    // after a restore: in again, with the numbers as they are now
    if not Restoring and (Missed or (Round <> Restores)) or not PartOn('chat') then
    begin
      Send('QUIT');
      Break;
    end;
    if not SignedIn and not Refused and (GetTickCount64 - Opened > SignInWithin) then
      raise Exception.Create('The network did not let the relay in.');
    if (Seen <> Changes) and not Restoring then
    begin
      Seen := Changes;
      CheckConnection;
      if not ReadBridge(Setup.Id, Now) or (Now.Host <> Setup.Host) or (Now.Port <> Setup.Port) or (Now.Nick <> Setup.Nick) or (Now.Password <> Setup.Password) then
      begin
        Send('QUIT');
        Break;
      end;
      if SignedIn then
        FollowChannels;
      DoneConnection;
    end;
    if (Stale.Count > 0) and (GetTickCount64 - AskedNames > 5000) then
    begin
      Send('NAMES ' + Stale[0]);
      Stale.Delete(0);
      AskedNames := GetTickCount64;
    end;
    if (Asked = 0) and (GetTickCount64 - Heard > QuietAfter) then
    begin
      Send('PING :relay');
      Asked := GetTickCount64;
    end
    else if (Asked > 0) and (GetTickCount64 - Asked > GoneAfter) then
      raise Exception.Create('The network stopped answering.');
  end;
end;

{ Waits, but not past a change on the admin page. }
procedure TBridgeLink.Rest(Seconds: integer);
begin
  while (Seconds > 0) and (Seen = Changes) and not Terminated do
  begin
    Sleep(1000);
    Dec(Seconds);
  end;
end;

procedure TBridgeLink.Execute;
var
  Wait: integer;
  Began: QWord;
  Key: string;
  Held: boolean;
begin
  Key := 'b' + IntToStr(Id);
  Wait := 5;
  while not Terminated do
  begin
    Began := GetTickCount64;
    Refused := False;
    Held := Restoring;
    try
      Seen := Changes;
      Round := Restores;
      CheckConnection;
      if not Restoring and not (PartOn('chat') and ReadBridge(Id, Setup)) then
        Break;
      DoneConnection;
      if not Restoring then
      begin
        Say(Key, 'Connecting');
        Sock := TInetSocket.Create(Setup.Host, Setup.Port, 20000, TSiteTlsHandler.Create);
        Sock.Connect;
        Talk;
      end;
    except
      on E: Exception do
      begin
        Say(Key, 'Not connected: ' + E.Message);
        Log('IRC relay: ' + E.Message);
      end;
    end;
    DoneConnection;
    Forget;
    FreeAndNil(Sock);
    if GetTickCount64 - Began > 120000 then
      Wait := 5;
    if Refused then
      Rest(MaxInt)
    else
      Rest(Wait);
    // an admin changed something, or a restore ended: no reason to wait longer
    if Seen <> Changes then
      Wait := 5
    else if not Held then
      Wait := Min(Wait * 2, LongestWait);
  end;
  DoneConnection;
  EnterCriticalSection(Lock);
  try
    if Running.IndexOf(IntToStr(Id)) >= 0 then
      Running.Delete(Running.IndexOf(IntToStr(Id)));
    States.Values[Key] := '';
  finally
    LeaveCriticalSection(Lock);
  end;
end;

{ The tables are another moment's now: each relay starts over }
procedure StartAgain;
begin
  InterlockedIncrement(Restores);
  InterlockedIncrement(Changes);
end;

{ Gives every bridge that is on its thread; again each minute, for one whose
  thread ended just as it was turned on. }
procedure StartLinks;
var
  Ids: TStringList;
  Id: string;
begin
  {$ifndef CGI}
  if Restoring or not PartOn('chat') then
    Exit;
  Ids := TStringList.Create;
  try
    with Query('SELECT id FROM chat_bridges WHERE active = 1', []) do
    try
      while not EOF do
      begin
        Ids.Add(Fields[0].AsString);
        Next;
      end;
    finally
      Free;
    end;
    EnterCriticalSection(Lock);
    try
      for Id in Ids do
        if Running.IndexOf(Id) < 0 then
        begin
          Running.Add(Id);
          TBridgeLink.Create(StrToInt(Id));
        end;
    finally
      LeaveCriticalSection(Lock);
    end;
  finally
    Ids.Free;
  end;
  {$endif}
end;

procedure Changed;
begin
  InterlockedIncrement(Changes);
  StartLinks;
end;

{ The admin page's Bridges tab }

{ GET /api/room/people?room=  who is in the channel on IRC that a relayed
  channel shows.  A visitor gets the number alone. }
procedure ShowPeople(ARequest: TRequest; AResponse: TResponse);
const
  Ranks: array[0..2] of string = ('', 'voice', 'operator');
var
  Me: TMember;
  Room: TRoom;
  List: TStringList;
  People: TJSONArray;
  I, Rank, Count: integer;
begin
  CheckConnection;
  Me := CurrentMember(ARequest);
  Room := FindRoom(ARequest.QueryFields.Values['room']);
  if not CanRead(Me, Room) or (Room.Bridge = '') then
  begin
    SendText(AResponse, 404, 'No channel by that name.');
    Exit;
  end;
  People := TJSONArray.Create;
  Count := -1;
  EnterCriticalSection(Lock);
  try
    List := NamesIn(TObject(PtrInt(Room.Id)));
    if List <> nil then
    begin
      Count := List.Count;
      if Me.Id > 0 then
        for Rank := 2 downto 0 do
          for I := 0 to List.Count - 1 do
            if PtrInt(List.Objects[I]) = Rank then
              People.Add(TJSONObject.Create(['name', List[I], 'rank', Ranks[Rank]]));
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
  SendJSON(AResponse, TJSONObject.Create(['count', Count, 'people', People]));
end;

{ GET /api/admin/bridges  every network with its channels; never a password }
procedure ShowBridges(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
  List, Channels: TJSONArray;
  Bridge: TJSONObject;
  I: integer;
  Standing: string;
begin
  if not NeedPermission(ARequest, AResponse, 'manage-bridges', Me) then
    Exit;
  List := TJSONArray.Create;
  with Query('SELECT id, name, host, port, nick, password, active FROM chat_bridges ORDER BY id', []) do
  try
    while not EOF do
    begin
      Standing := Said('b' + Fields[0].AsString);
      if Fields[6].AsInteger = 0 then
        Standing := 'Off';
      List.Add(TJSONObject.Create(['id', Fields[0].AsInteger, 'name', Fields[1].AsString, 'host', Fields[2].AsString, 'port', Fields[3].AsInteger,
        'nick', Fields[4].AsString, 'has_password', Fields[5].AsString <> '', 'active', Fields[6].AsInteger = 1, 'state', Standing]));
      Next;
    end;
  finally
    Free;
  end;
  for I := 0 to List.Count - 1 do
  begin
    Bridge := List.Objects[I];
    Channels := TJSONArray.Create;
    with Query('SELECT c.id, c.remote, r.slug, r.private, c.held FROM chat_bridge_channels c JOIN rooms r ON r.id = c.room_id' +
        ' WHERE c.bridge_id = :b ORDER BY c.id', [Bridge.Integers['id']]) do
    try
      while not EOF do
      begin
        Standing := Fields[4].AsString;
        if (Standing = '') and (Pos('Connected', Bridge.Strings['state']) = 1) then
          Standing := Said('c' + Fields[0].AsString);
        Channels.Add(TJSONObject.Create(['id', Fields[0].AsInteger, 'remote', Fields[1].AsString, 'room', Fields[2].AsString, 'open',
          Fields[3].AsInteger = 0, 'held', Fields[4].AsString <> '', 'state', Standing]));
        Next;
      end;
    finally
      Free;
    end;
    Bridge.Add('channels', Channels);
  end;
  SendJSON(AResponse, List);
end;

function Only(const S: string; Kind: TSysCharSet): boolean;
var
  C: char;
begin
  Result := S <> '';
  for C in S do
    if not (C in Kind) then
      Exit(False);
end;

{ POST /api/admin/bridge  id (0 for a new one), name, host, port, nick,
  password (empty: as it was), active }
procedure SaveBridge(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
  Id, Port, Active: integer;
  Name, Host, Nick, Password, HostBefore: string;
begin
  if not NeedPermission(ARequest, AResponse, 'manage-bridges', Me) then
    Exit;
  with ARequest.ContentFields do
  begin
    Id := StrToIntDef(Values['id'], 0);
    Name := Trim(Values['name']);
    Host := LowerCase(Trim(Values['host']));
    Port := StrToIntDef(Values['port'], 0);
    Nick := Trim(Values['nick']);
    Password := Values['password'];
    Active := Ord(Values['active'] = '1');
  end;
  HostBefore := '';
  if Id > 0 then
    with Query('SELECT host FROM chat_bridges WHERE id = :i', [Id]) do
    try
      if not EOF then
        HostBefore := Fields[0].AsString;
    finally
      Free;
    end;
  if (Id > 0) and (HostBefore = '') then
    SendText(AResponse, 404, 'That network no longer exists.')
  else if (Name = '') or (Length(Name) > 40) then
    SendText(AResponse, 400, 'Give the network a name of 40 characters at most.')
  else if not Only(Host, ['a'..'z', '0'..'9', '.', '-']) or (Length(Host) > 190) or (Port < 1) or (Port > 65535) then
    SendText(AResponse, 400, 'Enter the address of a server and its port.')
  else if not Only(Nick, ['a'..'z', 'A'..'Z', '0'..'9', '-', '_', '[', ']', '\', '`', '^', '{', '}', '|']) or (Nick[1] in ['0'..'9', '-']) or (Length(Nick) > 30) then
    SendText(AResponse, 400, 'An IRC nick can only have letters, digits, - and _, and must start with a letter.')
  else if Length(Password) > 200 then
    SendText(AResponse, 400, 'That password is too long.')
  // the password kept here goes only to the server it was given for
  else if (Id > 0) and (Host <> HostBefore) and (Password = '') and (IntValue('SELECT COUNT(*) FROM chat_bridges WHERE id = :i AND password <> ''''', [Id]) > 0) then
    SendText(AResponse, 400, 'You changed the server. Type the password for the new server too.')
  else
  begin
    if Id = 0 then
      Exec('INSERT INTO chat_bridges (name, host, port, nick, password, active) VALUES (:n, :h, :p, :k, :w, :a)', [Name, Host, Port, Nick, Password, Active])
    else
    begin
      Exec('UPDATE chat_bridges SET name = :n, host = :h, port = :p, nick = :k, active = :a WHERE id = :i', [Name, Host, Port, Nick, Active, Id]);
      if Password <> '' then
        Exec('UPDATE chat_bridges SET password = :w WHERE id = :i', [Password, Id]);
    end;
    Changed;
    SendText(AResponse, 200, 'Saved.');
  end;
end;

{ POST /api/admin/bridge/delete  id.  The channels here stay, with what was
  said in them. }
procedure DeleteBridge(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
  Id: integer;
begin
  if not NeedPermission(ARequest, AResponse, 'manage-bridges', Me) then
    Exit;
  Id := StrToIntDef(ARequest.ContentFields.Values['id'], 0);
  Exec('DELETE FROM chat_bridge_channels WHERE bridge_id = :b', [Id]);
  Exec('DELETE FROM chat_bridges WHERE id = :b', [Id]);
  Changed;
  SendText(AResponse, 200, 'Removed. The channels here stay, with what was said in them.');
end;

{ Who sees a relayed channel: everyone, or only whoever is asked in. }
procedure OpenRoom(const Room: TRoom; Open: boolean; const Me: TMember);
begin
  if Open = not Room.Private then
    Exit;
  Exec('UPDATE rooms SET private = :p WHERE id = :r', [Ord(not Open), Room.Id]);
  if Open then
    // everyone follows a new public channel; they can leave it
    Exec(SqlInsertIgnoreSelect('follows', 'user_id, room_id, last_read_id', 'SELECT u.id, r.id, r.last_message_id FROM users u, rooms r WHERE r.id = :r'), [Room.Id])
  else
    // following a private channel is being in it
    Exec('DELETE FROM follows WHERE room_id = :r AND user_id <> :u', [Room.Id, Me.Id]);
end;

{ POST /api/admin/bridge/channel  bridge, id (0 for a new one), remote,
  room, open (1: everyone here may read it).  Saving one the relay was put
  out of lets it try again. }
procedure SaveBridgeChannel(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
  Id, Bridge, RoomId: integer;
  Remote, Slug: string;
  Open: boolean;
  Room: TRoom;
begin
  if not NeedPermission(ARequest, AResponse, 'manage-bridges', Me) then
    Exit;
  with ARequest.ContentFields do
  begin
    Id := StrToIntDef(Values['id'], 0);
    Bridge := StrToIntDef(Values['bridge'], 0);
    Remote := LowerCase(Trim(Values['remote']));
    Slug := LowerCase(Trim(Values['room']).TrimLeft(['#']));
    Open := Values['open'] = '1';
  end;
  if Id > 0 then
  begin
    RoomId := IntValue('SELECT room_id FROM chat_bridge_channels WHERE id = :i', [Id]);
    Room := RoomById(RoomId);
    if Room.Id = 0 then
    begin
      SendText(AResponse, 404, 'That channel no longer exists.');
      Exit;
    end;
    OpenRoom(Room, Open, Me);
    Exec('UPDATE chat_bridge_channels SET held = '''' WHERE id = :i', [Id]);
    Follow(Me.Id, RoomId);
    Changed;
    SendText(AResponse, 200, 'Saved.');
    Exit;
  end;
  Room := FindRoom(Slug);
  if IntValue('SELECT COUNT(*) FROM chat_bridges WHERE id = :b', [Bridge]) = 0 then
    SendText(AResponse, 404, 'That network no longer exists.')
  else if not Remote.StartsWith('#') or (Length(Remote) < 2) or (Length(Remote) > 80) or not Only(Remote, [#33..#43, #45..#126]) then
    SendText(AResponse, 400, 'The name of an IRC channel starts with # and has no spaces.')
  else if not ValidSlug(Slug) then
    SendText(AResponse, 400, 'A channel name is 2 to 40 lowercase letters, digits or hyphens.')
  else if IntValue('SELECT COUNT(*) FROM chat_bridge_channels c JOIN rooms r ON r.id = c.room_id WHERE c.bridge_id = :b AND c.remote = :m', [Bridge, Remote]) > 0 then
    SendText(AResponse, 409, Remote + ' has a channel here already.')
  else if (Room.Id > 0) and (IntValue('SELECT COUNT(*) FROM chat_bridge_channels WHERE room_id = :r', [Room.Id]) > 0) then
    SendText(AResponse, 409, '#' + Slug + ' has a channel there already.')
  // members' own words are not mixed with a relay's
  else if (Room.Id > 0) and (Room.Bridge = '') and ((Room.Kind <> 'channel') or Room.Private or
    (IntValue('SELECT COUNT(*) FROM messages WHERE room_id = :r', [Room.Id]) > 0)) then
    SendText(AResponse, 409, '#' + Slug + ' is in use here. Choose a new name, or a public channel nobody has written in.')
  else
  begin
    if Room.Id = 0 then
      Room := RoomById(CreateRoom(Slug, 'channel', Slug, '', Me.Id, 'closed', not Open));
    Exec('UPDATE rooms SET bridge = ''irc'', post_policy = ''closed'', archived = 0 WHERE id = :r', [Room.Id]);
    // a new room is made as asked, but nobody follows it yet
    Room.Private := Open;
    OpenRoom(Room, Open, Me);
    Follow(Me.Id, Room.Id);
    Exec('INSERT INTO chat_bridge_channels (bridge_id, remote, room_id) VALUES (:b, :m, :r)', [Bridge, Remote, Room.Id]);
    RingRoom(RoomById(Room.Id));
    Changed;
    SendText(AResponse, 200, 'Saved.');
  end;
end;

{ POST /api/admin/bridge/channel/delete  id.  The channel here stays. }
procedure DeleteBridgeChannel(ARequest: TRequest; AResponse: TResponse);
var
  Me: TMember;
begin
  if not NeedPermission(ARequest, AResponse, 'manage-bridges', Me) then
    Exit;
  Exec('DELETE FROM chat_bridge_channels WHERE id = :i', [StrToIntDef(ARequest.ContentFields.Values['id'], 0)]);
  Changed;
  SendText(AResponse, 200, 'Removed. The channel here stays, with what was said in it.');
end;

initialization
  InitCriticalSection(Lock);
  Running := TStringList.Create;
  States := TStringList.Create;
  Present := TStringList.Create(True);
  RegisterTable('CREATE TABLE IF NOT EXISTS chat_bridges (' + ' id INT AUTO_INCREMENT PRIMARY KEY,' + ' name VARCHAR(40) NOT NULL,' +
    ' host VARCHAR(190) NOT NULL,' + ' port INT NOT NULL,' + ' nick VARCHAR(30) NOT NULL,' + ' password VARCHAR(200) NOT NULL DEFAULT '''',' +
    ' active TINYINT NOT NULL DEFAULT 0' + ') CHARACTER SET utf8mb4');
  RegisterTable('CREATE TABLE IF NOT EXISTS chat_bridge_channels (' + ' id INT AUTO_INCREMENT PRIMARY KEY,' + ' bridge_id INT NOT NULL,' +
    ' remote VARCHAR(80) NOT NULL,' + ' room_id INT NOT NULL,' + ' held VARCHAR(200) NOT NULL DEFAULT '''',' + ' INDEX (bridge_id), INDEX (room_id)' +
    ') CHARACTER SET utf8mb4');
  RegisterPermission('manage-bridges', 'Show channels of an IRC network here', 'admin');
  RegisterAdminRoute('/api/admin/bridges', 'manage-bridges');
  RegisterAdminRoute('/api/admin/bridge', 'manage-bridges');
  RegisterAdminRoute('/api/admin/bridge/delete', 'manage-bridges');
  RegisterAdminRoute('/api/admin/bridge/channel', 'manage-bridges');
  RegisterAdminRoute('/api/admin/bridge/channel/delete', 'manage-bridges');
  RegisterPartPaths('chat', ['/api/admin/bridges', '/api/admin/bridge']);
  RegisterPartStart('chat', @StartLinks);
  RegisterAfterRestore(@StartAgain);
  {$ifndef CGI}
  RegisterChore(@StartLinks, 1);
  {$endif}
  HTTPRouter.RegisterRoute('/api/room/people', rmGet, @ShowPeople);
  HTTPRouter.RegisterRoute('/api/admin/bridges', rmGet, @ShowBridges);
  HTTPRouter.RegisterRoute('/api/admin/bridge', rmPost, @SaveBridge);
  HTTPRouter.RegisterRoute('/api/admin/bridge/delete', rmPost, @DeleteBridge);
  HTTPRouter.RegisterRoute('/api/admin/bridge/channel', rmPost, @SaveBridgeChannel);
  HTTPRouter.RegisterRoute('/api/admin/bridge/channel/delete', rmPost, @DeleteBridgeChannel);
end.
