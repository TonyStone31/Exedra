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
// Who is in the channel shown (TPerson), by their names in small letters;
// nil while that is not known.
function PeopleHere: TJSMap;
// The names in the channel shown.
function PeopleNames: TJSArray;
// What can be done about somebody; Own: it is the member's own line.
function PersonItems(const Nick: string; Own: boolean = False): TJSArray;
// The button over the lines that opens and closes the list.
function PeopleButton: TEl;

implementation

uses chat_panels, myirc_compose, myirc_lines, myirc_main;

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

function PeopleHere: TJSMap;
var
  P: TPerson;
begin
  Result := nil;
  if not Here or not Cur.joined or (PeopleOf <> Cur.id) or (Length(People) = 0) then Exit;
  Result := TJSMap.new;
  for P in People do Result.&set(Small(P.name), P);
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

// What somebody is in the channel shown: 'operator', 'voice' or nothing.
function RankOf(const Nick: string): string;
var
  P: TPerson;
begin
  Result := '';
  if not Here or (PeopleOf <> Cur.id) then Exit;
  for P in People do
    if SameName(P.name, Nick) then Exit(P.rank);
end;

// ChanServ gives it to those on the channel's list; what it answers comes in
// its own window, and the change shows in the channel.
procedure AskChanServ(const What: string); async;
begin
  if Here and await(boolean, SayTo(Cur.id, '/cs ' + What + ' ' + Cur.name, True)) then Toast(T('Asked ChanServ.'));
end;

// Nor is anybody put out by one: a reason is asked for, and Cancel stops it.
procedure Remove(const Nick: string; Ban: boolean); async;
var
  Why: JSValue;
  Id: NativeInt;
  Verb: string;
begin
  if not Here then Exit;
  Id := Cur.id;
  Verb := '/kick ';
  if Ban then
  begin
    Verb := '/kickban ';
    Why := window.prompt(T('Remove %s from %s and ban their address? You can add a reason, which everyone there sees.', Nick, Cur.name), '');
  end
  else Why := window.prompt(T('Remove %s from %s? You can add a reason, which everyone there sees.', Nick, Cur.name), '');
  if isNull(Why) then Exit;
  await(boolean, SayTo(Id, string(TJSString(Verb + Nick + ' ' + string(Why)).trim)));
end;

function PersonItems(const Nick: string; Own: boolean): TJSArray;
var
  Mine: string;
begin
  Result := TJSArray.new;
  Mine := '';
  if CurNet <> nil then Mine := RankOf(CurNet.me);
  if Own or (CurNet <> nil) and SameName(Nick, CurNet.me) then
  begin
    if Here and Cur.joined then
    begin
      if Mine = '' then Result.push(Item(T('Give me voice'), procedure begin AskChanServ('VOICE'); end, 'reply'));
      if Mine <> 'operator' then Result.push(Item(T('Make me an operator'), procedure begin AskChanServ('OP'); end, 'edit'))
      else Result.push(Item(T('Stop being an operator'), procedure begin DoCommand('/deop ' + CurNet.me); end, 'close'));
    end;
    Result.push(Item(T('Who the network says you are'), procedure begin DoCommand('/whois ' + CurNet.me); end, 'search'));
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
  if Here and (Mine = 'operator') then
  begin
    if RankOf(Nick) = 'operator' then Result.push(Item(T('Take operator away'), procedure begin DoCommand('/deop ' + Nick); end, 'people'))
    else Result.push(Item(T('Make operator'), procedure begin DoCommand('/op ' + Nick); end, 'people'));
    if RankOf(Nick) = 'voice' then Result.push(Item(T('Take voice away'), procedure begin DoCommand('/devoice ' + Nick); end, 'people'))
    else if RankOf(Nick) = '' then Result.push(Item(T('Give voice'), procedure begin DoCommand('/voice ' + Nick); end, 'people'));
    Result.push(Item(T('Remove from the channel'), procedure begin Remove(Nick, False); end, 'close', 'bad'));
    Result.push(Item(T('Remove and ban'), procedure begin Remove(Nick, True); end, 'close', 'bad'));
  end;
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
    Row, Who, Dot: TEl;
    Count: NativeInt;
  begin
    Count := 0;
    for P in People do
      if P.rank = Rank then Inc(Count);
    if Count = 0 then Exit;
    List.appendChild(RankHead(Rank, Count));
    for P in People do
    begin
      if P.rank <> Rank then Continue;
      Row := El('button', 'person');
      Row.kind := 'button';
      Who := El('span', 'who');
      // the same dot and mark as at the names in the lines
      Dot := El('span', 'here-dot');
      Who.append(Dot, RankMark(Rank), El('span', 'nick', PlainText(P.name)));
      Row.appendChild(Who);
      if Truthy(P.away) then
      begin
        Row.classList.add('m-away');
        Dot.title := T('away');
        Dot.setAttribute('role', 'img');
        Dot.setAttribute('aria-label', T('away'));
      end;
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
  MarkHere;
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
