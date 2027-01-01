unit myirc_people;

{ Who is in the channel shown, and what can be done about a person. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// A window was opened: its people are asked for.
procedure ShowPeople;
// Who is there changed, or may have.
procedure PeopleChanged;
// The names in the channel shown.
function PeopleNames: TJSArray;
function PersonItems(const Nick: string): TJSArray;
// The button over the lines that opens and closes the list.
function PeopleButton: TEl;

implementation

uses chat_panels, myirc_compose, myirc_main;

type
  TPeople = array of TPerson;
  TPeopleAnswer = class external name 'Object'(TJSObject)
    people: TPeople;
  end;

const
  GAP = 2500;   // the shortest time between two requests for the list

var
  List: TEl = nil;            // where they are listed while the page's side panel shows them
  There: TEl = nil;           // their number over it
  People: TPeople;
  PeopleOf: NativeInt = 0;    // the window People belongs to
  Timer: NativeInt = 0;
  AskedAt: double = 0;
  Count: TEl = nil;           // the number on the button
  Shown_: string = '';        // what the list was drawn from

function Here: boolean;
begin
  Result := (Cur <> nil) and (Cur.kind = 'channel');
end;

function Listed: boolean;
begin
  Result := (List <> nil) and List.isConnected;
end;

function PeopleNames: TJSArray;
var
  P: TPerson;
begin
  Result := TJSArray.new;
  if (Cur = nil) or (PeopleOf <> Cur.id) then Exit;
  for P in People do Result.push(P.name);
end;

procedure DoCommand(const Words: string); async;
begin
  if Cur = nil then Exit;
  await(JSValue, SayTo(Cur.id, Words));
end;

// Nothing is ignored by a slip of the finger.
procedure Ignore(const Nick: string); async;
begin
  if (Cur = nil) or not Confirm(T('Ignore %s? You will not see what they say. /unignore %s undoes it.', Nick, Nick)) then Exit;
  if await(boolean, SayTo(Cur.id, '/ignore ' + Nick)) then Toast(T('%s is ignored.', Nick));
end;

function PersonItems(const Nick: string): TJSArray;
begin
  Result := TJSArray.new;
  if (CurNet <> nil) and SameName(Nick, CurNet.me) then
  begin
    Result.push(Item(T('Who the network says you are'), procedure begin DoCommand('/whois ' + Nick); end, 'people'));
    Exit;
  end;
  if (Cur <> nil) and (Cur.kind = 'channel') then
    Result.push(Item(T('Write their name'), procedure
      begin
        // on a phone the list is over the message box
        if Listed and not PeopleRest then ClosePanel;
        AddName(Nick);
      end, 'edit'));
  if (Cur = nil) or (Cur.kind <> 'query') or not SameName(Cur.name, Nick) then
    Result.push(Item(T('Message %s', Nick), procedure begin DoCommand('/query ' + Nick); end, 'reply'));
  Result.push(Item(T('Who is this'), procedure begin DoCommand('/whois ' + Nick); end, 'search'));
  Result.push(Item(T('Ignore'), procedure begin Ignore(Nick); end, 'close', 'bad'));
end;

// --------------------------------------------------------------- drawing

// The rows look as those beside a relayed channel (chat_panels).
procedure Draw;
var
  Top: double;
  Now: string;

  procedure Add(const Rank: string);
  var
    P: TPerson;
    Row, Who: TEl;
  begin
    for P in People do
    begin
      if P.rank <> Rank then Continue;
      Row := El('button', 'person');
      Row.kind := 'button';
      Who := El('span', 'who');
      Who.append(Avatar(PlainText(P.name), '', 'tiny'), El('span', 'nick', PlainText(P.name)));
      Row.appendChild(Who);
      if Rank <> '' then Row.appendChild(El('span', 'role', T(Rank)));
      Row.title := PlainText(P.name);
      List.appendChild(Row);
    end;
  end;

begin
  Now := '';
  if Here and (PeopleOf = Cur.id) then Now := Txt(Length(People));
  if Count <> nil then Count.textContent := Now;
  if not Listed then Exit;
  There.textContent := Now;
  if Now = '' then Exit;
  Now := ToJson(People);
  if Now = Shown_ then Exit;
  Shown_ := Now;
  Top := List.scrollTop;
  List.replaceChildren;
  Add('operator');
  Add('voice');
  Add('');
  if Length(People) = 0 then List.appendChild(El('p', 'notice', T('Nobody is listed.')));
  SetTop(List, Top);
end;

procedure Load; async;
var
  Id: NativeInt;
  Got: TPeopleAnswer;
begin
  Timer := 0;
  if not Here then Exit;
  Id := Cur.id;
  AskedAt := TJSDate.now;
  try
    Got := TPeopleAnswer(await(JSValue, Get('/api/myirc/people?buffer=' + Txt(Id))));
  except
    // the next change asks again
    Exit;
  end;
  if (Cur = nil) or (Cur.id <> Id) then Exit;
  People := Got.people;
  PeopleOf := Id;
  Draw;
end;

// A busy channel changes all the time: asked for now and then only, and not
// at all while nobody looks at the page.
procedure PeopleChanged;
begin
  if not Here or (Timer <> 0) or not Visible then Exit;
  Timer := window.setTimeout(procedure begin Load; end, Trunc(Max(0, AskedAt + GAP - TJSDate.now)));
end;

procedure OpenList(const Cls: string);
var
  Box: TEl;
  Head: TEl;
begin
  Box := TEl(OpenPanel(T('People'), Cls));
  Hear(Box.querySelector('header .iconbtn'), 'click', procedure(E: TJSEvent) begin KeepResting('off'); end);
  Head := El('h4', '', Cur.name + ' ');
  There := El('span', 'dim irccount');
  Head.appendChild(There);
  List := El('div', 'memberlist irclist');
  Hear(List, 'click', procedure(E: TJSEvent)
    var
      Row: TJSElement;
    begin
      Row := TJSElement(E.target).closest('.person');
      if Row <> nil then MessageMenu(Row, PersonItems(TEl(Row).title));
    end);
  Box.append(Head, List);
  Shown_ := '';
  Draw;
end;

procedure ShowPeople;
begin
  window.clearTimeout(Timer);
  Timer := 0;
  if not Here then Exit;
  if PeopleRest then OpenList('members bridged resting');
  Load;
end;

procedure Turn;
begin
  if Listed then
  begin
    KeepResting('off');
    ClosePanel;
    Exit;
  end;
  KeepResting('on');
  if PeopleRest then OpenList('members bridged resting') else OpenList('members bridged');
end;

function PeopleButton: TEl;
begin
  Result := IconBtn('people', T('Who is here'), 'ircwho');
  Count := El('span', 'count');
  Result.appendChild(Count);
  Hear(Result, 'click', procedure(E: TJSEvent) begin Turn; end);
  Draw;
end;

end.
