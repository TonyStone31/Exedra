unit MyIrcLinks;

{ The connections of My IRC.  One thread reads and writes them all; a
  short-lived thread opens each one, and one queue for a host keeps time
  between two of them, so a restart does not look like an attack.  What is
  said goes to the tables in one transaction a round, and then to the
  member's open pages.  Without the database the connections stay. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

{ Reads which networks should be connected, and opens or ends connections
  to match.  Every minute, and after a change on the page. }
procedure SyncLinks;
{ After a restore: every number may mean something else now.  What was not
  saved yet is dropped, and all connections are made again. }
procedure StartAgain;
{ A network that is gone or changed: its connection ends, and a new one
  opens when it is still wanted. }
procedure EndLink(NetworkId: integer; const Farewell: string = '');
{ The same for all of a member's. }
procedure EndLinksOf(UserId: integer);
function LinkReady(NetworkId: integer): boolean;
{ How many lines wait for their turn. }
function LinesWaiting(NetworkId: integer): integer;
{ Sends lines, in their turn; False when there is no connection. }
function SendLines(NetworkId: integer; const Lines: array of string): boolean;
{ How a connection stands: state, words, the nick in use, the account. }
procedure LinkState(NetworkId: integer; out State, Words, Me, Account: string);
function ChannelState(NetworkId: integer; const Name: string; out Problem: string): boolean;
function PeopleIn(NetworkId: integer; const Name: string): TJSONArray;
{ The bytes a message to Target may have on this connection. }
function RoomFor(NetworkId: integer; const Verb, Target: string): integer;
{ The answers to a command typed in this buffer are shown there. }
procedure AnswerIn(NetworkId, BufferId: integer);
{ The member named the nick they want from now on, until the next connection. }
procedure WantNick(NetworkId: integer; const Nick: string);
procedure SetAway(NetworkId: integer; const Words: string);
procedure IgnoresChanged(NetworkId: integer);
{ Asks the network where Nick comes from and then sets Mode (+b, -b, +q or
  -q) for that address, and with Kick puts them out.  False when the network
  is not connected. }
function SetByHost(NetworkId: integer; const Chan, Nick, Mode, Why: string; Kick: boolean): boolean;
{ The network lets a channel's operators silence one person (+q). }
function KnowsQuiet(NetworkId: integer): boolean;
{ Asks for the list of who is banned (b) or quieted (q) in a channel, to be
  read with MaskList. False when the network is not connected. }
function AskMasks(NetworkId: integer; const Chan, Mode: string): boolean;
{ What came of it so far: state (waiting, done or none), problem, operator,
  quiets and items, each with mask, by and at. }
function MaskList(NetworkId: integer; const Chan, Mode: string): TJSONObject;
{ The member closed the channel's window: what comes from it is dropped. }
procedure ForgetChannel(NetworkId: integer; const Name: string);

{ A line kept and shown: At in seconds since 1970. }
procedure KeepLine(UserId, BufferId: integer; At: int64; const Kind, Nick, Text: string; Self, Mention: boolean);
function LineJson(Id: integer; At: int64; const Kind, Nick, Text: string; Self, Mention: boolean): TJSONObject;
{ The buffer by that name, made when it is missing. }
function BufferFor(NetworkId: integer; const Kind, Name: string): integer;
procedure RingList(UserId: integer);

var
  { Set by MyIrcCerts: the certificate and key a network is signed in
    with, both as PEM.  False when it has none. }
  LoginCertificate: function(NetworkId: integer; out Certificate, Key: TBytes): boolean = nil;

implementation

uses
  Math, DateUtils, Variants, httpdefs, sockets, ssockets, sslbase,
  SiteDb, SiteSql, SiteUsers, SiteRoles, SiteParts, SiteBell, SiteGuard, SiteFetch, SiteNotices, SiteTls, ChatBridge, MyIrcWords;

const
  QuietAfter = 180000;     // milliseconds without a word before asking
  GoneAfter = 90000;       // and without an answer to that
  Burst = 5;               // lines sent at once; then one every two seconds
  LongestWait = 600;       // seconds between tries when a network is away
  MostNames = 5000;        // people kept of one channel
  MostAway = 20000;        // names of people away kept of one network
  MostAsked = 1500;        // people in a channel whose being away is asked for
  MostQueries = 100;       // conversations others can open with one member
  MostOpening = 8;         // connections being opened at a time
  MostMasks = 1000;        // bans kept of one list
  MostAtOnce = 5000;       // lines of one network kept in one go
  MostKept = 50000;        // lines waiting for the database, of everyone
  MostLines = 100;         // lines of one network handled in one round
  MostLine = 8704;         // bytes: 8191 of tags and 512 of IRC, as the standard has it
  MostText = 2000;         // bytes kept of what one line says
  MostToSend = 2000;       // lines of one network waiting for their turn
  MostWaiting = 1000000;   // bytes of one network waiting for the database
  LateAfter = 900;         // seconds; an older message does not notify

type
  TPerson = class
    Name: string;
    Rank: integer;         // 2 an operator, 1 with a voice
  end;

  TChannel = class
    Name, Problem: string;
    BufferId: integer;
    Joined, NeedsLogin, Gathering, Changed: boolean;
    AwayAsked: boolean;    // who of them is away was asked since the member came
    Told: QWord;           // when the pages were told who is there
    People: TStringList;   // by folded name
    constructor Create;
    destructor Destroy; override;
  end;

  { A line on its way to the table }
  TKept = record
    UserId, BufferId, Id: integer;
    At: int64;
    Kind, Nick, Text: string;
    Self, Mention: boolean;
  end;

  TKepts = array of TKept;

  { What to do once the network has said where Nick comes from }
  THostAsk = record
    Chan, Nick, Mode, Why: string;
    Kick: boolean;
  end;

  TLink = class
    Id, UserId, Port: integer;
    Host, Nick, Alt, RealName, Name: string;
    State, Words, Me, Account: string;
    Sock: TInetSocket;
    NeedJoin, NoLogin, Opening, Gone, Registered, TriedAlt, Regain, ByCert: boolean;
    Stop: string;          // why it is not tried again until the member changes something
    Farewell: string;
    Buffer, OpenProblem: string;
    Abilities: string;     // what the network offers of what is asked for
    Channels: TStringList; // by folded name
    Ignored: TStringList;
    Outgoing: TStringList;
    Tokens, Allowed: double;
    GoneAt, AllowedAt, Refilled, Heard, Asked, RetryAt, OpenedAt, NickAt, AwayAt, HereAt, VersionAt, PingAt, AnswerUntil: QWord;
    Partial, Errors, Scanned, Fails, ServerBuffer, AnswerBuffer: integer;
    Want: string;          // the nick wanted on this connection
    AwayWords: string;     // typed by the member
    AutoAway: boolean;
    Listed: TStringList;   // channels of /list while they come in
    AwayNicks: TStringList;  // folded names of those who are away
    WhoOf: string;         // the channel, folded, asked about with WHO just now
    WhoAt: QWord;
    HostAsks: array of THostAsk;
    HasQuiet: boolean;
    MaskChan, MaskMode, MaskProblem: string;  // the list of bans asked for last, its channel folded
    MaskAt: QWord;
    MaskDone: boolean;
    Masks: TJSONArray;
    constructor Create(AId: integer);
    destructor Destroy; override;
    procedure NowAway(const Who: string; IsAway: boolean);
    procedure AskAway;
    function SameAs(Other: TLink): boolean;
    procedure Raw(const Line: string);
    procedure Queue(const Line: string; First: boolean = False);
    procedure SendQueued;
    function Channel(const AName: string; Make: boolean = False): TChannel;
    procedure Keep(BufferId: integer; const Kind, ANick, Text: string; Own: boolean = False; Mention: boolean = False; At: int64 = 0);
    procedure Info(const Text: string; const Kind: string = 'info');
    procedure Answer(const Text: string; const Kind: string = 'info'; const About: string = '');
    procedure Stand(const AState, AWords: string);
    procedure Handle(const Line: string);
    procedure Message(const Verb, Who, Target, Text: string; At: int64);
    procedure Names(C: TChannel; const List: string);
    procedure Coming(const Who, AChannel: string);
    procedure Leaving(const Who, Kind, AChannel, Text: string);
    procedure Renamed(const Who, NewNick: string);
    function GotHosts(const List: string): boolean;
    function GotMask(const Verb: string; const P: TStringArray): boolean;
    procedure MaskRefused(const Chan, Text: string);
    procedure TellUnsent;
    procedure Welcome;
    procedure JoinWanted;
    procedure Refused(const AChannel, Text, Code: string);
    procedure NickTaken;
    procedure Lost(const Why: string);
    procedure Fill;
    function NextLine: string;
    procedure ReadSome;
    procedure HoldOn;
    procedure Look;
  end;

  { The thread that looks after every connection }
  TKeeper = class(TThread)
  protected
    procedure Execute; override;
  end;

  { Opens one connection }
  TOpener = class(TThread)
  private
    Link: TLink;
    Host: string;
    Port, NetworkId: integer;
    ByCert, NoLogin: boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(ALink: TLink);
  end;

  { TLS to a public address only }
  TIrcTls = class(TSiteTlsHandler)
  public
    Reached: boolean;
    function Connect: boolean; override;
  end;

  { The connection cannot go on; any other error costs one line of it }
  EIrc = class(Exception);
  { Nor is it tried again until the member changes something }
  EStop = class(EIrc);

var
  Lock: TRTLCriticalSection;   // Links and all in them
  KeptLock: TRTLCriticalSection;
  SyncLock: TRTLCriticalSection;  // one SyncLinks at a time; taken before Lock
  Links: TList;
  Keeper: TKeeper = nil;
  Kept: TKepts;
  Leavers: TStringList;        // members whose connections end, by id
  Era: integer = 0;            // goes up with a restore: what was read before it is void
  Turns: TStringList;          // host=the time its next connection may open
  Refusals: TStringList;       // host=connections in a row that did not get in
  Opening: integer = 0;
  Started: QWord = 0;
  SaidAt: QWord = 0;
  SyncSoon: boolean = False;

function LocalAllowed: boolean;
begin
  Result := Assigned(Config) and Config.ReadBool('myirc', 'allow_local', False);
end;

function TIrcTls.Connect: boolean;
var
  Addr: TInetSockAddr;
  Len: TSockLen;
begin
  if not LocalAllowed then
  begin
    FillChar(Addr, SizeOf(Addr), 0);
    Len := SizeOf(Addr);
    if (fpGetPeerName(Socket.Handle, @Addr, @Len) <> 0) or (Addr.sin_family <> AF_INET) or not PublicV4(NetAddrToStr(Addr.sin_addr)) then
      raise Exception.Create('A private address.');
  end;
  Reached := True;
  Result := inherited Connect;
end;

constructor TChannel.Create;
begin
  People := TStringList.Create;
  People.Sorted := True;
  People.CaseSensitive := True;
  People.Duplicates := dupIgnore;
  People.OwnsObjects := True;
end;

destructor TChannel.Destroy;
begin
  People.Free;
  inherited Destroy;
end;

{ ------------------------------------------------------------ what is kept }

function LineJson(Id: integer; At: int64; const Kind, Nick, Text: string; Self, Mention: boolean): TJSONObject;
begin
  Result := TJSONObject.Create(['id', Id, 'at', UnixToIso(At), 'kind', Kind, 'nick', Nick, 'text', Text, 'self', Self, 'mention', Mention]);
end;

procedure RingList(UserId: integer);
begin
  RingUser(UserId, '{"t":"irc","do":"list"}');
end;

{ Lines that count as unread }
function Counts(const Kind: string): boolean;
begin
  Result := (Kind = 'msg') or (Kind = 'action') or (Kind = 'notice');
end;

procedure TellPages(const L: TKept);
var
  Note: TJSONObject;
  Unread, Mentions: integer;
begin
  if L.Id = 0 then
    Exit;
  Unread := 0;
  Mentions := 0;
  with Query('SELECT unread, mentions FROM irc_buffers WHERE id = :b', [L.BufferId]) do
  try
    if EOF then
      Exit;
    Unread := Fields[0].AsInteger;
    Mentions := Fields[1].AsInteger;
  finally
    Free;
  end;
  Note := TJSONObject.Create(['t', 'irc', 'do', 'line', 'buffer', L.BufferId, 'unread', Unread, 'mentions', Mentions]);
  try
    Note.Add('line', LineJson(L.Id, L.At, L.Kind, L.Nick, L.Text, L.Self, L.Mention));
    RingUser(L.UserId, Note.AsJSON);
  finally
    Note.Free;
  end;
end;

{ Puts lines in the table.  Theirs is the caller's transaction. }
procedure StoreLine(var L: TKept);
var
  Counted: integer;
begin
  L.Id := 0;
  // the member may have closed the window meanwhile
  if IntValue('SELECT COUNT(*) FROM irc_buffers b JOIN irc_networks n ON n.id = b.network_id WHERE b.id = :b AND n.user_id = :u', [L.BufferId, L.UserId]) = 0 then
    Exit;
  Exec('INSERT INTO irc_lines (buffer_id, at_unix, kind, nick, body, self, mention) VALUES (:b, :t, :k, :n, :x, :s, :m)',
    [L.BufferId, L.At, L.Kind, L.Nick, L.Text, Ord(L.Self), Ord(L.Mention)]);
  L.Id := LastId;
  // being put out or invited counts too: those are marked as a mention
  Counted := Ord((Counts(L.Kind) or L.Mention) and not L.Self);
  Exec('UPDATE irc_buffers SET last_id = :l, unread = unread + :u, mentions = mentions + :m WHERE id = :b',
    [L.Id, Counted, Ord(L.Mention and (Counted = 1)), L.BufferId]);
end;

procedure TellElsewhere(const L: TKept);
var
  Window, Kind: string;
begin
  if (L.Id = 0) or not L.Mention or L.Self or (UnixNow - L.At > LateAfter) or UserIsLive(L.UserId) then
    Exit;
  with Query('SELECT name, kind FROM irc_buffers WHERE id = :b AND muted = 0', [L.BufferId]) do
  try
    if EOF then
      Exit;
    Window := Fields[0].AsString;
    Kind := Fields[1].AsString;
  finally
    Free;
  end;
  if L.Kind = 'kick' then
    ReplaceNotice(L.UserId, 'irc', 'irc-' + IntToStr(L.BufferId), NoticeCut(L.Nick + ' removed you from ' + Window + ' on IRC', 200),
      '/my-irc?b=' + IntToStr(L.BufferId))
  else if Kind = 'server' then
    ReplaceNotice(L.UserId, 'irc', 'irc-' + IntToStr(L.BufferId), NoticeCut(L.Nick + ' ' + L.Text, 200), '/my-irc?b=' + IntToStr(L.BufferId))
  else if Kind = 'query' then
    ReplaceNotice(L.UserId, 'irc', 'irc-' + IntToStr(L.BufferId), NoticeCut(L.Nick + ' wrote to you on IRC', 200), '/my-irc?b=' + IntToStr(L.BufferId))
  else
    ReplaceNotice(L.UserId, 'irc', 'irc-' + IntToStr(L.BufferId), NoticeCut(L.Nick + ' mentioned you in ' + Window + ' on IRC', 200),
      '/my-irc?b=' + IntToStr(L.BufferId));
end;

procedure KeepLine(UserId, BufferId: integer; At: int64; const Kind, Nick, Text: string; Self, Mention: boolean);
var
  L: TKept;
begin
  L := Default(TKept);
  L.UserId := UserId;
  L.BufferId := BufferId;
  L.At := At;
  L.Kind := Kind;
  L.Nick := CutText(Nick, 60);
  L.Text := Text;
  L.Self := Self;
  L.Mention := Mention;
  StoreLine(L);
  TellPages(L);
end;

function DatabaseAnswers: boolean;
begin
  Result := False;
  try
    DoneConnection;
    CheckConnection;
    IntValue('SELECT COUNT(*) FROM irc_networks', []);
    Result := True;
  except
  end;
end;

{ What came in since the last round, in one transaction.  When the
  database refuses, it is tried again next round; past 20,000 lines the
  oldest go, so that a full disk does not take the memory too. }
procedure StoreKept;
var
  Batch: TKepts;
  I, From, Tries: integer;
  Alone: boolean;
begin
  EnterCriticalSection(KeptLock);
  try
    if (Length(Kept) = 0) or Restoring then
      Exit;
    Batch := Copy(Kept, 0, Min(Length(Kept), 500));
    Delete(Kept, 0, Length(Batch));
    From := Era;
  finally
    LeaveCriticalSection(KeptLock);
  end;
  CheckConnection;
  Alone := False;
  try
    Exec('START TRANSACTION', []);
    for I := 0 to High(Batch) do
      StoreLine(Batch[I]);
    Exec('COMMIT', []);
  except
    on E: Exception do
    begin
      Log('My IRC: lines not saved together: ' + E.Message);
      try
        Exec('ROLLBACK', []);
      except
      end;
      Alone := True;
    end;
  end;
  if Alone then
  begin
    DoneConnection;
    try
      // no database at all: everything waits for it
      CheckConnection;
      IntValue('SELECT COUNT(*) FROM irc_networks', []);
    except
      EnterCriticalSection(KeptLock);
      try
        if From = Era then
          Kept := Concat(Batch, Kept);
      finally
        LeaveCriticalSection(KeptLock);
      end;
      raise;
    end;
    // one by one: a line the database does not take is lost alone
    Tries := 0;
    I := 0;
    while I <= High(Batch) do
    try
      // a restore began: what was not saved is void
      if Restoring or (From <> Era) then
      begin
        SetLength(Batch, I);
        Break;
      end;
      Exec('START TRANSACTION', []);
      StoreLine(Batch[I]);
      Exec('COMMIT', []);
      Inc(I);
      Tries := 0;
    except
      on E: Exception do
      begin
        Batch[I].Id := 0;
        try
          Exec('ROLLBACK', []);
        except
        end;
        if DatabaseAnswers then
        begin
          // once more, in case it was away for a moment only
          Inc(Tries);
          if Tries < 2 then
            Continue;
          Log('My IRC: a line was not saved: ' + E.Message);
          Inc(I);
          Tries := 0;
        end
        else
        begin
          // away again: this one and the rest wait
          EnterCriticalSection(KeptLock);
          try
            if From = Era then
              Kept := Concat(Copy(Batch, I, Length(Batch)), Kept);
          finally
            LeaveCriticalSection(KeptLock);
          end;
          SetLength(Batch, I);
        end;
      end;
    end;
  end;
  for I := 0 to High(Batch) do
  try
    TellPages(Batch[I]);
    TellElsewhere(Batch[I]);
  except
    on E: Exception do
      Log('My IRC: ' + E.Message);
  end;
end;

function BufferFor(NetworkId: integer; const Kind, Name: string): integer;
begin
  Result := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND fold = :f AND kind = :k', [NetworkId, FoldName(CutText(Name, 80)), Kind]);
  if Result = 0 then
  begin
    Exec('INSERT INTO irc_buffers (network_id, kind, name, fold, wanted, chan_key, topic) VALUES (:n, :k, :a, :f, :w, :y, :t)',
      [NetworkId, Kind, CutText(Name, 80), FoldName(CutText(Name, 80)), Ord(Kind = 'channel'), '', '']);
    Result := LastId;
  end;
end;

{ ----------------------------------------------------- manners with a host }

function Gap: QWord;
begin
  Result := QWord(EnsureRange(SettingInt('irc_connect_gap', 5), 1, 600)) * 1000;
end;

{ A connection that did not get in: when it goes on, all members of this
  host wait longer, since to the network they are one address. }
procedure HostRefused(const Host: string; AtLeast: integer);
var
  Times, Wait: integer;
  Until_: QWord;
begin
  Times := StrToIntDef(Refusals.Values[Host], 0) + 1;
  Refusals.Values[Host] := IntToStr(Times);
  if (Times < 3) and (AtLeast = 0) then
    Exit;
  Wait := Max(AtLeast, Min(LongestWait, 10 shl EnsureRange(Times - 3, 0, 6)));
  Until_ := GetTickCount64 + QWord(Wait) * 1000;
  if Until_ > StrToQWordDef(Turns.Values[Host], 0) then
    Turns.Values[Host] := UIntToStr(Until_);
end;

procedure HostAnswered(const Host: string);
begin
  Refusals.Values[Host] := '0';
end;

{ -------------------------------------------------------------- one network }

constructor TLink.Create(AId: integer);
begin
  Id := AId;
  Channels := TStringList.Create;
  Channels.OwnsObjects := True;
  Channels.CaseSensitive := True;
  Ignored := TStringList.Create;
  Outgoing := TStringList.Create;
  Listed := TStringList.Create;
  Masks := TJSONArray.Create;
  AwayNicks := TStringList.Create;
  AwayNicks.CaseSensitive := True;
  AwayNicks.Sorted := True;
  State := 'queued';
  Allowed := MostAtOnce;
  AllowedAt := GetTickCount64;
end;

destructor TLink.Destroy;
begin
  Sock.Free;
  Channels.Free;
  Ignored.Free;
  Outgoing.Free;
  Listed.Free;
  Masks.Free;
  AwayNicks.Free;
  inherited Destroy;
end;

function TLink.SameAs(Other: TLink): boolean;
begin
  Result := (Id = Other.Id) and (UserId = Other.UserId) and (Host = Other.Host) and (Port = Other.Port) and (Nick = Other.Nick) and (Alt = Other.Alt) and
    (RealName = Other.RealName) and (ServerBuffer = Other.ServerBuffer);
end;

{ Out at once.  A line break in it would start a command of its own. }
procedure TLink.Raw(const Line: string);
var
  S: string;
begin
  S := OneLine(Line);
  if Length(S) > 510 then
    SetLength(S, 510);
  S := S + #13#10;
  Sock.IOTimeout := 500;
  try
    if Sock.Write(S[1], Length(S)) <> Length(S) then
      raise EIrc.Create('The connection was lost.');
    Sock.IOTimeout := 200;
  except
    on E: Exception do
      raise EIrc.Create('The connection was lost.');
  end;
end;

procedure TLink.Queue(const Line: string; First: boolean);
begin
  if Outgoing.Count > MostToSend then
    Exit;
  if First then
    Outgoing.Insert(0, Line)
  else
    Outgoing.Add(Line);
end;

procedure TLink.SendQueued;
var
  Now: QWord;
begin
  Now := GetTickCount64;
  Tokens := Min(Burst, Tokens + (Now - Refilled) / 2000);
  Refilled := Now;
  while (Outgoing.Count > 0) and (Tokens >= 1) do
  begin
    Raw(Outgoing[0]);
    Outgoing.Delete(0);
    Tokens := Tokens - 1;
  end;
end;

function TLink.Channel(const AName: string; Make: boolean): TChannel;
var
  I: integer;
begin
  Result := nil;
  I := Channels.IndexOf(FoldName(AName));
  if I >= 0 then
    Result := TChannel(Channels.Objects[I])
  else if Make then
  begin
    Result := TChannel.Create;
    Result.Name := AName;
    Channels.AddObject(FoldName(AName), Result);
    Result.BufferId := BufferFor(Id, 'channel', AName);
  end;
end;

procedure TLink.Keep(BufferId: integer; const Kind, ANick, Text: string; Own: boolean; Mention: boolean; At: int64);
var
  N: integer;
begin
  if BufferId = 0 then
    Exit;
  if At = 0 then
    At := UnixNow;
  // a flood: what is above twenty lines a second, after the first thousands, is left out
  Allowed := Min(MostAtOnce, Allowed + (GetTickCount64 - AllowedAt) / 50);
  AllowedAt := GetTickCount64;
  if Allowed < 1 then
    Exit;
  Allowed := Allowed - 1;
  EnterCriticalSection(KeptLock);
  try
    N := Length(Kept);
    // without a database for long: the oldest go
    if N >= MostKept then
    begin
      Delete(Kept, 0, 1000);
      N := Length(Kept);
    end;
    SetLength(Kept, N + 1);
    Kept[N] := Default(TKept);
    Kept[N].UserId := UserId;
    Kept[N].BufferId := BufferId;
    Kept[N].At := Min(At, UnixNow);
    Kept[N].Kind := Kind;
    Kept[N].Nick := CutText(CleanIrc(ANick), 60);
    Kept[N].Text := CutText(CleanIrc(Text), MostText);
    Kept[N].Self := Own;
    Kept[N].Mention := Mention;
  finally
    LeaveCriticalSection(KeptLock);
  end;
end;

procedure TLink.Info(const Text: string; const Kind: string);
begin
  Keep(ServerBuffer, Kind, '', Text);
end;

{ Where the member asked, for half a minute after asking }
procedure TLink.Answer(const Text: string; const Kind: string; const About: string);
begin
  if (AnswerBuffer > 0) and (GetTickCount64 < AnswerUntil) then
    Keep(AnswerBuffer, Kind, About, Text)
  else
    Keep(ServerBuffer, Kind, About, Text);
end;

procedure TLink.Stand(const AState, AWords: string);
begin
  if (State = AState) and (Words = AWords) then
    Exit;
  State := AState;
  Words := AWords;
  RingList(UserId);
end;

procedure TLink.Lost(const Why: string);
var
  Word: string;
  I, Wait, AtLeast: integer;
  C: TChannel;
begin
  AtLeast := 0;
  // turned away for good measure: a network that bans is not to be knocked at
  for Word in ['k-line', 'kill line', 'banned', 'too many', 'throttle'] do
    if Pos(Word, LowerCase(Why)) > 0 then
      AtLeast := LongestWait;
  if not Registered and (Stop = '') then
    HostRefused(Host, AtLeast);
  FreeAndNil(Sock);
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    C.Joined := False;
    C.People.Clear;
    C.Gathering := False;
  end;
  TellUnsent;
  Outgoing.Clear;
  HostAsks := nil;
  AwayNicks.Clear;
  WhoOf := '';
  Buffer := '';
  Account := '';
  if Registered then
    Info(Why);
  Registered := False;
  if Gone then
    Exit;
  if Stop <> '' then
  begin
    Stand('waiting', Stop);
    Exit;
  end;
  if (OpenedAt > 0) and (GetTickCount64 - OpenedAt > 300000) then
    Fails := 0;
  OpenedAt := 0;
  Inc(Fails);
  Wait := Min(LongestWait, 10 shl Min(Fails - 1, 6));
  if AtLeast > 0 then
    Wait := 1800;
  RetryAt := GetTickCount64 + QWord(Wait) * 1000;
  Stand('waiting', Why);
end;

{ Words still waiting for their turn when the connection ends are in the
  window already, as if they had been sent: says there that they were not }
procedure TLink.TellUnsent;
var
  Line, Target: string;
  Told: TStringList;
  I, B: integer;
begin
  Told := TStringList.Create;
  try
    for Line in Outgoing do
      if Line.StartsWith('PRIVMSG ') or Line.StartsWith('NOTICE ') then
      begin
        Target := FoldName(Line.Split([' '])[1]);
        I := Told.IndexOf(Target);
        if I < 0 then
          I := Told.AddObject(Target, nil);
        Told.Objects[I] := TObject(PtrInt(Told.Objects[I]) + 1);
      end;
    for I := 0 to Told.Count - 1 do
    begin
      B := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND fold = :f', [Id, Told[I]]);
      if B > 0 then
        if PtrInt(Told.Objects[I]) = 1 then
          Keep(B, 'error', '', 'The connection ended before your last line was sent.')
        else
          Keep(B, 'error', '', Format('The connection ended before your last %d lines were sent.', [PtrInt(Told.Objects[I])]));
    end;
  finally
    Told.Free;
  end;
end;

{ The answer to SetByHost, in the order asked: nick=+user@host for them and
  for the member.  False when it answers something else. }
function TLink.GotHosts(const List: string): boolean;
var
  Entry, Who, From, Theirs, Mine, Mask: string;
  A: THostAsk;
begin
  Theirs := '';
  Mine := '';
  if Length(HostAsks) = 0 then
    Exit(False);
  A := HostAsks[0];
  for Entry in List.Split([' '], TStringSplitOptions.ExcludeEmpty) do
  begin
    Who := FoldName(Copy(Entry, 1, Pos('=', Entry) - 1).TrimRight(['*']));
    From := Copy(Entry, Pos('=', Entry) + 2, MaxInt);
    if Pos('@', From) = 0 then
      Continue;
    if Who = FoldName(A.Nick) then
      Theirs := From;
    if Who = FoldName(Me) then
      Mine := From;
  end;
  if Mine = '' then
    Exit(False);
  Delete(HostAsks, 0, 1);
  Result := True;
  Mask := A.Nick + '!*@*';
  if Theirs <> '' then
  begin
    Mask := '*!*@' + Copy(Theirs, Pos('@', Theirs) + 1, MaxInt);
    // everyone here comes from this server's address: only the one meant
    if Copy(Theirs, Pos('@', Theirs), MaxInt) = Copy(Mine, Pos('@', Mine), MaxInt) then
      Mask := '*!' + Theirs;
    // it may have been set for the nick alone
    if A.Mode[1] = '-' then
      Mask := Mask + ' ' + A.Nick + '!*@*';
  end;
  if Pos(' ', Mask) > 0 then
    Queue('MODE ' + A.Chan + ' ' + A.Mode + A.Mode[2] + ' ' + Mask)
  else
    Queue('MODE ' + A.Chan + ' ' + A.Mode + ' ' + Mask);
  if A.Kick then
    Queue('KICK ' + A.Chan + ' ' + A.Nick + ' :' + A.Why);
end;

{ The wanted nick is someone else's just now }
{ A line of the list a page asked for, or its end; any other is for the window }
function TLink.GotMask(const Verb: string; const P: TStringArray): boolean;
var
  First, Seconds: integer;
  By: string;
begin
  Result := False;
  if MaskDone or (MaskChan = '') or (Length(P) < 2) or (FoldName(P[1]) <> MaskChan) then
    Exit;
  // the list of quiets names its mode before the mask
  First := 2;
  if (Verb = '728') or (Verb = '729') then
    First := 3;
  if (First = 3) <> (MaskMode = 'q') then
    Exit;
  Result := True;
  if (Verb = '368') or (Verb = '729') then
  begin
    MaskDone := True;
    Exit;
  end;
  if (Length(P) <= First) or (Masks.Count >= MostMasks) then
    Exit;
  By := '';
  Seconds := 0;
  if Length(P) > First + 1 then
    By := CutText(CleanIrc(Copy(P[First + 1], 1, Pos('!', P[First + 1] + '!') - 1)), 60);
  if Length(P) > First + 2 then
    Seconds := StrToIntDef(P[First + 2], 0);
  By := Trim(By);
  Masks.Add(TJSONObject.Create(['mask', CutText(CleanIrc(P[First]), 300), 'by', By, 'at', '']));
  if Seconds > 0 then
    Masks.Objects[Masks.Count - 1].Strings['at'] := UnixToIso(Seconds);
end;

procedure TLink.MaskRefused(const Chan, Text: string);
begin
  if not MaskDone and (MaskChan <> '') and (FoldName(Chan) = MaskChan) then
  begin
    MaskProblem := Text;
    // a list may still come: taking a ban off was refused, reading them was not
    MaskAt := GetTickCount64;
  end;
end;

procedure TLink.NickTaken;
begin
  if Registered then
  begin
    // one of the tries to get it back
    if GetTickCount64 - NickAt > 5000 then
      Answer('That nick is in use.', 'error');
    Exit;
  end;
  if (Alt <> '') and not TriedAlt and (FoldName(Alt) <> FoldName(Nick)) then
  begin
    TriedAlt := True;
    Me := Alt;
    Raw('NICK ' + Alt);
    Exit;
  end;
  if Fails < 10 then
    RetryAt := GetTickCount64 + 30000
  else
    RetryAt := GetTickCount64 + 300000;
  Inc(Fails);
  FreeAndNil(Sock);
  Buffer := '';
  if Alt = '' then
    Stand('waiting', 'The nick ' + Nick + ' is in use. Waiting for it; a fallback nick would let you in now.')
  else
    Stand('waiting', 'The nicks ' + Nick + ' and ' + Alt + ' are in use. Trying again in a moment.');
end;

procedure TLink.JoinWanted;
var
  Plain, Key, Keys, Fold: string;
  N: integer;
  C: TChannel;
begin
  Plain := '';
  N := 0;
  with Query('SELECT id, name, chan_key FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND wanted = 1 ORDER BY id', [Id]) do
  try
    while not EOF do
    begin
      Fold := FoldName(Fields[1].AsString);
      if Channels.IndexOf(Fold) < 0 then
      begin
        C := TChannel.Create;
        C.Name := Fields[1].AsString;
        C.BufferId := Fields[0].AsInteger;
        Channels.AddObject(Fold, C);
      end;
      C := TChannel(Channels.Objects[Channels.IndexOf(Fold)]);
      Key := Fields[2].AsString;
      if not C.Joined then
        if Key <> '' then
        begin
          Keys := 'JOIN ' + C.Name + ' ' + Key;
          Queue(Keys);
        end
        else
        begin
          if Plain <> '' then
            Plain := Plain + ',';
          Plain := Plain + C.Name;
          Inc(N);
          if N = 4 then
          begin
            Queue('JOIN ' + Plain);
            Plain := '';
            N := 0;
          end;
        end;
      Next;
    end;
  finally
    Free;
  end;
  if Plain <> '' then
    Queue('JOIN ' + Plain);
end;

procedure TLink.Welcome;
begin
  Registered := True;
  OpenedAt := GetTickCount64;
  Regain := FoldName(Me) <> FoldName(Nick);
  Want := Nick;
  NickAt := GetTickCount64;
  AutoAway := False;
  HereAt := GetTickCount64;
  Info('Connected as ' + Me + '.');
  HostAnswered(Host);
  if NoLogin then
    Info('The site could not open its certificate for your account there. Please tell an admin; until then log in with /msg NickServ.', 'error');
  Stand('on', 'Connected as ' + Me);
  if AwayWords <> '' then
    Queue('AWAY :' + AwayWords);
  NeedJoin := True;
end;

procedure TLink.Names(C: TChannel; const List: string);
var
  Entry, Fold: string;
  P: TPerson;
  Rank: integer;
begin
  if not C.Gathering then
    C.People.Clear;
  C.Gathering := True;
  for Entry in List.Split([' '], TStringSplitOptions.ExcludeEmpty) do
  begin
    if C.People.Count >= MostNames then
      Exit;
    Rank := 0;
    if Entry[1] in ['~', '&', '@', '%'] then
      Rank := 2
    else if Entry[1] = '+' then
      Rank := 1;
    Fold := CutText(CleanIrc(Entry.TrimLeft(['~', '&', '@', '%', '+'])), 120);
    if (Fold = '') or (C.People.IndexOf(FoldName(Fold)) >= 0) then
      Continue;
    P := TPerson.Create;
    P.Name := Fold;
    P.Rank := Rank;
    C.People.AddObject(FoldName(Fold), P);
  end;
end;

procedure TLink.Coming(const Who, AChannel: string);
var
  C: TChannel;
  P: TPerson;
begin
  if FoldName(Who) = FoldName(Me) then
  begin
    // put into one the member did not ask for, past the limit (some networks do)
    if (Channel(AChannel) = nil) and (Channels.Count >= Max(1, SettingInt('irc_channels_each', 50))) and
      (IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND wanted = 1 AND fold = :f', [Id, FoldName(AChannel)]) = 0) then
    begin
      if Outgoing.Count < 100 then
        Queue('PART ' + AChannel);
      Exit;
    end;
    C := Channel(AChannel, True);
    C.Joined := True;
    C.NeedsLogin := False;
    C.Problem := '';
    C.People.Clear;
    C.Gathering := False;
    C.AwayAsked := False;
    Exec('UPDATE irc_buffers SET wanted = 1 WHERE id = :b', [C.BufferId]);
    // the names are not always sent on their own (no-implicit-names)
    Keep(C.BufferId, 'join', Me, '', True);
    RingList(UserId);
    Exit;
  end;
  C := Channel(AChannel);
  if C = nil then
    Exit;
  // the network says it again of one who is away
  NowAway(Who, False);
  if (C.People.IndexOf(FoldName(Who)) < 0) and (C.People.Count < MostNames) then
  begin
    P := TPerson.Create;
    P.Name := Who;
    C.People.AddObject(FoldName(Who), P);
  end;
  C.Changed := True;
  Keep(C.BufferId, 'join', Who, '');
end;

{ Someone left: a channel, or with AChannel empty the network }
procedure TLink.Leaving(const Who, Kind, AChannel, Text: string);
var
  I, At: integer;
  C: TChannel;
  Own: boolean;
begin
  Own := FoldName(Who) = FoldName(Me);
  if AChannel = '' then
    NowAway(Who, False);
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    if (AChannel <> '') and (Channels[I] <> FoldName(AChannel)) then
      Continue;
    At := C.People.IndexOf(FoldName(Who));
    if (At < 0) and (AChannel = '') then
      Continue;
    if Own then
    begin
      C.Joined := False;
      C.People.Clear;
    end
    else if At >= 0 then
      C.People.Delete(At);
    C.Changed := True;
    if Kind <> '' then
      Keep(C.BufferId, Kind, Who, Text, Own);
  end;
  if Own then
    RingList(UserId)
  // the nick this member waits for came free
  else if Regain and (AChannel = '') and (FoldName(Who) = FoldName(Want)) then
  begin
    NickAt := GetTickCount64;
    Queue('NICK ' + Want, True);
  end;
end;

procedure TLink.Renamed(const Who, NewNick: string);
var
  I, At: integer;
  C: TChannel;
  P: TPerson;
  Own: boolean;
begin
  Own := FoldName(Who) = FoldName(Me);
  if AwayNicks.IndexOf(FoldName(Who)) >= 0 then
  begin
    NowAway(Who, False);
    NowAway(NewNick, True);
  end;
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    At := C.People.IndexOf(FoldName(Who));
    if At < 0 then
      Continue;
    P := TPerson.Create;
    P.Name := CutText(NewNick, 120);
    P.Rank := TPerson(C.People.Objects[At]).Rank;
    C.People.Delete(At);
    if C.People.IndexOf(FoldName(NewNick)) < 0 then
      C.People.AddObject(FoldName(NewNick), P)
    else
      P.Free;
    C.Changed := True;
    Keep(C.BufferId, 'nick', Who, NewNick, Own);
  end;
  // a private conversation goes on with the same person, unless there is one
  // under the new nick already
  I := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND kind = ''query'' AND fold = :f', [Id, FoldName(Who)]);
  if (I > 0) and not Own then
  begin
    if (FoldName(Who) = FoldName(NewNick)) or
      (IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''query'' AND fold = :f', [Id, FoldName(NewNick)]) = 0) then
      Exec('UPDATE irc_buffers SET name = :k, fold = :f WHERE id = :b', [CutText(NewNick, 80), FoldName(CutText(NewNick, 80)), I]);
    Keep(I, 'nick', Who, NewNick);
    RingList(UserId);
  end;
  if Own then
  begin
    Me := NewNick;
    if FoldName(Me) = FoldName(Want) then
      Regain := False
    // the network renamed the member itself (a nick that needs a login):
    // taking it back each minute would only go round in circles
    else if GetTickCount64 - NickAt > 10000 then
      Regain := False;
    Info('You are now ' + NewNick + '.');
    Stand('on', 'Connected as ' + Me);
  end
  else if Regain and (FoldName(Who) = FoldName(Want)) then
  begin
    NickAt := GetTickCount64;
    Queue('NICK ' + Want, True);
  end;
end;

procedure TLink.Refused(const AChannel, Text, Code: string);
var
  C: TChannel;
begin
  C := Channel(AChannel);
  // asked for by /join just now: only its window is there yet
  if (C = nil) and (IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''channel'' AND wanted = 1 AND fold = :f',
    [Id, FoldName(AChannel)]) > 0) then
    C := Channel(AChannel, True);
  if (C = nil) or C.Joined then
  begin
    Answer(AChannel + ': ' + Text, 'error');
    Exit;
  end;
  C.Problem := Text;
  C.NeedsLogin := (Code = '477') or (Code = '473') or (Code = '475') or (Code = '489');
  Keep(C.BufferId, 'error', '', Text);
  RingList(UserId);
end;

procedure TLink.Message(const Verb, Who, Target, Text: string; At: int64);
var
  Body, Kind, Word, ToWhom: string;
  C: TChannel;
  BufferId: integer;
  Late, FromServer: boolean;
begin
  FromServer := (Who = '') or (Pos('.', Who) > 0);
  if not FromServer and (Ignored.IndexOf(FoldName(Who)) >= 0) then
    Exit;
  Late := (At > 0) and (UnixNow - At > LateAfter);
  Kind := 'msg';
  if Verb = 'NOTICE' then
    Kind := 'notice';
  Body := Text;
  if Body.StartsWith(#1) then
  begin
    Delete(Body, 1, 1);
    if Body.EndsWith(#1) then
      SetLength(Body, Length(Body) - 1);
    Word := UpperCase(Copy(Body, 1, Pos(' ', Body + ' ') - 1));
    if (Word = 'ACTION') and (Verb = 'PRIVMSG') then
    begin
      Kind := 'action';
      Delete(Body, 1, 7);
    end
    else
    begin
      if (Verb = 'PRIVMSG') and not Late and not FromServer then
        if (Word = 'VERSION') and (GetTickCount64 - VersionAt > 10000) then
        begin
          VersionAt := GetTickCount64;
          Queue('NOTICE ' + Who + ' :'#1'VERSION Exedra My IRC'#1);
        end
        else if (Word = 'PING') and (GetTickCount64 - PingAt > 10000) then
        begin
          PingAt := GetTickCount64;
          Queue('NOTICE ' + Who + ' :'#1 + Copy(Body, 1, 60) + #1);
        end;
      Exit;
    end;
  end;
  Body := CleanIrc(Body);
  if Body = '' then
    Exit;
  // to the operators of a channel: @#channel
  ToWhom := Target.TrimLeft(['@', '+', '%', '~']);
  if not IsChannelName(ToWhom) then
    ToWhom := Target;
  if IsChannelName(ToWhom) then
  begin
    C := Channel(ToWhom);
    if C <> nil then
      Keep(C.BufferId, Kind, CleanIrc(Who), Body, False, not Late and not FromServer and NamesNick(Body, Me), At);
    Exit;
  end;
  if FromServer then
  begin
    Keep(ServerBuffer, 'notice', CleanIrc(Who), Body, False, False, At);
    Exit;
  end;
  BufferId := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND kind = ''query'' AND fold = :f', [Id, FoldName(Who)]);
  if (BufferId = 0) and ((Kind <> 'notice') or FoldName(Who).EndsWith('serv')) then
    if IntValue('SELECT COUNT(*) FROM irc_buffers WHERE network_id = :n AND kind = ''query''', [Id]) < MostQueries then
    begin
      BufferId := BufferFor(Id, 'query', CleanIrc(Who));
      RingList(UserId);
    end;
  if BufferId = 0 then
    BufferId := ServerBuffer;
  Keep(BufferId, Kind, CleanIrc(Who), Body, False, not Late and (Kind <> 'notice'), At);
end;

{ A whois answer or another numeric in words }
function NumericWords(const Code: string; const P: TStringArray): string;

  function At(I: integer): string;
  begin
    Result := '';
    if I < Length(P) then
      Result := CleanIrc(P[I]);
  end;

  { Who put it on a list and when, where the network says so }
  function SetBy(I: integer): string;
  begin
    Result := '';
    if At(I) <> '' then
      Result := ', by ' + Copy(At(I), 1, Pos('!', At(I) + '!') - 1);
    if StrToInt64Def(At(I + 1), 0) > 0 then
      Result := Result + ' on ' + FormatDateTime('yyyy-mm-dd', UnixToDateTime(StrToInt64(At(I + 1))));
  end;

begin
  case Code of
    '311': Result := Format('%s is %s@%s: %s', [At(1), At(2), At(3), At(5)]);
    '312': Result := Format('%s is on %s (%s)', [At(1), At(2), At(3)]);
    '317': Result := Format('%s has been idle for %d minutes', [At(1), StrToIntDef(At(2), 0) div 60]);
    '319': Result := Format('%s is in %s', [At(1), At(2)]);
    '330': Result := Format('%s is logged in as %s', [At(1), At(2)]);
    '301': Result := Format('%s is away: %s', [At(1), At(2)]);
    '367': Result := 'Banned: ' + At(2) + SetBy(3);
    '728': Result := 'Quiet: ' + At(3) + SetBy(4);
    '341': Result := Format('%s was invited to %s', [At(1), At(2)]);
    else
      if Length(P) > 1 then
        Result := CleanIrc(string.Join(' ', P, 1, Length(P) - 1))
      else
        Result := '';
  end;
end;

procedure TLink.Handle(const Line: string);
var
  Who, Verb, Text, Last, S: string;
  P: TStringArray;
  C: TChannel;
  At: int64;
  I, Number: integer;

  function Param(N: integer): string;
  begin
    Result := '';
    if N < Length(P) then
      Result := P[N];
  end;

begin
  At := TagTime(Line);
  P := ReadIrcLine(Line, Who, Verb);
  // longer than any network has them: cut, for they are kept
  Who := CutText(CleanIrc(Who), 120);
  Last := '';
  if Length(P) > 0 then
    Last := P[High(P)];
  Text := CleanIrc(Last);
  case Verb of
    '': ;
    'PING': Raw('PONG :' + Last);
    'PONG': ;
    'CAP':
      if Param(1) = 'LS' then
      begin
        S := ' ' + Last + ' ';
        if (Pos(' server-time ', S) > 0) and (Pos('server-time', Abilities) = 0) then
          Abilities := Abilities + ' server-time';
        if (Pos(' multi-prefix ', S) > 0) and (Pos('multi-prefix', Abilities) = 0) then
          Abilities := Abilities + ' multi-prefix';
        if (Pos(' away-notify ', S) > 0) and (Pos('away-notify', Abilities) = 0) then
          Abilities := Abilities + ' away-notify';
        if ByCert and ((Pos(' sasl ', S) > 0) or (Pos(' sasl=', S) > 0)) and (Pos('sasl', Abilities) = 0) then
          Abilities := Abilities + ' sasl';
        // with a * more of the list follows
        if Param(2) = '*' then
          Exit;
        if Abilities <> '' then
          Raw('CAP REQ :' + Trim(Abilities));
        if Pos('sasl', Abilities) = 0 then
          Raw('CAP END');
      end
      else if (Param(1) = 'ACK') and (Pos('sasl', Last) > 0) then
        Raw('AUTHENTICATE EXTERNAL')
      else if (Param(1) = 'NAK') and (Pos('sasl', Last) > 0) then
        Raw('CAP END');
    'AUTHENTICATE':
      if Param(0) = '+' then
        Raw('AUTHENTICATE +');
    '903':
      if not Registered then
        Raw('CAP END');
    '908': ;  // the ways to log in it has; the refusal itself follows
    '902', '904', '905', '906':
    begin
      Info('The network did not accept the certificate. Log in with /msg NickServ, then switch on staying logged in again.', 'error');
      if not Registered then
        Raw('CAP END');
    end;
    '900':
    begin
      Account := CleanIrc(Param(2));
      Info('Logged in as ' + Account + '.');
      RingList(UserId);
      // the channels that wanted a login
      for I := 0 to Channels.Count - 1 do
      begin
        C := TChannel(Channels.Objects[I]);
        if C.NeedsLogin and not C.Joined then
        begin
          C.NeedsLogin := False;
          C.Problem := '';
          Queue(Trim('JOIN ' + C.Name + ' ' + VarToStr(Value('SELECT chan_key FROM irc_buffers WHERE id = :b', [C.BufferId]))));
        end;
      end;
    end;
    '901':
    begin
      Account := '';
      Info('Logged out.');
      RingList(UserId);
    end;
    '001':
    begin
      if Param(0) <> '' then
        Me := CleanIrc(Param(0));
      Welcome;
    end;
    '432':
      if Registered then
        Answer('The network does not allow that nick.', 'error')
      else
      begin
        Stop := 'The network does not allow the nick ' + Me + '.';
        raise EStop.Create(Stop);
      end;
    '433', '436', '437': NickTaken;
    '465', '463', '464':
      // a wrong password for /quote OPER is no reason to leave
      if Registered then
        Answer(Text, 'error')
      else
        raise EIrc.Create('The network refused the connection: ' + Text);
    'ERROR':
      raise EIrc.Create('The network closed the connection: ' + Text);
    'JOIN': Coming(Who, Param(0));
    'PART': Leaving(Who, 'part', Param(0), CleanIrc(Param(1)));
    'QUIT': Leaving(Who, 'quit', '', Text);
    'NICK': Renamed(Who, CleanIrc(Param(0)));
    'AWAY': NowAway(Who, Last <> '');
    // what AskAway asked for; a /quote WHO of the member is shown
    '352':
      if (WhoOf <> '') and (FoldName(Param(1)) = WhoOf) then
        NowAway(CutText(CleanIrc(Param(5)), 120), Param(6).StartsWith('G'))
      else
        Answer(NumericWords(Verb, P));
    '315':
      if (WhoOf <> '') and (FoldName(Param(1)) = WhoOf) then
        WhoOf := ''
      else
        Answer(NumericWords(Verb, P));
    'KICK':
    begin
      C := Channel(Param(0));
      if C = nil then
        Exit;
      Keep(C.BufferId, 'kick', CleanIrc(Who), CleanIrc(Param(1) + ': ' + Param(2)), False, FoldName(Param(1)) = FoldName(Me));
      if FoldName(Param(1)) = FoldName(Me) then
      begin
        C.Problem := Copy('Removed by ' + CleanIrc(Who) + ': ' + CleanIrc(Param(2)), 1, 200);
        Exec('UPDATE irc_buffers SET wanted = 0 WHERE id = :b', [C.BufferId]);
      end;
      Leaving(Param(1), '', Param(0), '');
    end;
    'MODE':
    begin
      C := Channel(Param(0));
      if (C <> nil) and (Length(P) > 1) then
      begin
        Keep(C.BufferId, 'mode', CleanIrc(Who), CleanIrc(string.Join(' ', P, 1, Length(P) - 1)));
        // a rank may have changed: ask who is who
        if (Length(P) > 2) and (P[1].IndexOfAny(['a', 'o', 'h', 'v', 'q']) >= 0) and (Outgoing.IndexOf('NAMES ' + C.Name) < 0) then
          Queue('NAMES ' + C.Name);
      end;
    end;
    '332', 'TOPIC', '331':
    begin
      if Verb = 'TOPIC' then
        C := Channel(Param(0))
      else
        C := Channel(Param(1));
      if C = nil then
        Exit;
      if Verb = '331' then
        Text := '';
      Exec('UPDATE irc_buffers SET topic = :t WHERE id = :b', [CutText(Text, 1000), C.BufferId]);
      if Verb = 'TOPIC' then
        Keep(C.BufferId, 'topic', CleanIrc(Who), Text);
      RingList(UserId);
    end;
    '353':
    begin
      C := Channel(Param(2));
      if C <> nil then
        Names(C, Last);
    end;
    '366':
    begin
      C := Channel(Param(1));
      if C <> nil then
      begin
        C.Gathering := False;
        C.Changed := True;
      end;
    end;
    'PRIVMSG', 'NOTICE':
      if Length(P) > 1 then
        Message(Verb, Who, Param(0), Last, At);
    'INVITE':
      if (FoldName(Param(0)) = FoldName(Me)) and (Ignored.IndexOf(FoldName(Who)) < 0) then
        Keep(ServerBuffer, 'notice', CleanIrc(Who), 'invites you to ' + CleanIrc(Text) + '. Type /join ' + CleanIrc(Text) + ' to go there.', False, True);
    '403', '405', '471', '473', '474', '475', '476', '477', '489': Refused(Param(1), Text, Verb);
    '470': Refused(Param(1), 'This channel redirects you to ' + CleanIrc(Param(2)) + '.', Verb);
    '404', '482', '442', '441':
    begin
      MaskRefused(Param(1), Text);
      C := Channel(Param(1));
      if C <> nil then
        Keep(C.BufferId, 'error', '', Text)
      else
        Answer(NumericWords(Verb, P), 'error');
    end;
    '401':
    begin
      I := IntValue('SELECT id FROM irc_buffers WHERE network_id = :n AND kind = ''query'' AND fold = :f', [Id, FoldName(Param(1))]);
      if I > 0 then
        Keep(I, 'error', '', CleanIrc(Param(1)) + ' is not there.')
      else
        Answer(CleanIrc(Param(1)) + ' is not there.', 'error');
    end;
    '367', '368', '728', '729':
      if not GotMask(Verb, P) then
        Answer(NumericWords(Verb, P));
    '302':
      if not GotHosts(Last) then
        Answer(NumericWords(Verb, P));
    '005':
      for S in P do
        // the first group is the lists, such as eIbq
        if S.StartsWith('CHANMODES=') then
          HasQuiet := Pos('q', S.Split(['=', ','])[1]) > 0;
    '321': Listed.Clear;
    '322':
      if Listed.Count < 30000 then
        Listed.Add(Format('%.6d %s: %s', [StrToIntDef(Param(2), 0), CutText(CleanIrc(Param(1)), 80), CutText(Text, 200)]));
    '323':
    begin
      Listed.Sort;
      Number := Listed.Count;
      for I := Listed.Count - 1 downto Max(0, Listed.Count - 100) do
        Answer(IntToStr(StrToIntDef(Copy(Listed[I], 1, 6), 0)) + ' in ' + Copy(Listed[I], 8, MaxInt));
      if Number > 100 then
        Answer(Format('The 100 largest of %d channels. /list *word* looks for a name.', [Number]));
      Listed.Clear;
    end;
    // the message of the day only when it was asked for
    '372', '375', '376', '422':
      if GetTickCount64 < AnswerUntil then
        Answer(NumericWords(Verb, P));
    '002', '003', '004', '250', '251', '252', '253', '254', '255', '265', '266', '333', '329', '318', '369', '042', '396', '221': ;
    '305', '306':
    begin
      NowAway(Me, Verb = '306');
      Answer(Text);
    end;
    // who somebody is, line by line: kept with the nick, so that the page shows them as one
    '311', '312', '313', '317', '319', '330', '335', '338', '378', '671', '276', '320', '307', '301':
      Answer(NumericWords(Verb, P), 'whois', CleanIrc(Param(1)));
    else
      if (Length(Verb) = 3) and (Verb[1] in ['2'..'9']) then
        if Verb[1] in ['4', '5'] then
          Answer(NumericWords(Verb, P), 'error')
        else
          Answer(NumericWords(Verb, P));
  end;
end;

{ Reads what has come, without handling it }
procedure TLink.Fill;
var
  Chunk: array[0..8191] of char;
  Piece: string;
  Got, Rounds: integer;
  Began, First: QWord;
begin
  Rounds := 0;
  First := GetTickCount64;
  // a server that sends drop by drop does not keep the others waiting
  while (Rounds < 8) and (Length(Buffer) < MostWaiting) and (GetTickCount64 - First < 200) do
  begin
    Inc(Rounds);
    Began := GetTickCount64;
    try
      if not Sock.CanRead(0) then
        Exit;
      Got := Sock.Read(Chunk, SizeOf(Chunk));
    except
      on E: Exception do
        raise EIrc.Create('The connection was lost.');
    end;
    // half a TLS record, or one without text: the rest comes later.  Not
    // for ever, since everyone waits meanwhile
    if (Got < 0) and (GetTickCount64 - Began >= 190) and (Partial < 15) then
    begin
      Inc(Partial);
      Exit;
    end;
    if Got <= 0 then
      raise EIrc.Create('The connection was lost.');
    Partial := 0;
    Heard := GetTickCount64;
    Asked := 0;
    SetString(Piece, PChar(@Chunk[0]), Got);
    Buffer := Buffer + Piece;
  end;
end;

{ Takes the next whole line; '' when there is none }
function TLink.NextLine: string;
var
  P: integer;
begin
  Result := '';
  while Result = '' do
  begin
    P := Pos(#10, Buffer);
    if P = 0 then
    begin
      // no line is this long: not IRC
      if Length(Buffer) > 16384 then
        raise EIrc.Create('That server is not an IRC server.');
      Exit;
    end;
    // one longer than a line can be is left out
    if P <= MostLine then
      Result := Copy(Buffer, 1, P - 1).TrimRight([#13]);
    Delete(Buffer, 1, P);
    Scanned := Max(0, Scanned - P);
  end;
end;

{ A share of what came in, so that nobody waits long for this network }
procedure TLink.ReadSome;
var
  Line: string;
  Done: integer;
  Began: QWord;
begin
  Began := GetTickCount64;
  // what waits is handled before more is read
  if Pos(#10, Buffer) = 0 then
    Fill;
  for Done := 1 to MostLines do
  begin
    if GetTickCount64 - Began > 100 then
      Exit;
    Line := NextLine;
    if Line = '' then
      Exit;
    try
      Handle(Line);
    except
      on E: EIrc do
        raise;
      on E: Exception do
        Log('My IRC: a line was not handled: ' + E.Message);
    end;
  end;
end;

{ Without the database: the connection is kept up, and what comes in waits }
procedure TLink.HoldOn;
var
  P: integer;
  Line: string;
begin
  Fill;
  repeat
    P := Pos(#10, Buffer, Scanned + 1);
    if P = 0 then
      Break;
    // tags and a prefix may come before the word
    Line := Copy(Buffer, Scanned + 1, Min(P - Scanned - 1, 600)).TrimRight([#13]);
    while (Line <> '') and (Line[1] in ['@', ':']) do
      Line := Copy(Line, Pos(' ', Line + ' ') + 1, MaxInt).TrimLeft;
    if Line.StartsWith('PING ') then
    begin
      Raw('PONG ' + Copy(Line, 6, MaxInt));
      // answered: not once more later
      Delete(Buffer, Scanned + 1, P - Scanned);
    end
    else
      Scanned := P;
  until False;
end;

{ Somebody is away, or no more }
procedure TLink.NowAway(const Who: string; IsAway: boolean);
var
  I, At: integer;
  Fold: string;
  C: TChannel;
begin
  Fold := FoldName(Who);
  At := AwayNicks.IndexOf(Fold);
  if (Fold = '') or (IsAway = (At >= 0)) or (IsAway and (AwayNicks.Count >= MostAway)) then
    Exit;
  if IsAway then
    AwayNicks.Add(Fold)
  else
    AwayNicks.Delete(At);
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    if C.People.IndexOf(Fold) >= 0 then
      C.Changed := True;
  end;
end;

{ Who is away in the channels, one channel at a time and only while nothing of
  the member waits to be sent.  Later changes come on their own, so a network
  without away-notify is not asked. }
procedure TLink.AskAway;
var
  I: integer;
  C: TChannel;
begin
  if (WhoOf <> '') and (GetTickCount64 - WhoAt > 60000) then
    WhoOf := '';
  if (WhoOf <> '') or (Outgoing.Count > 0) or (Tokens < 3) or (Pos('away-notify', Abilities) = 0) then
    Exit;
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    if not C.Joined or C.AwayAsked or C.Gathering or (C.People.Count = 0) then
      Continue;
    C.AwayAsked := True;
    if C.People.Count > MostAsked then
      Continue;
    WhoOf := Channels[I];
    WhoAt := GetTickCount64;
    Queue('WHO ' + C.Name);
    Exit;
  end;
end;

{ One look at a connection that is open }
procedure TLink.Look;
var
  Now: QWord;
  I: integer;
  C: TChannel;
  Here: boolean;
begin
  ReadSome;
  if Sock = nil then
    Exit;
  Now := GetTickCount64;
  if not Registered then
  begin
    if Now - Heard > 90000 then
      raise EIrc.Create('The network did not answer.');
    Exit;
  end;
  if NeedJoin then
  begin
    JoinWanted;
    NeedJoin := False;
  end;
  if Regain and (Now - NickAt > 60000) then
  begin
    NickAt := Now;
    Queue('NICK ' + Want);
  end;
  // away while the member is away on the site or has no page of it open, unless
  // they said something themselves; back soon, away only after a minute of it
  if Now - AwayAt > 15000 then
  begin
    AwayAt := Now;
    if AwayWords = '' then
    begin
      Here := not MemberPref(UserId, 'irc_away') or (UserIsLive(UserId) and
        (IntValue('SELECT COUNT(*) FROM users WHERE id = :u AND away <> ''''', [UserId]) = 0));
      if Here then
        HereAt := Now;
      if AutoAway and Here then
      begin
        AutoAway := False;
        Queue('AWAY');
      end
      else if not AutoAway and not Here and (Now - HereAt > 50000) then
      begin
        AutoAway := True;
        Queue('AWAY :Not at the keyboard');
      end;
    end;
  end;
  SendQueued;
  AskAway;
  for I := 0 to Channels.Count - 1 do
  begin
    C := TChannel(Channels.Objects[I]);
    if C.Changed and not C.Gathering and (Now - C.Told > 2000) then
    begin
      C.Changed := False;
      C.Told := Now;
      RingUser(UserId, '{"t":"irc","do":"people","buffer":' + IntToStr(C.BufferId) + '}');
    end;
  end;
  if (Asked = 0) and (Now - Heard > QuietAfter) then
  begin
    Raw('PING :exedra');
    Asked := Now;
  end
  else if (Asked > 0) and (Now - Asked > GoneAfter) then
    raise EIrc.Create('The network stopped answering.');
end;

{ --------------------------------------------------------------- the threads }

constructor TOpener.Create(ALink: TLink);
begin
  Link := ALink;
  Host := ALink.Host;
  Port := ALink.Port;
  NetworkId := ALink.Id;
  FreeOnTerminate := True;
  inherited Create(False);
end;

procedure TOpener.Execute;
var
  Sock: TInetSocket;
  Handler: TIrcTls;
  Problem: string;
  Certificate, Key: TBytes;
  Slot: TSSLData;
begin
  Sock := nil;
  Problem := '';
  try
    // before a connection is made: a port inside is not to be told from a closed one
    if not LocalAllowed and not ResolvesPublic('https://' + Host + '/') then
      raise Exception.Create('That server was not found on the internet.');
    Handler := TIrcTls.Create;
    // one member's session is never another's
    Handler.SessionResumption := False;
    if LoginCertificate <> nil then
    begin
      CheckConnection;
      try
        try
          ByCert := LoginCertificate(NetworkId, Certificate, Key);
        except
          // in without it: better than not at all
          on E: Exception do
          begin
            ByCert := False;
            NoLogin := True;
            Log('My IRC: a login could not be opened: ' + E.Message);
          end;
        end;
      finally
        DoneConnection;
      end;
      if ByCert then
      begin
        Slot := TSSLData.Create;
        try
          Slot.Value := Certificate;
          Handler.CertificateData.Certificate := Slot;
          Slot.Value := Key;
          Handler.CertificateData.PrivateKey := Slot;
        finally
          Slot.Free;
        end;
      end;
    end;
    Sock := TInetSocket.Create(Host, Port, 20000, Handler);
    Sock.Connect;
    Sock.IOTimeout := 200;
  except
    on E: Exception do
    begin
      Problem := E.Message;
      // one answer for every address that gave none: which doors are open
      // inside the house is not for a member to find out
      if (Sock <> nil) and not Handler.Reached then
        Problem := 'The server did not answer.';
      FreeAndNil(Sock);
    end;
  end;
  EnterCriticalSection(Lock);
  try
    Link.Opening := False;
    Link.ByCert := ByCert;
    Link.NoLogin := NoLogin;
    Dec(Opening);
    Link.OpenProblem := Problem;
    Link.Sock := Sock;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

{ Starts the next connections whose turn it is }
procedure OpenSome;
var
  I: integer;
  L: TLink;
  Now, Turn: QWord;
begin
  Now := GetTickCount64;
  for I := 0 to Links.Count - 1 do
  begin
    if Opening >= MostOpening then
      Exit;
    L := TLink(Links[I]);
    if L.Opening or L.Gone or (L.Sock <> nil) or (L.OpenProblem <> '') or (L.Stop <> '') or (Now < L.RetryAt) then
      Continue;
    // also from the program's own start: a restart is not to be quicker
    Turn := StrToQWordDef(Turns.Values[L.Host], Started + Gap);
    if Now < Turn then
    begin
      L.Stand('queued', 'Waiting for a turn to connect');
      Continue;
    end;
    Turns.Values[L.Host] := UIntToStr(Now + Gap);
    L.Opening := True;
    L.OpenProblem := '';
    Inc(Opening);
    L.Stand('connecting', 'Connecting');
    TOpener.Create(L);
  end;
end;

{ The connections of members who left end }
procedure EndLeavers;
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  EnterCriticalSection(KeptLock);
  try
    for I := 0 to Links.Count - 1 do
      if Leavers.IndexOf(IntToStr(TLink(Links[I]).UserId)) >= 0 then
        TLink(Links[I]).Gone := True;
    Leavers.Clear;
  finally
    LeaveCriticalSection(KeptLock);
    LeaveCriticalSection(Lock);
  end;
end;

{ The connections while the database is away or being put back }
procedure HoldAll;
var
  I: integer;
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    for I := 0 to Links.Count - 1 do
    begin
      L := TLink(Links[I]);
      if not L.Opening and not L.Gone and (L.Sock <> nil) and L.Registered then
      try
        L.HoldOn;
      except
        on E: Exception do
          L.Lost(E.Message);
      end;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function DatabaseThere: boolean;
begin
  Result := False;
  if Restoring then
    Exit;
  try
    CheckConnection;
    IntValue('SELECT 1', []);
    Result := True;
  except
    on E: Exception do
      if GetTickCount64 - SaidAt > 60000 then
      begin
        SaidAt := GetTickCount64;
        Log('My IRC waits for the database: ' + E.Message);
      end;
  end;
end;

procedure TKeeper.Execute;
var
  I: integer;
  L: TLink;
  Busy: boolean;
begin
  while not Terminated do
  begin
    Busy := False;
    try
      if not DatabaseThere then
        HoldAll
      else
      begin
        if SyncSoon then
        begin
          SyncSoon := False;
          SyncLinks;
        end;
        EndLeavers;
        I := 0;
        while I < Links.Count do
        begin
          // the lock is let go between two networks: a page waits for one at most
          EnterCriticalSection(Lock);
          try
            if I >= Links.Count then
              Break;
            L := TLink(Links[I]);
            if L.Gone and not L.Opening then
            begin
              // given up before it was in: a moment for the network's answer,
              // since a refusal is for all members of this host
              if L.GoneAt = 0 then
                L.GoneAt := GetTickCount64;
              if not L.Registered and (L.Sock <> nil) and (L.Words <> 'Connecting') and (GetTickCount64 - L.GoneAt < 3000) then
              try
                L.ReadSome;
                if not L.Registered then
                begin
                  Inc(I);
                  Continue;
                end;
              except
                on E: Exception do
                  L.Lost(E.Message);
              end;
              // and a member who keeps pressing Connect does not get round the wait
              if not L.Registered and (L.Stop = '') and ((L.Sock <> nil) or (L.OpenProblem <> '')) then
                HostRefused(L.Host, 0);
              if (L.Sock <> nil) and L.Registered then
              try
                L.Raw('QUIT :' + L.Farewell);
              except
              end;
              Links.Delete(I);
              L.Free;
              Continue;
            end;
            Inc(I);
            if L.Opening or L.Gone then
              Continue;
            try
              if L.OpenProblem <> '' then
              begin
                L.Info('Not connected: ' + L.OpenProblem, 'error');
                L.Lost('Not connected: ' + L.OpenProblem);
                L.OpenProblem := '';
              end
              else if L.Sock <> nil then
              begin
                if (L.State = 'connecting') and (L.Words = 'Connecting') then
                begin
                  // just opened: say who this is
                  L.Words := 'Signing on';
                  L.Heard := GetTickCount64;
                  L.Refilled := L.Heard;
                  L.Tokens := Burst;
                  L.Asked := 0;
                  L.Buffer := '';
                  L.Scanned := 0;
                  L.Partial := 0;
                  L.NeedJoin := False;
                  L.Abilities := '';
                  L.TriedAlt := False;
                  L.Registered := False;
                  L.Me := L.Nick;
                  L.Raw('CAP LS 302');
                  L.Raw('NICK ' + L.Nick);
                  L.Raw('USER u' + IntToStr(L.UserId) + ' 0 * :' + L.RealName);
                end;
                L.Look;
                L.Errors := 0;
                Busy := Busy or (Pos(#10, L.Buffer) > 0);
              end;
            except
              on E: EIrc do
                L.Lost(E.Message);
              on E: Exception do
              begin
                // the database, most likely: the connection stays, unless it goes on
                Log('My IRC: ' + E.Message);
                Inc(L.Errors);
                if L.Errors > 100 then
                begin
                  L.Errors := 0;
                  L.Lost('Something went wrong on this site.');
                end;
              end;
            end;
          finally
            LeaveCriticalSection(Lock);
          end;
        end;
        EnterCriticalSection(Lock);
        try
          OpenSome;
        finally
          LeaveCriticalSection(Lock);
        end;
        StoreKept;
      end;
    except
      on E: Exception do
      begin
        Log('My IRC: ' + E.Message);
        Sleep(1000);
      end;
    end;
    DoneConnection;
    if Busy then
      Sleep(5)
    else
      Sleep(100);
  end;
end;

{ --------------------------------------------------- asked for by the pages }

function Find(NetworkId: integer): TLink;
var
  I: integer;
begin
  Result := nil;
  for I := 0 to Links.Count - 1 do
    if (TLink(Links[I]).Id = NetworkId) and not TLink(Links[I]).Gone then
      Exit(TLink(Links[I]));
end;

procedure ReadIgnores(L: TLink);
begin
  L.Ignored.Clear;
  with Query('SELECT fold FROM irc_ignores WHERE network_id = :n', [L.Id]) do
  try
    while not EOF do
    begin
      L.Ignored.Add(Fields[0].AsString);
      Next;
    end;
  finally
    Free;
  end;
end;

procedure SyncLinks;
var
  Wanted: array of TLink;
  L, Old: TLink;
  I, J: integer;
  Found: boolean;
begin
  {$ifndef CGI}
  if Restoring then
    Exit;
  EnterCriticalSection(SyncLock);
  try
    Wanted := nil;
    if PartOn('myirc') and PartOn('chat') then
      with Query('SELECT n.id, n.user_id, n.host, n.port, n.nick, n.alt, n.realname, n.name FROM irc_networks n JOIN users u ON u.id = n.user_id' +
        ' WHERE n.active = 1 AND u.banned = 0 AND u.closed = 0 ORDER BY n.id', []) do
      try
        while not EOF do
        begin
          L := TLink.Create(Fields[0].AsInteger);
          L.UserId := Fields[1].AsInteger;
          L.Host := Fields[2].AsString;
          L.Port := Fields[3].AsInteger;
          L.Nick := Fields[4].AsString;
          L.Alt := Fields[5].AsString;
          L.RealName := Fields[6].AsString;
          L.Name := Fields[7].AsString;
          Wanted := Concat(Wanted, [L]);
          Next;
        end;
      finally
        Free;
      end;
    for I := 0 to High(Wanted) do
      if not Can(MemberById(Wanted[I].UserId), 'use-irc') then
        FreeAndNil(Wanted[I])
      else
      begin
        Wanted[I].ServerBuffer := BufferFor(Wanted[I].Id, 'server', Wanted[I].Name);
        ReadIgnores(Wanted[I]);
      end;
    EnterCriticalSection(Lock);
    try
      for I := 0 to Links.Count - 1 do
      begin
        Old := TLink(Links[I]);
        Found := False;
        for J := 0 to High(Wanted) do
          Found := Found or ((Wanted[J] <> nil) and Wanted[J].SameAs(Old));
        if not Found then
          Old.Gone := True;
      end;
      for I := 0 to High(Wanted) do
        if Wanted[I] <> nil then
          if Find(Wanted[I].Id) = nil then
            Links.Add(Wanted[I])
          else
            Wanted[I].Free;
      if (Keeper = nil) and (Links.Count > 0) then
      begin
        Keeper := TKeeper.Create(False);
      end;
    finally
      LeaveCriticalSection(Lock);
    end;
  finally
    LeaveCriticalSection(SyncLock);
  end;
  {$endif}
end;

procedure StartAgain;
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    for I := 0 to Links.Count - 1 do
      TLink(Links[I]).Gone := True;
    EnterCriticalSection(KeptLock);
    Kept := nil;
    Inc(Era);
    LeaveCriticalSection(KeptLock);
  finally
    LeaveCriticalSection(Lock);
  end;
  // the restore is not quite over yet: the keeper does it as soon as it is
  SyncSoon := True;
end;

procedure EndLink(NetworkId: integer; const Farewell: string);
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
    begin
      L.Farewell := Farewell;
      L.Gone := True;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

{ Only noted, for the keeper: a caller inside a transaction must not wait
  for the keeper, which may be waiting for the database. }
procedure EndLinksOf(UserId: integer);
begin
  EnterCriticalSection(KeptLock);
  try
    Leavers.Add(IntToStr(UserId));
  finally
    LeaveCriticalSection(KeptLock);
  end;
end;

function LinkReady(NetworkId: integer): boolean;
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    Result := (L <> nil) and L.Registered;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function LinesWaiting(NetworkId: integer): integer;
var
  L: TLink;
begin
  Result := 0;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
      Result := L.Outgoing.Count;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function SendLines(NetworkId: integer; const Lines: array of string): boolean;
var
  L: TLink;
  S: string;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    Result := (L <> nil) and L.Registered;
    if Result then
      for S in Lines do
        L.Queue(OneLine(S));
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure LinkState(NetworkId: integer; out State, Words, Me, Account: string);
var
  L: TLink;
begin
  State := 'off';
  Words := 'Not connected';
  Me := '';
  Account := '';
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L = nil then
      Exit;
    State := L.State;
    Words := L.Words;
    Account := L.Account;
    if L.Registered then
      Me := L.Me;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function ChannelState(NetworkId: integer; const Name: string; out Problem: string): boolean;
var
  L: TLink;
  C: TChannel;
begin
  Result := False;
  Problem := '';
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L = nil then
      Exit;
    C := L.Channel(Name);
    if C = nil then
      Exit;
    Result := C.Joined;
    Problem := C.Problem;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function PeopleIn(NetworkId: integer; const Name: string): TJSONArray;
const
  Ranks: array[0..2] of string = ('', 'voice', 'operator');
var
  L: TLink;
  C: TChannel;
  Person: TJSONObject;
  I, Rank: integer;
begin
  Result := TJSONArray.Create;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L = nil then
      Exit;
    C := L.Channel(Name);
    if C = nil then
      Exit;
    for Rank := 2 downto 0 do
      for I := 0 to C.People.Count - 1 do
        if TPerson(C.People.Objects[I]).Rank = Rank then
        begin
          Person := TJSONObject.Create(['name', TPerson(C.People.Objects[I]).Name, 'rank', Ranks[Rank]]);
          if L.AwayNicks.IndexOf(C.People[I]) >= 0 then
            Person.Add('away', True);
          Result.Add(Person);
        end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function RoomFor(NetworkId: integer; const Verb, Target: string): integer;
var
  L: TLink;
  Nick: integer;
begin
  Nick := 30;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
      Nick := Length(L.Me);
  finally
    LeaveCriticalSection(Lock);
  end;
  // what others get starts with :nick!user@host, a host of 63 at most
  Result := 510 - (Nick + 80) - Length(Verb) - Length(Target) - 4;
end;

procedure AnswerIn(NetworkId, BufferId: integer);
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
    begin
      L.AnswerBuffer := BufferId;
      L.AnswerUntil := GetTickCount64 + 30000;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure WantNick(NetworkId: integer; const Nick: string);
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
    begin
      L.Want := Nick;
      L.Regain := False;
      L.NickAt := 0;
      L.Queue('NICK ' + Nick);
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure SetAway(NetworkId: integer; const Words: string);
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L = nil then
      Exit;
    L.AwayWords := OneLine(Words);
    L.AutoAway := False;
    L.AwayAt := GetTickCount64;
    if Words = '' then
      L.Queue('AWAY')
    else
      L.Queue('AWAY :' + L.AwayWords);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function SetByHost(NetworkId: integer; const Chan, Nick, Mode, Why: string; Kick: boolean): boolean;
var
  L: TLink;
  A: THostAsk;
begin
  Result := False;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if (L = nil) or not L.Registered or (Length(L.HostAsks) >= 50) then
      Exit;
    A.Chan := Chan;
    A.Nick := Nick;
    A.Mode := Mode;
    A.Why := OneLine(Why);
    A.Kick := Kick;
    Insert(A, L.HostAsks, Length(L.HostAsks));
    L.Queue('USERHOST ' + Nick + ' ' + L.Me);
    Result := True;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function KnowsQuiet(NetworkId: integer): boolean;
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    Result := (L <> nil) and L.HasQuiet;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function AskMasks(NetworkId: integer; const Chan, Mode: string): boolean;
var
  L: TLink;
begin
  Result := False;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if (L = nil) or not L.Registered then
      Exit;
    L.MaskChan := FoldName(Chan);
    L.MaskMode := Mode;
    L.MaskProblem := '';
    L.MaskDone := False;
    L.MaskAt := GetTickCount64;
    L.Masks.Clear;
    L.Queue('MODE ' + Chan + ' +' + Mode);
    Result := True;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function MaskList(NetworkId: integer; const Chan, Mode: string): TJSONObject;
const
  AnswersWithin = 15000;
  AfterRefusal = 3000;
var
  L: TLink;
  C: TChannel;
  I: integer;
  Problem, State: string;
  Waited: QWord;
  Runs: boolean;
begin
  Problem := '';
  State := 'none';
  Runs := False;
  Result := TJSONObject.Create;
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if (L <> nil) and L.Registered then
    begin
      C := L.Channel(Chan);
      if C <> nil then
      begin
        I := C.People.IndexOf(FoldName(L.Me));
        Runs := (I >= 0) and (TPerson(C.People.Objects[I]).Rank = 2);
      end;
      if (L.MaskChan = FoldName(Chan)) and (L.MaskMode = Mode) then
      begin
        // its turn to be sent has not come yet
        if L.Outgoing.IndexOf('MODE ' + Chan + ' +' + Mode) >= 0 then
          L.MaskAt := GetTickCount64;
        Waited := GetTickCount64 - L.MaskAt;
        if not L.MaskDone and ((Waited > AnswersWithin) or ((L.MaskProblem <> '') and (Waited > AfterRefusal))) then
        begin
          L.MaskDone := True;
          if L.MaskProblem = '' then
            L.MaskProblem := 'The network did not answer.';
        end;
        State := 'waiting';
        if L.MaskDone then
          State := 'done';
        Problem := L.MaskProblem;
        Result.Add('items', L.Masks.Clone);
      end;
    end;
    Result.Add('quiets', (L <> nil) and L.HasQuiet);
  finally
    LeaveCriticalSection(Lock);
  end;
  if Result.Find('items') = nil then
    Result.Add('items', TJSONArray.Create);
  Result.Add('state', State);
  Result.Add('problem', Problem);
  Result.Add('operator', Runs);
end;

procedure IgnoresChanged(NetworkId: integer);
var
  L: TLink;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L <> nil then
      ReadIgnores(L);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure ForgetChannel(NetworkId: integer; const Name: string);
var
  L: TLink;
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    L := Find(NetworkId);
    if L = nil then
      Exit;
    I := L.Channels.IndexOf(FoldName(Name));
    if I >= 0 then
      L.Channels.Delete(I);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

initialization
  InitCriticalSection(Lock);
  InitCriticalSection(KeptLock);
  Links := TList.Create;
  Turns := TStringList.Create;
  Refusals := TStringList.Create;
  InitCriticalSection(SyncLock);
  Leavers := TStringList.Create;
  Started := GetTickCount64;
end.
