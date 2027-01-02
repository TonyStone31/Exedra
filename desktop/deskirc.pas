unit DeskIrc;

{ My IRC without its window: what the server's list and lines mean, and the
  HTML the lines are shown as.  Names and words come from strangers on IRC:
  everything is escaped here, and only web addresses become links. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

type
  { One row on show: a line, or several joins and the like folded in one. }
  TIrcEntry = record
    Html: string;
    LineId: int64;    // the line, or the first one of a fold
    StartsDay, StartsNew: boolean;
  end;
  TIrcEntries = array of TIrcEntry;

  { The lines of one window, oldest first, and how they are drawn. }
  TIrcPage = class
  private
    FLines: TJSONArray;
    FPeople: TJSONArray;
    FOpen: TStringList;     // the ids in folds the reader opened
    FHere: TStringList;     // who is there, in small letters
    FLater: TStringList;    // an old nick and the one that came after it
    function FirstAfter(Id: int64): integer;
    function FoldEnd(First: integer): integer;
    function LineHtml(L: TJSONObject; const Now: string; InFold: boolean): string;
    function NameHtml(L: TJSONObject; const Now: string): string;
  public
    { the server has older ones }
    More: boolean;
    { the New messages line goes before the first talk after this one; 0 for none }
    NewAfter: int64;
    { this member's nick there }
    Me: string;
    { a conversation: every line is for the reader, so none is marked }
    Alone: boolean;
    Dark: boolean;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    { Adds copies of those not here yet, each in its place; returns how many
      of them are somebody else's talk. }
    function Add(List: TJSONArray): integer;
    { Takes the oldest off when more than Most are kept. }
    procedure Trim(Most, Leave: integer);
    function Count: integer;
    function Line(I: integer): TJSONObject;
    function Find(Id: int64): TJSONObject;
    function FirstId: int64;
    function LastId: int64;
    { Who is in the channel; nil while that is not known. }
    procedure SetPeople(List: TJSONArray);
    procedure ToggleFold(Id: int64);
    { Several lines drawn as one: it is about nobody in particular. }
    function ClosedFold(Id: int64): boolean;
    { What the one who said L is called now, as far as the lines tell. }
    function NowCalled(L: TJSONObject): string;
    { Opens the fold a line is in. }
    procedure Reveal(Id: int64);
    function Entries: TIrcEntries;
    { Who spoke, the last one first, without this member. }
    procedure Speakers(Into: TStrings);
  end;

{ Text without the color and style codes of IRC. }
function IrcPlain(const Text: string): string;
{ Text as HTML: escaped, its web addresses as links, and the nick Me in bold. }
function IrcHtml(const Text: string; const Me: string = ''; Dark: boolean = False): string;
{ What a line that is not talk says. }
function IrcEvent(L: TJSONObject): string;
function IrcTalk(L: TJSONObject): boolean;
{ A line whose like is folded together with it. }
function IrcFolds(L: TJSONObject): boolean;
function NickColor(const Nick: string; Dark: boolean): string;
{ The network's own robots, such as NickServ: nobody is waiting there. }
function IrcService(Buffer: TJSONObject): boolean;
{ How much in a window is for this member: everything in a private
  conversation, the mentions anywhere else, nothing when it is muted. }
function IrcForMe(Buffer: TJSONObject): integer;
{ Words that may hold a password or a key.  They are never kept, neither as
  a draft nor among what was sent. }
function IrcSecret(const Words, Kind, Name: string): boolean;
{ What a network's state is called; its own words when it has some. }
function IrcState(Net: TJSONObject): string;
{ The line under the name of a network's own window. }
function IrcServerNote(Net: TJSONObject): string;
{ A member's name as far as IRC takes it for a nick. }
function IrcNickFrom(const Name: string): string;
{ The address's length without the punctuation of the sentence around it. }
function AddressLength(const Url: string): integer;
function FindBuffer(Data: TJSONObject; Id: int64; out Net: TJSONObject): TJSONObject;
function ServerBuffer(Net: TJSONObject): TJSONObject;
{ The names and commands Start can grow to: the one who spoke last comes
  first.  AtStart says it is the first word, where a nick gets a colon. }
procedure IrcComplete(const Start: string; AtStart: boolean; Speakers, People, Channels: TStrings; const Me: string; Into: TStrings);
{ A list Name of Obj, or an empty one. }
function IrcList(Obj: TJSONObject; const Name: string): TJSONArray;

const
  IrcCommandNames: array[0..32] of string = ('/away', '/back', '/ban', '/bans', '/close', '/cs', '/deop', '/devoice', '/ignore', '/invite', '/join', '/kick', '/kickban',
    '/list', '/me', '/mode', '/msg', '/names', '/nick', '/notice', '/ns', '/op', '/part', '/query', '/quiet', '/quote', '/topic', '/unban', '/unignore', '/unquiet',
    '/voice', '/whois', '/help');

implementation

uses
  DateUtils, RegExpr, LazUTF8, DeskContent;

var
  NoItems: TJSONArray;

const
  MaxText = 8192;

function IrcList(Obj: TJSONObject; const Name: string): TJSONArray;
begin
  Result := NoItems;
  if (Obj <> nil) and (Obj.Find(Name) is TJSONArray) then
    Result := Obj.Arrays[Name];
end;

function Str(L: TJSONObject; const Name: string): string;
begin
  Result := JsonText(L, Name, MaxText);
end;

{ Ids are followed in order, so a line without a number is 0. }
function IdOf(L: TJSONObject): int64;
begin
  Result := 0;
  if L.Find('id') is TJSONNumber then
    Result := L.Get('id', int64(0));
end;

function IrcPlain(const Text: string): string;
var
  I, J: integer;

  function Digits(From, Most: integer): integer;
  begin
    Result := 0;
    while (Result < Most) and (From + Result <= Length(Text)) and (Text[From + Result] in ['0'..'9']) do
      Inc(Result);
  end;

  function HexColor(From: integer): boolean;
  var
    K: integer;
  begin
    Result := From + 5 <= Length(Text);
    for K := From to From + 5 do
      if Result and not (Text[K] in ['0'..'9', 'a'..'f', 'A'..'F']) then
        Result := False;
  end;

begin
  Result := '';
  I := 1;
  while I <= Length(Text) do
  begin
    case Text[I] of
      #3:
      begin
        // one or two digits for the ink, and after a comma for the paper
        J := Digits(I + 1, 2);
        Inc(I, J);
        if (J > 0) and (I + 1 <= Length(Text)) and (Text[I + 1] = ',') then
        begin
          J := Digits(I + 2, 2);
          if J > 0 then
            Inc(I, J + 1);
        end;
      end;
      #4:
        if HexColor(I + 1) then
        begin
          Inc(I, 6);
          if (I + 1 <= Length(Text)) and (Text[I + 1] = ',') and HexColor(I + 2) then
            Inc(I, 7);
        end;
      #0..#2, #5..#8, #10..#31, #127: ;
      else
        Result := Result + Text[I];
    end;
    Inc(I);
  end;
end;

function AddressLength(const Url: string): integer;

  function Many(Sign: char): integer;
  var
    K: integer;
  begin
    Result := 0;
    for K := 1 to AddressLength do
      if Url[K] = Sign then
        Inc(Result);
  end;

begin
  Result := Length(Url);
  while Result > 0 do
    case Url[Result] of
      '.', ',', ';', ':', '!', '?', '''', '"', '*': Dec(Result);
      // a closing bracket is the sentence's, unless the address opened it
      ')':
        if Many('(') < Many(')') then
          Dec(Result)
        else
          Break;
      ']':
        if Many('[') < Many(']') then
          Dec(Result)
        else
          Break;
      else
        Break;
    end;
end;

{ Words without an address in them, the nick Me bold where it stands alone. }
function MarkMe(const Words, Me: string; Dark: boolean): string;
const
  Ink: array[boolean] of string = ('#2c63d6', '#82aaff');
  Inside = ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '[', ']', '\', '`', '^', '{', '}', '|', #128..#255];
var
  Low, LowMe: string;
  At, Done: integer;
begin
  Result := '';
  Done := 1;
  // ASCII only, so that the places stay those of Words
  Low := LowerCase(Words);
  LowMe := LowerCase(Me);
  if Me <> '' then
  begin
    At := Pos(LowMe, Low);
    while At > 0 do
    begin
      if ((At = 1) or not (Words[At - 1] in Inside)) and ((At + Length(Me) > Length(Words)) or not (Words[At + Length(Me)] in Inside)) then
      begin
        Result := Result + HtmlEscape(Copy(Words, Done, At - Done)) + '<b style="color: ' + Ink[Dark] + '">' + HtmlEscape(Copy(Words, At, Length(Me))) + '</b>';
        Done := At + Length(Me);
      end;
      At := Pos(LowMe, Low, At + Length(Me));
    end;
  end;
  Result := Result + HtmlEscape(Copy(Words, Done, Length(Words)));
end;

function IrcHtml(const Text: string; const Me: string; Dark: boolean): string;
var
  Words, Low: string;
  At, Done, Stop, Size, Secure: integer;
  Url: string;
begin
  Result := '';
  Words := IrcPlain(Text);
  Low := LowerCase(Words);
  Done := 1;
  repeat
    At := Pos('http://', Low, Done);
    Secure := Pos('https://', Low, Done);
    if (At = 0) or ((Secure > 0) and (Secure < At)) then
      At := Secure;
    if At = 0 then
      Break;
    Stop := At;
    while (Stop <= Length(Words)) and not (Words[Stop] in [#0..' ', '<', '>', '"']) do
      Inc(Stop);
    Url := Copy(Words, At, Stop - At);
    Size := AddressLength(Url);
    SetLength(Url, Size);
    Result := Result + MarkMe(Copy(Words, Done, At - Done), Me, Dark);
    if (Size > Pos('://', Url) + 2) and WebAddress(Url) then
    begin
      Result := Result + '<a href="' + HtmlEscape(Url) + '">' + HtmlEscape(Url) + '</a>';
      Done := At + Size;
    end
    else
    begin
      Result := Result + HtmlEscape(Copy(Words, At, 4));
      Done := At + 4;
    end;
  until False;
  Result := Result + MarkMe(Copy(Words, Done, Length(Words)), Me, Dark);
end;

function IrcTalk(L: TJSONObject): boolean;
var
  Kind: string;
begin
  Kind := Str(L, 'kind');
  Result := (Kind = 'msg') or (Kind = 'action') or (Kind = 'notice');
end;

function IrcFolds(L: TJSONObject): boolean;
var
  Kind: string;
begin
  Kind := Str(L, 'kind');
  Result := (Kind = 'join') or (Kind = 'part') or (Kind = 'quit') or (Kind = 'nick') or (Kind = 'mode') or (Kind = 'whois');
end;

function IrcEvent(L: TJSONObject): string;
var
  Kind, Nick, Text: string;
  At: integer;
begin
  Kind := Str(L, 'kind');
  Nick := Str(L, 'nick');
  Text := Str(L, 'text');
  Result := Text;
  case Kind of
    'join': Result := Nick + ' joined';
    'part': Result := Nick + ' left';
    'quit': Result := Nick + ' quit';
    'nick': Result := Nick + ' is now ' + Text;
    'topic':
      if Text = '' then
        Result := Nick + ' removed the topic'
      else
        Result := Nick + ' set the topic: ' + Text;
    'mode':
      if Nick = '' then
        Result := 'Mode ' + Text
      else
        Result := Nick + ' set mode ' + Text;
    'kick':
    begin
      At := Pos(': ', Text);
      if At = 0 then
        Result := Nick + ' removed ' + Text.TrimRight([':'])
      else
        Result := Nick + ' removed ' + Copy(Text, 1, At - 1) + ' (' + Copy(Text, At + 2, Length(Text)) + ')';
    end;
  end;
  if ((Kind = 'part') or (Kind = 'quit')) and (Text <> '') then
    Result := Result + ' (' + Text + ')';
end;

{ The web page's color for a name: the same person has the same one in both. }
function NickColor(const Nick: string; Dark: boolean): string;
const
  Colors: array[boolean, 0..9] of string = (('#2c63d6', '#0a7a70', '#8f3fb6', '#b65a00', '#1d7d4f', '#cf3c3c', '#955d00', '#5e51c6', '#af3e79', '#1b6fa3'),
    ('#82aaff', '#3fd1c0', '#c792ea', '#f7a35c', '#9ccc65', '#ff6b6b', '#f2b042', '#a59ef5', '#e37fab', '#61bee0'));
var
  H: longword;
  C: widechar;
begin
  H := 2166136261;
  {$push}
  {$Q-}
  {$R-}
  for C in UTF8Decode(UTF8LowerCase(Nick)) do
    // the second half of a pair does not count, as on the page
    if (Ord(C) < $DC00) or (Ord(C) > $DFFF) then
      H := longword((H xor Ord(C)) * longword(16777619));
  {$pop}
  Result := Colors[Dark, (H mod 360) mod 10];
end;

function IrcService(Buffer: TJSONObject): boolean;
var
  Name: string;
begin
  Name := LowerCase(Str(Buffer, 'name'));
  Result := False;
  if Str(Buffer, 'kind') <> 'query' then
    Exit;
  case Name of
    'nickserv', 'chanserv', 'saslserv', 'memoserv', 'hostserv', 'groupserv', 'botserv', 'operserv', 'helpserv', 'infoserv', 'statserv', 'alisserv', 'alis': Result := True;
  end;
end;

function IrcForMe(Buffer: TJSONObject): integer;
begin
  Result := Buffer.Get('mentions', 0);
  if Buffer.Get('muted', False) or IrcService(Buffer) then
    Result := 0
  else if Str(Buffer, 'kind') = 'query' then
    Result := Buffer.Get('unread', 0);
end;

function Matches(const Pattern, Text: string): boolean;
var
  Rule: TRegExpr;
begin
  Rule := TRegExpr.Create(Pattern);
  try
    Rule.ModifierI := True;
    Rule.ModifierM := True;
    Result := Rule.Exec(Text);
  finally
    Rule.Free;
  end;
end;

function IrcSecret(const Words, Kind, Name: string): boolean;
begin
  Result := (Kind = 'query') and Matches('^([a-z]+serv|q|x)$', Name);
  if not Result then
    Result := Matches('^[ \t]*/((ns|cs|os|nickserv|chanserv|identify|quote|raw|pass|oper)(\s|$)' + '|(msg|query|notice|m|q)\s+([a-z]+serv|q|x)(@\S*)?(\s|$)' +
      '|(join|j)\s+\S+\s+\S)', Words);
end;

function IrcState(Net: TJSONObject): string;
begin
  Result := IrcPlain(Str(Net, 'status'));
  if Result <> '' then
    Exit;
  case Str(Net, 'state') of
    'on': Result := 'Connected';
    'queued': Result := 'Waiting for its turn to connect';
    'connecting': Result := 'Connecting...';
    'waiting': Result := 'Waiting to try again';
    else
      Result := 'Not connected';
  end;
end;

function IrcServerNote(Net: TJSONObject): string;
begin
  Result := IrcState(Net);
  if Str(Net, 'state') <> 'on' then
    Exit;
  // the server's words often have the nick in them already
  if Pos(LowerCase(Str(Net, 'me')), LowerCase(Result)) = 0 then
    Result := Result + '. You are ' + Str(Net, 'me');
  Result := Result + '.';
  if Str(Net, 'account') <> '' then
    Result := Result + ' Logged in as ' + Str(Net, 'account') + '.';
  if Net.Get('certificate', False) then
    Result := Result + ' The site logs you in automatically.';
  if not SameText(Str(Net, 'me'), Str(Net, 'nick')) then
    Result := Result + ' The nick you want is ' + Str(Net, 'nick') + '.';
end;

function IrcNickFrom(const Name: string): string;
var
  C: char;
begin
  Result := '';
  for C in Name do
    if (C in ['A'..'Z', 'a'..'z', '_', '[', ']', '\', '`', '^', '{', '}', '|']) or ((Result <> '') and (C in ['0'..'9', '-'])) then
      Result := Result + C;
  Result := Copy(Result, 1, 16);
end;

function FindBuffer(Data: TJSONObject; Id: int64; out Net: TJSONObject): TJSONObject;
var
  N, B: TJSONEnum;
begin
  Result := nil;
  Net := nil;
  for N in IrcList(Data, 'networks') do
    for B in IrcList(TJSONObject(N.Value), 'buffers') do
      if IdOf(TJSONObject(B.Value)) = Id then
      begin
        Net := TJSONObject(N.Value);
        Exit(TJSONObject(B.Value));
      end;
end;

function ServerBuffer(Net: TJSONObject): TJSONObject;
var
  B: TJSONEnum;
begin
  Result := nil;
  for B in IrcList(Net, 'buffers') do
    if Str(TJSONObject(B.Value), 'kind') = 'server' then
      Exit(TJSONObject(B.Value));
end;

procedure IrcComplete(const Start: string; AtStart: boolean; Speakers, People, Channels: TStrings; const Me: string; Into: TStrings);

  procedure Take(List: TStrings; const After: string);
  var
    Name: string;
  begin
    for Name in List do
      if UTF8LowerCase(Name).StartsWith(UTF8LowerCase(Start)) and not SameText(Name, Me) and (Into.IndexOf(Name + After) < 0) then
        Into.Add(Name + After);
  end;

var
  Command, After: string;
begin
  Into.Clear;
  if Start = '' then
    Exit;
  if AtStart and (Start[1] = '/') then
  begin
    for Command in IrcCommandNames do
      if Command.StartsWith(LowerCase(Start)) then
        Into.Add(Command + ' ');
    Exit;
  end;
  if Start[1] in ['#', '&', '+', '!'] then
  begin
    Take(Channels, ' ');
    Exit;
  end;
  After := ' ';
  if AtStart then
    After := ': ';
  Take(Speakers, After);
  Take(People, After);
end;

{ TIrcPage }

constructor TIrcPage.Create;
begin
  FLines := TJSONArray.Create;
  FOpen := TStringList.Create;
  FOpen.Sorted := True;
  FOpen.Duplicates := dupIgnore;
  FHere := TStringList.Create;
  FHere.Sorted := True;
  FHere.Duplicates := dupIgnore;
  FLater := TStringList.Create;
end;

destructor TIrcPage.Destroy;
begin
  FPeople.Free;
  FLater.Free;
  FHere.Free;
  FOpen.Free;
  FLines.Free;
  inherited Destroy;
end;

procedure TIrcPage.Clear;
begin
  FLines.Clear;
  FOpen.Clear;
  SetPeople(nil);
  More := True;
  NewAfter := 0;
end;

function TIrcPage.Count: integer;
begin
  Result := FLines.Count;
end;

function TIrcPage.Line(I: integer): TJSONObject;
begin
  Result := TJSONObject(FLines[I]);
end;

{ The place of the first line with a higher id than Id. }
function TIrcPage.FirstAfter(Id: int64): integer;
var
  Low, Mid: integer;
begin
  Low := 0;
  Result := FLines.Count;
  while Low < Result do
  begin
    Mid := (Low + Result) div 2;
    if IdOf(Line(Mid)) > Id then
      Result := Mid
    else
      Low := Mid + 1;
  end;
end;

function TIrcPage.Find(Id: int64): TJSONObject;
var
  I: integer;
begin
  Result := nil;
  I := FirstAfter(Id) - 1;
  if (I >= 0) and (IdOf(Line(I)) = Id) then
    Result := Line(I);
end;

function TIrcPage.FirstId: int64;
begin
  Result := 0;
  if Count > 0 then
    Result := IdOf(Line(0));
end;

function TIrcPage.LastId: int64;
begin
  Result := 0;
  if Count > 0 then
    Result := IdOf(Line(Count - 1));
end;

function TIrcPage.Add(List: TJSONArray): integer;
var
  Item: TJSONEnum;
  L: TJSONObject;
  Id: int64;
begin
  Result := 0;
  for Item in List do
  begin
    if not (Item.Value is TJSONObject) then
      Continue;
    L := TJSONObject(Item.Value);
    Id := IdOf(L);
    if (Id <= 0) or (Find(Id) <> nil) then
      Continue;
    FLines.Insert(FirstAfter(Id), L.Clone);
    if IrcTalk(L) and not L.Get('self', False) then
      Inc(Result);
  end;
end;

procedure TIrcPage.Trim(Most, Leave: integer);
begin
  if Count <= Most then
    Exit;
  while Count > Leave do
    FLines.Delete(0);
  More := True;
end;

procedure TIrcPage.SetPeople(List: TJSONArray);
var
  Item: TJSONEnum;
begin
  FreeAndNil(FPeople);
  FHere.Clear;
  if List = nil then
    Exit;
  FPeople := List.Clone as TJSONArray;
  for Item in FPeople do
    if Item.Value is TJSONObject then
      FHere.AddObject(UTF8LowerCase(Str(TJSONObject(Item.Value), 'name')), Item.Value);
end;

{ Past the last line that is drawn in one with First. }
function TIrcPage.FoldEnd(First: integer): integer;

  function Whom(L: TJSONObject): string;
  begin
    Result := '';
    if Str(L, 'kind') = 'whois' then
      Result := Str(L, 'nick');
  end;

var
  Day: TDateTime;
begin
  Result := First + 1;
  Day := Trunc(UniversalTimeToLocal(ISO8601ToDateDef(Str(Line(First), 'at'), 0)));
  while (Result < Count) and IrcFolds(Line(Result)) and (Whom(Line(Result)) = Whom(Line(First))) and
    (Trunc(UniversalTimeToLocal(ISO8601ToDateDef(Str(Line(Result), 'at'), 0))) = Day) do
    Inc(Result);
end;

procedure TIrcPage.ToggleFold(Id: int64);
var
  I, First, Stop: integer;
  Open: boolean;
begin
  First := FirstAfter(Id) - 1;
  if (First < 0) or not IrcFolds(Line(First)) then
    Exit;
  Stop := FoldEnd(First);
  Open := False;
  for I := First to Stop - 1 do
    Open := Open or (FOpen.IndexOf(IntToStr(IdOf(Line(I)))) >= 0);
  for I := First to Stop - 1 do
    if not Open then
      FOpen.Add(IntToStr(IdOf(Line(I))))
    else if FOpen.IndexOf(IntToStr(IdOf(Line(I)))) >= 0 then
      FOpen.Delete(FOpen.IndexOf(IntToStr(IdOf(Line(I)))));
end;

function TIrcPage.ClosedFold(Id: int64): boolean;
var
  I, First: integer;
begin
  First := FirstAfter(Id) - 1;
  if (First < 0) or not IrcFolds(Line(First)) then
    Exit(False);
  Result := FoldEnd(First) > First + 1;
  for I := First to FoldEnd(First) - 1 do
    if FOpen.IndexOf(IntToStr(IdOf(Line(I)))) >= 0 then
      Result := False;
end;

function TIrcPage.NowCalled(L: TJSONObject): string;
var
  I: integer;
begin
  Result := Str(L, 'nick');
  // who is there under the old nick is taken at their word, as in the lines
  if (FPeople = nil) or (FHere.IndexOf(UTF8LowerCase(Result)) >= 0) then
    Exit;
  for I := FirstAfter(IdOf(L)) to Count - 1 do
    if (Str(Line(I), 'kind') = 'nick') and SameText(Str(Line(I), 'nick'), Result) then
      Result := Str(Line(I), 'text');
end;

procedure TIrcPage.Reveal(Id: int64);
begin
  FOpen.Add(IntToStr(Id));
end;

{ A name in a line: its rank before it, and after it whether they are here. }
function TIrcPage.NameHtml(L: TJSONObject; const Now: string): string;
const
  Op: array[boolean] of string = ('#cf3c3c', '#ff6b6b');
  Voice: array[boolean] of string = ('#0a7a70', '#3fd1c0');
  Gone: array[boolean] of string = ('#a0a8b4', '#5f6b7e');
var
  Nick, Rank, Dot, Mark: string;
  I: integer;
  P: TJSONObject;
begin
  Nick := Str(L, 'nick');
  Mark := '';
  Dot := '';
  // a server's name has a dot, which no nick has
  if (FPeople <> nil) and (Pos('.', Nick) = 0) then
  begin
    Dot := Gone[Dark];
    I := FHere.IndexOf(UTF8LowerCase(Now));
    if I >= 0 then
    begin
      P := TJSONObject(FHere.Objects[I]);
      Rank := Str(P, 'rank');
      if Rank = 'operator' then
        Mark := '<b style="color: ' + Op[Dark] + '">@</b>'
      else if Rank = 'voice' then
        Mark := '<b style="color: ' + Voice[Dark] + '">+</b>';
      Dot := '#2fa866';
      if P.Get('away', False) then
        Dot := '#e09a1a';
    end;
    Dot := '<span class="dot" style="color: ' + Dot + '">&#9679;</span>';
  end;
  Result := Mark + '<a class="nick" href="nick:' + IntToStr(IdOf(L)) + '" style="color: ' + NickColor(Nick, Dark) + '">' + HtmlEscape(IrcPlain(Nick)) + '</a>' + Dot;
end;

function TIrcPage.LineHtml(L: TJSONObject; const Now: string; InFold: boolean): string;
var
  Kind, Cls, Who, Words: string;
  At: TDateTime;
begin
  Kind := Str(L, 'kind');
  Cls := 'l';
  Who := '';
  if IrcTalk(L) then
  begin
    Words := IrcHtml(Str(L, 'text'), '', Dark);
    if L.Get('mention', False) and not Alone then
    begin
      Words := IrcHtml(Str(L, 'text'), Me, Dark);
      Cls := 'l me';
    end;
    Who := NameHtml(L, Now);
    if Kind = 'action' then
    begin
      Words := '<i>' + Who + ' ' + Words + '</i>';
      Who := '*';
    end
    else if Kind = 'notice' then
    begin
      Words := Who + ' ' + Words;
      Who := 'notice';
      Cls := Cls + ' notice';
    end;
  end
  else
  begin
    Words := IrcHtml(IrcEvent(L));
    Cls := 'l event';
    if Kind = 'error' then
      Cls := 'l event error';
  end;
  if InFold then
    Cls := Cls + ' in';
  Result := '';
  if TryISO8601ToDate(Str(L, 'at'), At, True) then
    Result := FormatDateTime('hh:nn', UniversalTimeToLocal(At));
  Result := '<div class="' + Cls + '"><span class="t">' + Result + '</span><span class="w">' + Who + '</span><span class="s">' + Words + '</span></div>';
end;

function TIrcPage.Entries: TIrcEntries;
var
  Used: integer;
  Names: TStringArray;

  procedure Put(const Html: string; L: TJSONObject; StartsDay, StartsNew: boolean);
  begin
    if Used = Length(Result) then
      SetLength(Result, Used * 2 + 64);
    Result[Used].Html := Html;
    Result[Used].LineId := IdOf(L);
    Result[Used].StartsDay := StartsDay;
    Result[Used].StartsNew := StartsNew;
    Inc(Used);
  end;

  { What a fold says while it is closed. }
  function FoldWords(First, Stop: integer): string;
  var
    I, Joined, Left, Nicks, Modes: integer;
    Nick, Fact: string;

    procedure Say(N: integer; const One, Many: string);
    begin
      if N = 0 then
        Exit;
      if Result <> '' then
        Result := Result + ', ';
      if N = 1 then
        Result := Result + '1 ' + One
      else
        Result := Result + IntToStr(N) + ' ' + Many;
    end;

  begin
    Result := '';
    Joined := 0;
    Left := 0;
    Nicks := 0;
    Modes := 0;
    for I := First to Stop - 1 do
      case Str(Line(I), 'kind') of
        'join': Inc(Joined);
        'part', 'quit': Inc(Left);
        'nick': Inc(Nicks);
        'mode': Inc(Modes);
        'whois':
        begin
          // what is asked for most: the account, away, and how long silent
          Nick := Str(Line(I), 'nick');
          Fact := Str(Line(I), 'text');
          if Fact.StartsWith(Nick + ' ') then
            Delete(Fact, 1, Length(Nick) + 1);
          if Fact.StartsWith('is logged in as') or Fact.StartsWith('is away') then
            Delete(Fact, 1, 3)
          else if Fact.StartsWith('has been idle') then
            Delete(Fact, 1, 9)
          else
            Continue;
          if Result <> '' then
            Result := Result + ', ';
          Result := Result + IrcPlain(Fact);
        end;
      end;
    if Str(Line(First), 'kind') = 'whois' then
    begin
      if Result <> '' then
        Result := ': ' + Result;
      Exit('Who is ' + IrcPlain(Str(Line(First), 'nick')) + Result);
    end;
    Say(Joined, 'joined', 'joined');
    Say(Left, 'left', 'left');
    Say(Nicks, 'changed nick', 'changed nick');
    Say(Modes, 'mode change', 'mode changes');
  end;

  { What each who spoke is called now, found from the newest line back. }
  procedure FindNames;
  var
    K: integer;
    Nick: string;
  begin
    FLater.Clear;
    SetLength(Names, Count);
    for K := Count - 1 downto 0 do
    begin
      Nick := Str(Line(K), 'nick');
      if Str(Line(K), 'kind') = 'nick' then
      begin
        if FLater.Values[Str(Line(K), 'text')] <> '' then
          FLater.Values[Nick] := FLater.Values[Str(Line(K), 'text')]
        else
          FLater.Values[Nick] := Str(Line(K), 'text');
      end
      else if Line(K).Get('self', False) and (Me <> '') then
        Nick := Me
      else if (FPeople <> nil) and (FHere.IndexOf(UTF8LowerCase(Nick)) < 0) and (FLater.Values[Nick] <> '') then
        Nick := FLater.Values[Nick];
      Names[K] := Nick;
    end;
  end;

var
  I, J, Stop: integer;
  Open, NewDrawn, StartsDay, StartsNew: boolean;
  Day, LastDay: TDateTime;
  Arrow: string;
begin
  Result := nil;
  Names := nil;
  FindNames;
  Used := 0;
  LastDay := -1;
  // unread lines that begin further back have no line over them yet
  NewDrawn := (NewAfter = 0) or (More and (FirstId > NewAfter));
  I := 0;
  while I < Count do
  begin
    Day := Trunc(UniversalTimeToLocal(ISO8601ToDateDef(Str(Line(I), 'at'), 0)));
    StartsDay := Day <> LastDay;
    LastDay := Day;
    StartsNew := not NewDrawn and (IdOf(Line(I)) > NewAfter) and IrcTalk(Line(I)) and not Line(I).Get('self', False);
    NewDrawn := NewDrawn or StartsNew;
    Stop := I + 1;
    if IrcFolds(Line(I)) then
      Stop := FoldEnd(I);
    if Stop = I + 1 then
      Put(LineHtml(Line(I), Names[I], False), Line(I), StartsDay, StartsNew)
    else
    begin
      Open := False;
      for J := I to Stop - 1 do
        Open := Open or (FOpen.IndexOf(IntToStr(IdOf(Line(J)))) >= 0);
      Arrow := '&#9656;';
      if Open then
        Arrow := '&#9662;';
      Put('<div class="l event"><span class="t"></span><span class="w">' + Arrow + '</span><span class="s"><a class="fold" href="fold:' +
        IntToStr(IdOf(Line(I))) + '">' + HtmlEscape(FoldWords(I, Stop)) + '</a></span></div>', Line(I), StartsDay, StartsNew);
      if Open then
        for J := I to Stop - 1 do
          Put(LineHtml(Line(J), '', True), Line(J), False, False);
    end;
    I := Stop;
  end;
  SetLength(Result, Used);
end;

procedure TIrcPage.Speakers(Into: TStrings);
var
  I: integer;
begin
  Into.Clear;
  for I := Count - 1 downto 0 do
    if IrcTalk(Line(I)) and not Line(I).Get('self', False) and (Into.IndexOf(Str(Line(I), 'nick')) < 0) then
      Into.Add(Str(Line(I), 'nick'));
end;

initialization
  NoItems := TJSONArray.Create;

finalization
  NoItems.Free;
end.
