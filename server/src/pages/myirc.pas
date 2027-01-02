unit MyIrcPage;

{ My IRC: a member's own IRC client, a part of the chat's page.  The server
  holds the connection to the network; this shows its windows where the chat
  shows its channels, and sends what is typed.  The page loads this script
  for members who may use it (myirc.pas on the server); everything around
  the windows is the page's own. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web;

implementation

uses chat_shared, myirc_shared, myirc_main, myirc_list, myirc_lines, myirc_people, myirc_compose;

const
  ALONE = 15000;    // how often to ask while there is no live connection

type
  // What the live connection sends about My IRC.
  TNote = class external name 'Object'(TJSObject)
    t: string;
    what: string; external name 'do';
    buffer: NativeInt;
    unread: NativeInt;
    mentions: NativeInt;
    line: TLine;
  end;

// Everything that may have been missed: the list, and the lines of the window shown.
procedure AskAll; async;
begin
  try
    await(JSValue, LoadList);
  except
    RenderSide;
    Exit;
  end;
  CatchUp;
  PeopleChanged;
end;

// Every ring of the page's live connection comes by here (chat_live).
procedure Heard(Note: TNote);
var
  B: TBuffer;
begin
  if Note.t = 'hello' then
  begin
    LiveOn := True;
    AskAll;
  end
  else if Note.t = 'closed' then
  begin
    LiveOn := False;
    Away;
  end;
  if (Note.t <> 'irc') or (Data = nil) then Exit;
  if Note.what = 'list' then LoadListSoon
  else if Note.what = 'people' then
  begin
    if (Cur <> nil) and (Note.buffer = Cur.id) then PeopleChanged;
  end
  else if Note.what = 'line' then
  begin
    B := FindBuffer(Note.buffer);
    if B = nil then
    begin
      LoadListSoon;
      Exit;
    end;
    B.last := Note.line.id;
    B.unread := Note.unread;
    B.mentions := Note.mentions;
    if B = Cur then Arrived(Note.line);
    ListSoon;
  end;
end;

procedure Seen(E: TJSEvent);
begin
  if not Visible then
  begin
    Hidden;
    Exit;
  end;
  MarkRead;
  ListSoon;
  // a phone may have kept the connection's end to itself
  AskAll;
end;

function Number(Words: JSValue): NativeInt;
begin
  if TJSRegexp.new('^[1-9]\d{0,14}$').test(Txt(Words)) then Result := NativeInt(ParseJson(Words)) else Result := 0;
end;

function Owns(const Path: string): boolean;
begin
  Result := TJSRegexp.new('^\/my-irc(\/|$)').test(Path);
end;

// The page was asked for here (view), or moves here (open).
function ViewPart(const View: string; Target: JSValue): boolean; async;
begin
  if View <> 'irc' then Exit(False);
  await(JSValue, Show(Number(Target)));
  // the left column was drawn before the window was known
  RenderSide;
  Result := True;
end;

function OpenPart(Parts: TJSArray): boolean; async;
begin
  if not Same(Parts[1], 'my-irc') then Exit(False);
  await(JSValue, Show(Number(Parts[2])));
  Result := True;
end;

procedure StartPart;
begin
  document.addEventListener('visibilitychange', TJSRawEventHandler(@Seen));
  window.setInterval(procedure
    begin
      if not LiveOn and Visible then AskAll;
    end, ALONE);
  // asked for by ViewPart otherwise
  if TJSHTMLElement(document.body).dataset['view'] <> 'irc' then AskAll;
end;

initialization
  Me.my_irc := True;
  StartLines;
  StartCompose;
  Extras.groups.unshift(new(['key', 'myirc', 'tab', T('My IRC'), 'path', '/my-irc', 'draw', @DrawList]));
  C.parts.push(new(['start', @StartPart, 'view', @ViewPart, 'open', @OpenPart, 'owns', @Owns, 'leave', @Leave, 'heard', @Heard]));
end.
