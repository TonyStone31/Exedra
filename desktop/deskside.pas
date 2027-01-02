unit DeskSide;

{ The left column's rows, from what the server says: the site's channels and
  conversations in their groups, and the networks of My IRC.  Nothing is
  drawn here (DeskRoomList does that), so it can be checked on its own. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Contnrs, fpjson, DeskContent;

type
  { A group's heading, an IRC network, a heading under one, a channel, a
    person, an IRC window, a notice, and something to do. }
  TSideKind = (skGroup, skNet, skSub, skRoom, skPerson, skWindow, skNotice, skAction);

  TSideRow = class
  public
    Kind: TSideKind;
    { What a click opens: a channel, '@name', 'irc:12', 'new:irc'; '' for a heading. }
    Key: string;
    Text: string;
    { What a click on the heading or its arrow folds; '' for nothing. }
    Fold: string;
    Folded: boolean;
    { An icon's address, and whose first letter stands in for it. }
    Picture, Letter: string;
    Image: integer;
    Locked, Dim, Slanted, Strong: boolean;
    Count: integer;
    { Waits for this member: red.  At puts an @ before the number. }
    Hot, At: boolean;
    Status: TMemberStatus;
    HasMenu: boolean;
    Hint: string;
  end;

  TSideRows = class(TObjectList)
  private
    function GetRow(I: integer): TSideRow;
  public
    function Put(Kind: TSideKind; const Key, Text: string): TSideRow;
    function IndexOfKey(const Key: string): integer;
    property Row[I: integer]: TSideRow read GetRow; default;
  end;

  TStatusOf = function(const Who: string): TMemberStatus of object;

{ Whether the group Key is folded; Start says so until the reader chose. }
function IsFolded(Folds: TStrings; const Key: string; Start: boolean = False): boolean;
{ The site's own tab.  Words leaves only the rows with them in their name;
  Open is the channel or conversation on show. }
procedure SiteRows(Rooms, Dms, Notices: TJSONArray; Folds: TStrings; const Words, Open: string; StatusOf: TStatusOf; Into: TSideRows);
{ The networks of My IRC.  Open is the window on show, 0 for none; Seen
  says it is being looked at, which counts as read. }
procedure IrcRows(Data: TJSONObject; Folds: TStrings; const Words: string; Open: int64; Seen: boolean; Into: TSideRows);
{ What waits for the member on a tab, and whether anything is new there. }
procedure SiteWaiting(Rooms, Dms: TJSONArray; out ForMe: integer; out News: boolean);
procedure IrcWaiting(Data: TJSONObject; Open: int64; Seen: boolean; out ForMe: integer; out News: boolean);
function CountText(N: integer): string;

implementation

uses
  LazUTF8, DeskActions, DeskIrc;

function TSideRows.GetRow(I: integer): TSideRow;
begin
  Result := TSideRow(Items[I]);
end;

function TSideRows.Put(Kind: TSideKind; const Key, Text: string): TSideRow;
begin
  Result := TSideRow.Create;
  Result.Kind := Kind;
  Result.Key := Key;
  Result.Text := Text;
  Result.Image := -1;
  Result.Status := msUnknown;
  Add(Result);
end;

function TSideRows.IndexOfKey(const Key: string): integer;
begin
  Result := Count - 1;
  while (Result >= 0) and ((Key = '') or (Row[Result].Key <> Key)) do
    Dec(Result);
end;

function CountText(N: integer): string;
begin
  Result := IntToStr(N);
  if N > 99 then
    Result := '99+';
end;

function IsFolded(Folds: TStrings; const Key: string; Start: boolean): boolean;
begin
  Result := Start;
  if Folds.IndexOfName(Key) >= 0 then
    Result := Folds.Values[Key] = '1';
end;

function Fits(const Words, Name: string): boolean;
begin
  Result := (Words = '') or (Pos(UTF8LowerCase(Words), UTF8LowerCase(Name)) > 0);
end;

type
  TRoomGroup = (rgChannel, rgBench, rgRelay, rgShelf);

function GroupOf(R: TJSONObject): TRoomGroup;
begin
  Result := rgChannel;
  if R.Get('bridge', '') = 'irc' then
    Result := rgRelay
  else if R.Get('private', False) then
    Result := rgChannel
  else if R.Get('kind', '') = 'bench' then
    Result := rgBench
  else if R.Get('kind', 'channel') <> 'channel' then
    Result := rgShelf;
end;

procedure SiteRows(Rooms, Dms, Notices: TJSONArray; Folds: TStrings; const Words, Open: string; StatusOf: TStatusOf; Into: TSideRows);
var
  Head: TSideRow;
  Folded: boolean;

{ A group's heading goes in with its first row. }
  procedure Begins(const Title, Key: string; Start: boolean);
  begin
    if Head <> nil then
      Exit;
    Folded := (Words = '') and IsFolded(Folds, Key, Start);
    Head := Into.Put(skGroup, '', Title);
    Head.Fold := Key;
    Head.Folded := Folded;
  end;

  procedure Group(Which: TRoomGroup; const Title, Key: string; Start: boolean);
  var
    Item: TJSONEnum;
    R: TJSONObject;
    Row: TSideRow;
    Slug, Name: string;
    Unread, Mentions: integer;
  begin
    Head := nil;
    for Item in Rooms do
    begin
      R := TJSONObject(Item.Value);
      Slug := R.Get('slug', '');
      Name := R.Get('title', Slug);
      if (GroupOf(R) <> Which) or not Fits(Words, Name) then
        Continue;
      Begins(Title, Key, Start);
      Unread := RoomUnread(R);
      Mentions := RoomMentions(R);
      if Folded and (Slug <> Open) then
      begin
        if Mentions > 0 then
        begin
          if not Head.Hot then
            Head.Count := 0;
          Head.Hot := True;
          Head.At := True;
          Inc(Head.Count, Mentions);
        end
        else if not Head.Hot then
          Inc(Head.Count, Unread);
        Continue;
      end;
      Row := Into.Put(skRoom, Slug, Name);
      Row.Picture := R.Get('avatar', '');
      Row.Locked := R.Get('private', False);
      Row.HasMenu := True;
      Row.Dim := NotifyMode(R) = 'none';
      Row.Strong := Unread > 0;
      Row.Count := Unread;
      if Mentions > 0 then
      begin
        Row.Count := Mentions;
        Row.Hot := True;
        Row.At := True;
      end;
    end;
  end;

var
  Item: TJSONEnum;
  D: TJSONObject;
  Row: TSideRow;
  Who: string;
begin
  Group(rgChannel, 'Channels', 'channels', False);
  Head := nil;
  for Item in Dms do
  begin
    D := TJSONObject(Item.Value);
    Who := D.Get('name', '');
    if (Who = '') or not Fits(Words, Who) then
      Continue;
    Begins('Private', 'private', False);
    if Folded and (('@' + Who) <> Open) then
    begin
      Inc(Head.Count, D.Get('unread', 0));
      Head.Hot := True;
      Continue;
    end;
    Row := Into.Put(skPerson, '@' + Who, Who);
    Row.Picture := D.Get('avatar', '');
    Row.Letter := Who;
    Row.HasMenu := True;
    Row.Count := D.Get('unread', 0);
    Row.Hot := True;
    Row.Strong := Row.Count > 0;
    if Assigned(StatusOf) then
      Row.Status := StatusOf(Who);
  end;
  Group(rgBench, 'Benches', 'benches', True);
  Group(rgRelay, 'IRC relay (read only)', 'relay', False);
  Group(rgShelf, 'Shelves', 'shelves', False);
  Head := nil;
  for Item in Notices do
  begin
    D := TJSONObject(Item.Value);
    Who := JsonText(D, 'text', 300);
    if (Who = '') or not Fits(Words, Who) then
      Continue;
    Begins('Notices', 'notices', False);
    if Folded then
      Inc(Head.Count)
    else
    begin
      Row := Into.Put(skNotice, 'note:' + IntToStr(D.Get('id', 0)), Who);
      Row.Hint := Who;
    end;
  end;
end;

procedure IrcRows(Data: TJSONObject; Folds: TStrings; const Words: string; Open: int64; Seen: boolean; Into: TSideRows);
var
  N: TJSONObject;
  NetKey: string;

  function Here(B: TJSONObject): boolean;
  begin
    Result := (Open <> 0) and (B.Get('id', int64(0)) = Open);
  end;

  { Not counted: muted, or open and looked at. }
  function Quiet(B: TJSONObject): boolean;
  begin
    Result := B.Get('muted', False) or (Here(B) and Seen);
  end;

  function NameOf(B: TJSONObject): string;
  begin
    Result := IrcPlain(B.Get('name', ''));
    if B.Get('kind', '') = 'server' then
      Result := IrcPlain(N.Get('name', ''));
  end;

  procedure AddWindow(B: TJSONObject);
  var
    Row: TSideRow;
    Name: string;
  begin
    Name := NameOf(B);
    if B.Get('kind', '') = 'channel' then
    begin
      Row := Into.Put(skWindow, 'irc:' + IntToStr(B.Get('id', int64(0))), Name);
      if Name.StartsWith('#') then
        Row.Text := Copy(Name, 2, Length(Name));
      Row.Dim := not B.Get('joined', True);
      Row.Slanted := Row.Dim;
    end
    else
    begin
      Row := Into.Put(skPerson, 'irc:' + IntToStr(B.Get('id', int64(0))), Name);
      Row.Letter := Name;
    end;
    Row.Hint := IrcPlain(B.Get('problem', ''));
    Row.HasMenu := True;
    if B.Get('muted', False) then
      Row.Dim := True;
    if Quiet(B) then
      Exit;
    Row.Count := IrcForMe(B);
    Row.Hot := Row.Count > 0;
    Row.At := Row.Hot and (Row.Kind = skWindow);
    if Row.Count = 0 then
      Row.Count := B.Get('unread', 0);
    Row.Strong := Row.Count > 0;
  end;

  { The people written with, or the network's robots, under their heading. }
  procedure Queries(Services: boolean; const Title, Key: string);
  var
    Item: TJSONEnum;
    B: TJSONObject;
    Head: TSideRow;
    Folded: boolean;
  begin
    Head := nil;
    Folded := (Words = '') and IsFolded(Folds, Key, Services);
    for Item in IrcList(N, 'buffers') do
    begin
      B := TJSONObject(Item.Value);
      if (B.Get('kind', '') <> 'query') or (IrcService(B) <> Services) or not Fits(Words, NameOf(B)) then
        Continue;
      if Head = nil then
      begin
        Head := Into.Put(skSub, '', Title);
        Head.Fold := Key;
        Head.Folded := Folded;
        Head.Hot := not Services;
      end;
      if Folded and not Quiet(B) then
        Inc(Head.Count, B.Get('unread', 0));
      if not Folded or Here(B) then
        AddWindow(B);
    end;
  end;

var
  Net, Item: TJSONEnum;
  B, Server: TJSONObject;
  Row: TSideRow;
  Any, Folded: boolean;
begin
  for Net in IrcList(Data, 'networks') do
  begin
    N := TJSONObject(Net.Value);
    NetKey := 'irc-' + IntToStr(N.Get('id', 0));
    Server := ServerBuffer(N);
    Any := False;
    for Item in IrcList(N, 'buffers') do
      Any := Any or Fits(Words, NameOf(TJSONObject(Item.Value)));
    if not Any or (Server = nil) then
      Continue;
    Folded := (Words = '') and IsFolded(Folds, NetKey);
    Row := Into.Put(skNet, 'irc:' + IntToStr(Server.Get('id', int64(0))), NameOf(Server));
    Row.Fold := NetKey;
    Row.Folded := Folded;
    Row.HasMenu := True;
    Row.Hint := IrcState(N);
    case N.Get('state', '') of
      'on': Row.Status := msOnline;
      'off': Row.Status := msOffline;
      else
        Row.Status := msAway;
    end;
    for Item in IrcList(N, 'buffers') do
    begin
      B := TJSONObject(Item.Value);
      if Folded and (B <> Server) and not Quiet(B) then
      begin
        Inc(Row.Count, IrcForMe(B));
        Row.Hot := True;
      end;
      if ((B.Get('kind', '') = 'channel') and Fits(Words, NameOf(B)) and not Folded) or (Folded and (B <> Server) and Here(B)) then
        AddWindow(B);
    end;
    if Folded then
      Continue;
    Queries(False, 'Private', NetKey + '-private');
    Queries(True, 'Services', NetKey + '-services');
  end;
  if (Words = '') and (Data <> nil) and (IrcList(Data, 'networks').Count < Data.Get('nets_max', 0)) then
    Into.Put(skAction, 'new:irc', 'Add a network');
end;

procedure SiteWaiting(Rooms, Dms: TJSONArray; out ForMe: integer; out News: boolean);
var
  Item: TJSONEnum;
begin
  ForMe := 0;
  News := False;
  for Item in Rooms do
  begin
    Inc(ForMe, RoomMentions(TJSONObject(Item.Value)));
    News := News or (RoomUnread(TJSONObject(Item.Value)) > 0);
  end;
  for Item in Dms do
    Inc(ForMe, TJSONObject(Item.Value).Get('unread', 0));
  News := News or (ForMe > 0);
end;

procedure IrcWaiting(Data: TJSONObject; Open: int64; Seen: boolean; out ForMe: integer; out News: boolean);
var
  Net, Item: TJSONEnum;
  B: TJSONObject;
begin
  ForMe := 0;
  News := False;
  for Net in IrcList(Data, 'networks') do
    for Item in IrcList(TJSONObject(Net.Value), 'buffers') do
    begin
      B := TJSONObject(Item.Value);
      if Seen and (B.Get('id', int64(0)) = Open) then
        Continue;
      Inc(ForMe, IrcForMe(B));
      News := News or ((B.Get('unread', 0) > 0) and not B.Get('muted', False) and not IrcService(B) and (B.Get('kind', '') <> 'server'));
    end;
end;

end.
