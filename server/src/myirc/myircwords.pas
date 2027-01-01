unit MyIrcWords;

{ The text side of My IRC, without a connection or a database: names as an
  IRC network compares them, long messages cut to its line length, whether
  a message names someone, and passwords left out of what is kept. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

// A nick or channel as the network compares it: {}|~ are the small letters
// of []\^ there.
function FoldName(const S: string): string;
function ValidNick(const S: string): boolean;
function ValidChannel(const S: string): boolean;
function IsChannelName(const S: string): boolean;
function ValidHost(const S: string): boolean;
{ Without line breaks and NULs, so that one line stays one line. }
function OneLine(const S: string): string;
{ Text in pieces of at most Most bytes, never inside a character, at a
  space where there is one near the end.  Nothing is lost but that space. }
function CutMessage(const Text: string; Most: integer): TStringArray;
{ Whether Nick is in Text as a word of its own. }
function NamesNick(const Text, Nick: string): boolean;
{ What is kept of a line sent to Target: the words after a command that
  takes a password become ****. }
function WithoutPassword(const Target, Text: string): string;
{ The same for a line sent as it is (/quote). }
function RawWithoutPassword(const Line: string): string;
{ The time= of a line's tags in seconds since 1970, 0 without one. }
function TagTime(const Line: string): int64;
function UnixNow: int64;
function UnixToIso(Seconds: int64): string;
{ At most Most bytes, never half a character. }
function CutText(const S: string; Most: integer): string;
{ The first words of a message, for quoting it. }
function FirstWords(const Text: string; Most: integer): string;

implementation

uses
  DateUtils;

function FoldName(const S: string): string;
var
  I: integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    case Result[I] of
      'A'..'Z': Result[I] := Chr(Ord(Result[I]) + 32);
      '[': Result[I] := '{';
      ']': Result[I] := '}';
      '\': Result[I] := '|';
      '^': Result[I] := '~';
    end;
end;

function ValidNick(const S: string): boolean;
var
  C: char;
begin
  Result := (S <> '') and (Length(S) <= 30) and not (S[1] in ['0'..'9', '-']);
  for C in S do
    if not (C in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '[', ']', '\', '`', '^', '{', '}', '|']) then
      Exit(False);
end;

function IsChannelName(const S: string): boolean;
begin
  Result := (S <> '') and (S[1] in ['#', '&', '+', '!']);
end;

function ValidChannel(const S: string): boolean;
var
  C: char;
begin
  Result := (Length(S) >= 2) and (Length(S) <= 80) and (S[1] in ['#', '&']);
  for C in S do
    if C in [#0..#32, ',', #127] then
      Exit(False);
end;

function ValidHost(const S: string): boolean;
var
  C: char;
begin
  Result := (S <> '') and (Length(S) <= 190) and (S[1] in ['A'..'Z', 'a'..'z', '0'..'9']);
  for C in S do
    if not (C in ['A'..'Z', 'a'..'z', '0'..'9', '.', '-']) then
      Exit(False);
end;

function OneLine(const S: string): string;
var
  I: integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if Result[I] in [#0, #10, #13] then
      Result[I] := ' ';
end;

function CutMessage(const Text: string; Most: integer): TStringArray;
var
  Rest: string;
  N, P: integer;
begin
  Result := nil;
  if Most < 16 then
    Most := 16;
  Rest := Text;
  while Length(Rest) > Most do
  begin
    N := Most;
    // the byte after the cut must start a character
    while (N > 1) and (Ord(Rest[N + 1]) and $C0 = $80) do
      Dec(N);
    P := N;
    while (P > N - 60) and (P > 1) and (Rest[P] <> ' ') do
      Dec(P);
    if (P > 1) and (P > N - 60) and (Rest[P] = ' ') then
    begin
      Result := Concat(Result, [Copy(Rest, 1, P - 1)]);
      Delete(Rest, 1, P);
    end
    else
    begin
      Result := Concat(Result, [Copy(Rest, 1, N)]);
      Delete(Rest, 1, N);
    end;
  end;
  if Rest <> '' then
    Result := Concat(Result, [Rest]);
end;

function NamesNick(const Text, Nick: string): boolean;
const
  // what a nick is made of; every byte of an accented letter counts as well
  Inside = ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '[', ']', '\', '`', '^', '{', '}', '|', #128..#255];
  Apostrophes = ['''', '`'];
var
  T, N: string;
  P, After: integer;

  function LetterAt(I: integer): boolean;
  begin
    Result := (I >= 1) and (I <= Length(T)) and (T[I] in Inside);
  end;

  { An apostrophe with a letter on its other side is inside a word: it's }
  function JoinedBefore: boolean;
  begin
    Result := (P > 2) and (T[P - 1] in Apostrophes) and LetterAt(P - 2);
  end;

  { ann's names ann; a typographic quote is three bytes and no letter }
  function QuoteAt(I: integer): boolean;
  begin
    Result := (Copy(T, I, 3) = #$E2#$80#$99) or (Copy(T, I, 3) = #$E2#$80#$98) or (Copy(T, I, 3) = #$E2#$80#$9C) or (Copy(T, I, 3) = #$E2#$80#$9D) or
      (Copy(T, I, 3) = #$E2#$80#$A6);
  end;

var
  FreeBefore, FreeAfter: boolean;
begin
  Result := False;
  if Nick = '' then
    Exit;
  T := FoldName(Text);
  N := FoldName(Nick);
  P := Pos(N, T);
  while P > 0 do
  begin
    After := P + Length(N);
    if (P > 3) and QuoteAt(P - 3) then
      FreeBefore := not LetterAt(P - 4)
    else
      FreeBefore := not LetterAt(P - 1) and not JoinedBefore;
    FreeAfter := not LetterAt(After) or QuoteAt(After);
    if FreeBefore and FreeAfter then
      Exit(True);
    P := Pos(N, T, P + 1);
  end;
end;

function IsService(const Target: string): boolean;
var
  Name: string;
begin
  Name := LowerCase(Copy(Target, 1, Pos('@', Target + '@') - 1));
  Result := Name.EndsWith('serv') or (Name = 'q') or (Name = 'x');
end;

function WithoutPassword(const Target, Text: string): string;
const
  // what a service may be told that holds no password; of the rest only the first word is kept
  Open: array[0..30] of string = ('HELP', 'INFO', 'CERT', 'LIST', 'STATUS', 'ACC', 'ACCESS', 'FLAGS', 'OP', 'DEOP', 'VOICE', 'DEVOICE', 'HALFOP', 'DEHALFOP',
    'INVITE', 'TOPIC', 'UPDATE', 'LISTCHANS', 'LISTLOGINS', 'WHOIS', 'WHY', 'CLEAR', 'KICK', 'BAN', 'UNBAN', 'QUIET', 'UNQUIET', 'AKICK', 'TAXONOMY', 'SET',
    'GETKEY');
  Secret: array[0..11] of string = ('IDENTIFY', 'ID', 'LOGIN', 'REGISTER', 'SETPASS', 'GHOST', 'RECOVER', 'REGAIN', 'RELEASE', 'AUTH', 'SIDENTIFY', 'DROP');
var
  Words: TStringArray;
  First, Word: string;
  I: integer;
begin
  Result := Text;
  if IsChannelName(Target) then
    Exit;
  Words := Trim(Text).Split([' '], TStringSplitOptions.ExcludeEmpty);
  if Length(Words) < 2 then
    Exit;
  First := UpperCase(Words[0].TrimLeft([':', '/']));
  for Word in Secret do
    if First = Word then
      Exit(Words[0] + ' ****');
  if First = 'SET' then
    for I := 1 to High(Words) - 1 do
      if Pos('PASS', UpperCase(Words[I])) > 0 then
        Exit(string.Join(' ', Words, 0, I + 1) + ' ****');
  if IsService(Target) then
  begin
    for Word in Open do
      if First = Word then
        Exit;
    Result := Words[0] + ' ****';
  end;
end;

function RawWithoutPassword(const Line: string): string;
var
  Words: TStringArray;
  Verb, Rest, Name, Said: string;
  P: integer;
begin
  Result := Line;
  Rest := Trim(Line);
  // tags and a prefix may come before the command
  while (Rest <> '') and (Rest[1] in [':', '@']) do
    Rest := Trim(Copy(Rest, Pos(' ', Rest + ' ') + 1, MaxInt));
  Words := Rest.Split([' '], TStringSplitOptions.ExcludeEmpty);
  if Length(Words) < 2 then
    Exit;
  Verb := UpperCase(Words[0]);
  case Verb of
    'PASS', 'OPER', 'AUTHENTICATE', 'IDENTIFY', 'REGISTER':
      Result := Words[0] + ' ****';
    'JOIN':
      if Length(Words) > 2 then
        Result := Words[0] + ' ' + Words[1] + ' ****';
    'NICKSERV', 'NS', 'PRIVMSG', 'NOTICE', 'SQUERY', 'CHANSERV', 'CS', 'AUTHSERV', 'AS':
    begin
      P := 1;
      if (Verb = 'PRIVMSG') or (Verb = 'NOTICE') or (Verb = 'SQUERY') then
        P := 2;
      if Length(Words) <= P then
        Exit;
      Rest := string.Join(' ', Words, P, Length(Words) - P);
      if Rest.StartsWith(':') then
        Delete(Rest, 1, 1);
      // each of several it goes to, or the service the command is named for
      Said := 'NickServ';
      if P = 2 then
        Said := Words[1];
      for Name in Said.Split([',']) do
        if WithoutPassword(Name, Rest) <> Rest then
        begin
          Result := string.Join(' ', Words, 0, P) + ' ' + WithoutPassword(Name, Rest);
          Exit;
        end;
    end;
  end;
end;

function UnixNow: int64;
begin
  Result := DateTimeToUnix(LocalTimeToUniversal(Now));
end;

function UnixToIso(Seconds: int64): string;
begin
  Result := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', UnixToDateTime(Seconds));
end;

function TagTime(const Line: string): int64;
var
  Tags, S: string;
  P: integer;
  Day, Clock: TDateTime;
begin
  Result := 0;
  if not Line.StartsWith('@') then
    Exit;
  Tags := ';' + Copy(Line, 2, Pos(' ', Line + ' ') - 2) + ';';
  P := Pos(';time=', Tags);
  if P = 0 then
    Exit;
  S := Copy(Tags, P + 6, 19);
  if (Length(S) = 19) and TryEncodeDate(StrToIntDef(Copy(S, 1, 4), 0), StrToIntDef(Copy(S, 6, 2), 0), StrToIntDef(Copy(S, 9, 2), 0), Day) and
    TryEncodeTime(StrToIntDef(Copy(S, 12, 2), 99), StrToIntDef(Copy(S, 15, 2), 99), StrToIntDef(Copy(S, 18, 2), 99), 0, Clock) then
    Result := DateTimeToUnix(Day + Clock);
end;

function CutText(const S: string; Most: integer): string;
begin
  Result := S;
  if Length(Result) <= Most then
    Exit;
  while (Most > 0) and (Ord(S[Most + 1]) and $C0 = $80) do
    Dec(Most);
  SetLength(Result, Most);
end;

function FirstWords(const Text: string; Most: integer): string;
var
  Parts: TStringArray;
begin
  Result := Trim(OneLine(Text));
  if Length(Result) <= Most then
    Exit;
  Parts := CutMessage(Result, Most);
  Result := Parts[0] + '...';
end;

end.
