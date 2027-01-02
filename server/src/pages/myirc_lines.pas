unit myirc_lines;

{ The lines of the window shown: drawing them, older ones as the reader
  scrolls up, new ones as they come, and what was missed while the page was
  away. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// Starts over with the newest lines of the window in Cur.
procedure ShowLines; async;
// A line that came over the live connection for the window shown.
procedure Arrived(L: TLine);
// The live connection ended: lines may be missed until CatchUp has asked.
procedure Away;
procedure CatchUp; async;
// Scrolls down and stays there; for the member's own line too.
procedure GoDown;
// The page went out of sight, or is looked at again.
procedure Hidden;
procedure MarkRead;
// The nicks that spoke here, the latest first, for Tab.
function Speakers: TJSArray;
// The mark at each name says whether that person is in the channel now, and
// as what.
procedure MarkHere;
// Puts the lines into the chat's stream, which was emptied for them.
procedure PutLines;
procedure StartLines;
// Something somebody said, not something that happened.
function IsTalk(L: TLine): boolean;
// Goes to that line when the window has it.
function ShowLine(Id: NativeInt): boolean;

implementation

uses myirc_people, myirc_list;

type
  TLinesAnswer = class external name 'Object'(TJSObject)
    lines: TJSArray;
    more: boolean;
  end;
  // Joins, parts and the like next to each other, drawn as one line.
  TFold = class external name 'Object'(TJSObject)
    box: TEl;
    button: TEl;
    list: TEl;
    ids: TJSArray;
    counts: TJSObject;
    about: string;    // the nick, when the lines say who somebody is
    facts: TJSArray;  // and what of it is on the button
  end;
  // A drawn line, with what it was drawn from.
  TRow = class external name 'HTMLElement'(TEl)
    line: TLine;
    now: string;     // the nick whoever spoke has now, when that is another
    who: TEl;        // the name in it, of a line somebody said
    about: string;   // what the mark at the name says
  end;
  TSizeWatch = class external name 'ResizeObserver'(TJSObject)
    constructor new(OnChange: TMenuWork);
    procedure observe(Node: TJSElement);
  end;

const
  PAGE = 100;
  AT_ONCE = 200;       // the most one request gives
  KEEP = 1500;         // drawn at most while the reader is at the bottom
  KEEP_AFTER = 500;    // and what is left when that is passed
  KEEP_ALL = 6000;     // the same, when most are joins folded away

var
  Box, Top, Body, Under, Down: TEl;
  Lines: TJSArray;              // of TLine, oldest first
  Known: TJSSet;                // their ids
  Waiting: TJSArray;            // came live, not drawn yet
  More: boolean;                // the server has older ones
  Loading, LoadingOlder, Catching, CatchAgain: boolean;
  Missed: boolean = True;       // lines may be missing after the last one
  Generation: NativeInt = 0;    // counts the windows shown: an answer for another one is dropped
  Pinned: boolean = True;
  Below: NativeInt = 0;         // talk that came under what the reader sees
  NewAfter: NativeInt = 0;      // the "new" line goes before the first talk past this one
  HiddenAfter: NativeInt = 0;   // the last line there was when the page went out of sight
  FlushTimer, ReadTimer, RetryTimer: NativeInt;
  ReadSent: TJSMap;             // how far each window was told to be read
  OpenFolds: TJSSet;            // ids of the lines in folds the reader opened

  LastDay: string;              // where drawing stands
  LastFold: TFold;
  NewDrawn: boolean;

procedure LoadOlder; async; forward;
procedure Fill; forward;

function LineAt(I: NativeInt): TLine;
begin
  Result := TLine(Lines[I]);
end;

function LastId: NativeInt;
begin
  if Lines.length = 0 then Result := 0 else Result := LineAt(Lines.length - 1).id;
end;

function IsTalk(L: TLine): boolean;
begin
  Result := (L.kind = 'msg') or (L.kind = 'action') or (L.kind = 'notice');
end;

function Folds(L: TLine): boolean;
begin
  Result := (L.kind = 'join') or (L.kind = 'part') or (L.kind = 'quit') or (L.kind = 'nick') or (L.kind = 'mode') or (L.kind = 'whois');
end;

// What the lines L goes in with are about: one answer to "who is" is not
// drawn in one with another, nor with the joins before it.
function FoldOf(L: TLine): string;
begin
  if L.kind = 'whois' then Result := L.nick else Result := '';
end;

// --------------------------------------------------------------- drawing

// What a line that is not talk says.
function Event(L: TLine): string;
var
  At: NativeInt;
begin
  Result := L.text;
  if L.kind = 'join' then Result := T('%s joined', L.nick)
  else if L.kind = 'part' then
  begin
    if L.text = '' then Result := T('%s left', L.nick) else Result := T('%s left (%s)', L.nick, L.text);
  end
  else if L.kind = 'quit' then
  begin
    if L.text = '' then Result := T('%s quit', L.nick) else Result := T('%s quit (%s)', L.nick, L.text);
  end
  else if L.kind = 'nick' then Result := T('%s is now %s', L.nick, L.text)
  else if L.kind = 'topic' then
  begin
    if L.text = '' then Result := T('%s removed the topic', L.nick) else Result := T('%s set the topic: %s', L.nick, L.text);
  end
  else if L.kind = 'mode' then
  begin
    if L.nick = '' then Result := T('Mode %s', L.text) else Result := T('%s set mode %s', L.nick, L.text);
  end
  else if L.kind = 'kick' then
  begin
    At := Pos(': ', L.text);
    if At = 0 then Result := T('%s removed %s', L.nick, TJSString(L.text).replace(TJSRegexp.new(':$'), ''))
    else Result := T('%s removed %s (%s)', L.nick, Copy(L.text, 1, At - 1), Copy(L.text, At + 2, Length(L.text)));
  end;
end;

// The member's own nick in a line that names them stands out.
procedure MarkMe(Words: TEl);
var
  Inside: TJSRegexp;
  Nodes: TJSArray;
  Node: TJSNode;
  Text, Nick: string;
  I, At, Next: NativeInt;
begin
  if (CurNet = nil) or (CurNet.me = '') then Exit;
  Nick := CurNet.me;
  // what a nick is made of: a longer word with the nick in it is another word
  Inside := TJSRegexp.new('[\w\-\[\]\`^{}|]');
  Nodes := TJSArray.from(Words.childNodes);
  for I := 0 to Nodes.length - 1 do
  begin
    Node := TJSNode(Nodes[I]);
    if Node.nodeType <> TJSNode.TEXT_NODE then Continue;
    Text := Node.textContent;
    At := Pos(Small(Nick), Small(Text));
    while At > 0 do
    begin
      Next := At + Length(Nick);
      if not Inside.test(Copy(Text, At - 1, Ord(At > 1))) and not Inside.test(Copy(Text, Next, 1)) then
      begin
        Words.insertBefore(document.createTextNode(Copy(Text, 1, At - 1)), Node);
        Words.insertBefore(El('b', 'you', Copy(Text, At, Length(Nick))), Node);
        Node.textContent := Copy(Text, Next, Length(Text));
        Break;
      end;
      At := Pos(Small(Nick), Small(Text), Next);
    end;
  end;
end;

// What happened, with the name of who it was about as one to click.
procedure PutEvent(Into: TEl; L: TLine);
var
  Words, Name: string;
  At: NativeInt;
  Who: TEl;
begin
  Words := PlainText(Event(L));
  // after a change of nick the new one is who is there
  if L.kind = 'nick' then Name := PlainText(L.text) else Name := PlainText(L.nick);
  if L.kind = 'nick' then At := TJSString(Words).lastIndexOf(Name) + 1 else At := Pos(Name, Words);
  // a server's name has a dot, which no nick has
  if (Name = '') or (At = 0) or (Pos('.', Name) > 0) or (L.kind = 'info') or (L.kind = 'error') then
  begin
    PutText(Into, Event(L));
    Exit;
  end;
  Who := El('span', 'nick', Name);
  Who.title := Name;
  PutText(Into, Copy(Words, 1, At - 1));
  Into.appendChild(Who);
  PutText(Into, Copy(Words, At + Length(Name), Length(Words)));
end;

function Row(L: TLine; Date: TJSDate): TEl;
var
  Time, Who, Words: TEl;
  Cls: string;
begin
  Cls := 'ircline is-' + L.kind;
  if not IsTalk(L) then Cls := Cls + ' event';
  if L.mention then Cls := Cls + ' mention';
  if L.self then Cls := Cls + ' own';
  Result := El('div', Cls);
  Result.dataset['id'] := Txt(L.id);
  TRow(Result).line := L;
  Time := El('time', '');
  if not jsIsNaN(Date.time) then
  begin
    Time.textContent := Clock(L.at);
    Time.title := DateTimeText(L.at);
  end;
  Result.appendChild(Time);
  // the arrow of the chat's messages, in the same place: before what is said
  if IsTalk(L) then Result.appendChild(IconBtn('down', T('More'), 'more')) else Result.appendChild(El('span', 'nomore'));
  Words := El('div', 'words');
  Words.dir := 'auto';
  if IsTalk(L) then
  begin
    Who := El('span', NickClass(L.nick), PlainText(L.nick));
    Who.dir := 'auto';
    Who.title := PlainText(L.nick);
    TRow(Result).who := Who;
    if L.kind = 'msg' then Result.appendChild(Who)
    else
    begin
      // * ann waves, or -ann- a notice: the nick is part of what is said
      if L.kind = 'action' then Result.appendChild(El('span', 'mark', '*')) else Result.appendChild(El('span', 'mark', T('notice')));
      Words.append(Who, document.createTextNode(' '));
    end;
    PutText(Words, L.text);
    if L.mention then MarkMe(Words);
  end
  else
  begin
    Result.appendChild(El('span', 'mark'));
    PutEvent(Words, L);
  end;
  Result.appendChild(Words);
end;

procedure OpenFold(F: TFold; Open: boolean);
var
  I: NativeInt;
begin
  F.list.hidden := not Open;
  F.button.setAttribute('aria-expanded', Txt(Open));
  for I := 0 to F.ids.length - 1 do
    if Open then OpenFolds.add(F.ids[I]) else OpenFolds.delete(F.ids[I]);
end;

function NewFold: TFold;
var
  F: TFold;
begin
  F := TFold(new(['box', El('div', 'ircfold'), 'button', El('button', 'foldline'), 'list', El('div', 'foldlines'),
    'ids', TJSArray.new, 'about', '', 'facts', TJSArray.new, 'counts', new(['join', 0, 'left', 0, 'nick', 0, 'mode', 0])]));
  F.button.kind := 'button';
  F.button.hidden := True;
  F.box.append(F.button, F.list);
  Hear(F.button, 'click', procedure(E: TJSEvent)
    begin
      OpenFold(F, F.list.hidden);
      // opened at the bottom, its lines stay in view
      if Pinned then Box.scrollTop := Box.scrollHeight;
      Fill;
    end);
  Result := F;
end;

procedure PutInFold(F: TFold; L: TLine; Date: TJSDate);
var
  Kind, Words: string;

  // Of who somebody is the button has what is asked for most: the account,
  // away, and for how long nothing was heard.
  procedure PutFact;
  var
    Fact: string;
  begin
    Fact := L.text;
    if Pos(L.nick + ' ', Fact) = 1 then Fact := Copy(Fact, Length(L.nick) + 2, Length(Fact));
    if TJSRegexp.new('^(is logged in as|is away|has been idle)').test(Fact) then F.facts.push(TJSString(Fact).replace(TJSRegexp.new('^(is|has been) '), ''));
    Words := T('Who is %s', PlainText(L.nick));
    if F.facts.length > 0 then Words := Words + ': ' + PlainText(F.facts.join(', '));
  end;

  procedure Say(const Name, One, Many: string);
  var
    N: NativeInt;
  begin
    N := NativeInt(F.counts[Name]);
    if N = 0 then Exit;
    if Words <> '' then Words := Words + ', ';
    Words := Words + TN(N, One, Many);
  end;

begin
  F.list.appendChild(Row(L, Date));
  F.ids.push(L.id);
  F.box.dataset['id'] := Txt(L.id);
  Kind := L.kind;
  if (Kind = 'part') or (Kind = 'quit') then Kind := 'left';
  if Kind = 'whois' then PutFact
  else F.counts[Kind] := NativeInt(F.counts[Kind]) + 1;
  // one alone is shown as it is
  if F.ids.length < 2 then Exit;
  if Kind <> 'whois' then Words := '';
  Say('join', '%d joined', '%d joined');
  Say('left', '%d left', '%d left');
  Say('nick', '%d changed nick', '%d changed nick');
  Say('mode', '%d mode change', '%d mode changes');
  F.button.textContent := Words;
  if F.button.hidden then
  begin
    F.button.hidden := False;
    OpenFold(F, OpenFolds.has(F.ids[0]) or OpenFolds.has(L.id));
  end
  else if OpenFolds.has(L.id) then OpenFold(F, True)
  else if not F.list.hidden then OpenFolds.add(L.id);
end;

procedure Draw(L: TLine; Into: TJSNode);
var
  Date: TJSDate;
  Day: string;
begin
  Date := TJSDate.new(L.at);
  Day := Date.toDateString;
  if Day <> LastDay then
  begin
    LastDay := Day;
    LastFold := nil;
    if not jsIsNaN(Date.time) then Into.appendChild(El('div', 'day', DayLabel(Date)));
  end;
  // where unread begins, unless it begins in older lines not here yet
  if not NewDrawn and (NewAfter > 0) and (L.id > NewAfter) and IsTalk(L) and not L.self and (not More or (LineAt(0).id <= NewAfter)) then
  begin
    NewDrawn := True;
    LastFold := nil;
    Into.appendChild(El('div', 'divider', T('new')));
  end;
  if Folds(L) then
  begin
    if (LastFold = nil) or (LastFold.about <> FoldOf(L)) then
    begin
      LastFold := NewFold;
      LastFold.about := FoldOf(L);
      Into.appendChild(LastFold.box);
    end;
    PutInFold(LastFold, L, Date);
  end
  else
  begin
    LastFold := nil;
    Into.appendChild(Row(L, Date));
  end;
end;

procedure DrawTop;
begin
  Top.hidden := Loading or (Lines.length = 0) and More;
  if LoadingOlder then Top.textContent := T('Loading older lines...')
  else if More then Top.replaceChildren(Button('small-link', T('Show older lines'), procedure begin LoadOlder; end))
  else if Lines.length = 0 then Top.textContent := T('Nothing here yet.')
  else Top.textContent := T('This is the oldest line kept for you.');
end;

procedure DrawDown;
begin
  Down.hidden := Pinned;
  if Below > 0 then Down.textContent := TN(Below, '%d new message', '%d new messages') else Down.textContent := T('To the newest');
  SetClass(Down, 'fresh', Below > 0);
end;

procedure DrawAll;
var
  Fresh: TJSDocumentFragment;
  I: NativeInt;
begin
  LastDay := '';
  LastFold := nil;
  NewDrawn := False;
  Fresh := document.createDocumentFragment;
  for I := 0 to Lines.length - 1 do Draw(LineAt(I), Fresh);
  Body.replaceChildren(Fresh);
  DrawTop;
  MarkHere;
end;

procedure ToBottom;
begin
  Stream.pinned := True;
  Box.scrollTop := Box.scrollHeight;
end;

// ------------------------------------------------------------ who is here

// What a person is here, in words; nothing known of P: not here.
function Standing(const Nick: string; P: TPerson): string;
begin
  if not Truthy(P) then Exit(T('%s is not here now', Nick));
  if Truthy(P.away) then Result := T('%s is here, but away', Nick) else Result := T('%s is here now', Nick);
  if P.rank <> '' then Result := Result + ' (' + T(P.rank) + ')';
end;

procedure MarkHere;
var
  There, Later: TJSMap;       // Later: a nick in small letters, and what its owner is called now
  Rows: TJSArray;
  R: TRow;
  L: TLine;
  P: TPerson;
  I: NativeInt;
  Nick, Title: string;
  Known_: boolean;
begin
  There := PeopleHere;
  Known_ := There <> nil;
  Later := TJSMap.new;
  Rows := TJSArray.from(Body.querySelectorAll('.ircline'));
  // from the newest back, so that a changed nick is known before its older lines
  for I := Rows.length - 1 downto 0 do
  begin
    R := TRow(Rows[I]);
    L := R.line;
    if L.kind = 'nick' then
    begin
      Nick := Small(L.text);
      if Later.has(Nick) then Later.&set(Small(L.nick), Later.get(Nick)) else Later.&set(Small(L.nick), L.text);
      Continue;
    end;
    // a server's name has a dot, which no nick has
    if not IsTalk(L) or (Pos('.', L.nick) > 0) then Continue;
    R.now := '';
    Title := PlainText(L.nick);
    P := nil;
    if Known_ then
    begin
      Nick := L.nick;
      if L.self and (CurNet <> nil) then Nick := CurNet.me
      else if not There.has(Small(Nick)) and Later.has(Small(Nick)) and There.has(Small(string(Later.get(Small(Nick))))) then
      begin
        Nick := string(Later.get(Small(Nick)));
        R.now := Nick;
      end;
      if There.has(Small(Nick)) then P := TPerson(There.get(Small(Nick)));
      Title := Standing(Nick, P);
      if R.now <> '' then Title := T('%s, now called %s', L.nick, R.now) + '. ' + Title;
    end;
    R.about := Title;
    R.who.title := Title;
    SetClass(R.who, 'm-here', P <> nil);
    SetClass(R.who, 'm-gone', Known_ and (P = nil));
    SetClass(R.who, 'm-away', (P <> nil) and Truthy(P.away));
    SetClass(R.who, 'm-op', (P <> nil) and (P.rank = 'operator'));
    SetClass(R.who, 'm-voice', (P <> nil) and (P.rank = 'voice'));
  end;
end;

// The menu of a name: of who it is now, with what the mark at it says.
procedure NameMenu(R: TRow; Anchor: TJSElement);
var
  Nick: string;
  Head: TEl;
begin
  Head := nil;
  if not Truthy(R.who) then Nick := TEl(Anchor).title
  else
  begin
    Nick := R.line.nick;
    if Truthy(R.now) then Nick := R.now;
    if R.who.classList.contains('m-here') or R.who.classList.contains('m-gone') then Head := El('div', 'when', R.about);
  end;
  MessageMenu(Anchor, PersonItems(Nick, R.line.self), Head);
end;

// ---------------------------------------------------------------- adding

// Where a line that came late belongs, by its id.
procedure Insert(L: TLine);
var
  I: NativeInt;
begin
  I := Lines.length;
  while (I > 0) and (LineAt(I - 1).id > L.id) do Dec(I);
  Lines.splice(I, 0, L);
end;

procedure AddNew(List: TJSArray);
var
  Fresh: TJSDocumentFragment;
  Drawn: TJSArray;
  L: TLine;
  I, Talk: NativeInt;
  Again: boolean;
begin
  Again := False;
  Talk := 0;
  Drawn := TJSArray.new;
  for I := 0 to List.length - 1 do
  begin
    L := TLine(List[I]);
    if Known.has(L.id) then Continue;
    Known.add(L.id);
    if L.id > LastId then Lines.push(L)
    else
    begin
      Insert(L);
      Again := True;
    end;
    Drawn.push(L);
    if IsTalk(L) then
    begin
      Inc(Talk);
      // the first talk while nobody looked: unread starts there
      if (HiddenAfter > 0) and not Visible and not L.self then
      begin
        NewAfter := HiddenAfter;
        HiddenAfter := 0;
        Again := True;
      end;
    end;
  end;
  if Drawn.length = 0 then Exit;
  // joins folded into one line take no room: what fills the window is kept
  if Pinned and ((Lines.length > KEEP) and (Box.scrollHeight > 3 * Box.clientHeight) or (Lines.length > KEEP_ALL)) then
  begin
    Lines := Lines.slice(Lines.length - KEEP_AFTER);
    Known := TJSSet.new(Lines.map(function(One: JSValue; At: NativeInt; All: TJSArray): JSValue begin Result := TLine(One).id; end));
    More := True;
    Again := True;
  end;
  if Again then DrawAll
  else
  begin
    Fresh := document.createDocumentFragment;
    for I := 0 to Drawn.length - 1 do Draw(TLine(Drawn[I]), Fresh);
    Body.appendChild(Fresh);
    DrawTop;
    MarkHere;
  end;
  if Pinned then ToBottom
  else
  begin
    Below := Below + Talk;
    DrawDown;
  end;
  MarkRead;
  Fill;
end;

procedure Flush;
var
  List: TJSArray;
begin
  FlushTimer := 0;
  if Loading or Missed then Exit;
  List := Waiting;
  Waiting := TJSArray.new;
  AddNew(List);
end;

procedure Arrived(L: TLine);
begin
  Waiting.push(L);
  // drawn a moment later, a burst all at once
  if (FlushTimer = 0) and not Loading and not Missed then FlushTimer := window.setTimeout(@Flush, 40);
end;

procedure Away;
begin
  Missed := True;
end;

// Everything since the last line here, until there is no more: what came over
// the live connection meanwhile waits, so that no gap is jumped over.
procedure CatchUp; async;
var
  Mine, After: NativeInt;
  Answer: TLinesAnswer;
  Done: boolean;
begin
  if (Cur = nil) or Loading then Exit;
  if Catching then
  begin
    CatchAgain := True;
    Exit;
  end;
  Catching := True;
  Missed := True;
  Mine := Generation;
  window.clearTimeout(RetryTimer);
  Done := False;
  try
    repeat
      CatchAgain := False;
      repeat
        After := LastId;
        Answer := TLinesAnswer(await(JSValue, Get('/api/myirc/lines?buffer=' + Txt(Cur.id) + '&after=' + Txt(After) + '&limit=' + Txt(AT_ONCE))));
        if Mine <> Generation then Break;
        AddNew(Answer.lines);
      until not Answer.more or (LastId = After);
    until not CatchAgain or (Mine <> Generation);
    Done := True;
  except
    if Mine = Generation then RetryTimer := window.setTimeout(procedure begin CatchUp; end, 5000);
  end;
  Catching := False;
  if Mine <> Generation then
  begin
    // another window was opened meanwhile, and its lines came without this
    if Missed and not Loading then CatchUp;
    Exit;
  end;
  // without a live connection there is always something to ask for
  if Done and LiveOn then
  begin
    Missed := False;
    Flush;
  end;
end;

// -------------------------------------------------------- the whole window

procedure ShowLines; async;
var
  Mine: NativeInt;
  Answer: TLinesAnswer;
  Why: TEl;
begin
  Inc(Generation);
  Mine := Generation;
  window.clearTimeout(RetryTimer);
  Lines := TJSArray.new;
  Known := TJSSet.new;
  Waiting := TJSArray.new;
  OpenFolds := TJSSet.new;
  More := True;
  LoadingOlder := False;
  Pinned := True;
  Below := 0;
  HiddenAfter := 0;
  NewAfter := 0;
  Body.replaceChildren;
  if Cur = nil then
  begin
    Under.remove;
    Loading := False;
    Top.hidden := True;
    DrawDown;
    Exit;
  end;
  if Cur.unread > 0 then NewAfter := Cur.read;
  Loading := True;
  DrawTop;
  DrawDown;
  try
    Answer := TLinesAnswer(await(JSValue, Get('/api/myirc/lines?buffer=' + Txt(Cur.id) + '&limit=' + Txt(PAGE))));
    if Mine <> Generation then Exit;
    Loading := False;
    More := Answer.more;
    Lines := Answer.lines;
    Known := TJSSet.new(Lines.map(function(One: JSValue; At: NativeInt; All: TJSArray): JSValue begin Result := TLine(One).id; end));
    DrawAll;
    ToBottom;
    if not Visible then Hidden;
    MarkRead;
    if Missed then CatchUp else Flush;
    Fill;
  except
    if Mine <> Generation then Exit;
    Loading := False;
    Why := El('p', 'notice', T('The lines could not be loaded.'));
    Why.append(document.createTextNode(' '), Button('', T('Try again'), procedure begin ShowLines; end));
    Body.replaceChildren(Why);
    Top.hidden := True;
  end;
end;

// The first line in sight and how far under the top it is, to find it again.
function Spot(out Under: double): string;
var
  Edge: double;
  Nodes: TJSArray;
  R: TJSDOMRect;
  I: NativeInt;
begin
  Result := '';
  Under := 0;
  Edge := Box.getBoundingClientRect.top;
  Nodes := TJSArray.from(Body.children);
  for I := 0 to Nodes.length - 1 do
  begin
    R := TEl(Nodes[I]).getBoundingClientRect;
    if (R.bottom <= Edge) or not Truthy(TEl(Nodes[I]).dataset['id']) then Continue;
    Under := R.top - Edge;
    Exit(TEl(Nodes[I]).dataset['id']);
  end;
end;

// Lines that do not fill the window leave nothing to scroll, and older ones
// come by scrolling: so they are fetched until there is something to scroll.
function TooFew: boolean;
begin
  Result := (Box.clientHeight > 0) and (Box.scrollHeight <= Box.clientHeight + 1);
end;

procedure Fill;
begin
  if (Cur <> nil) and TooFew and (Lines.length < KEEP_ALL) then LoadOlder;
end;

procedure LoadOlder; async;
var
  Mine, Before: NativeInt;
  Answer: TLinesAnswer;
  Place: string;
  Under: double;
  Node, Fold: TJSElement;
  Good: boolean;
begin
  if Loading or LoadingOlder or not More or (Lines.length = 0) then Exit;
  Mine := Generation;
  LoadingOlder := True;
  Good := False;
  DrawTop;
  try
    Before := LineAt(0).id;
    Answer := TLinesAnswer(await(JSValue, Get('/api/myirc/lines?buffer=' + Txt(Cur.id) + '&before=' + Txt(Before) + '&limit=' + Txt(PAGE))));
    if Mine <> Generation then Exit;
    LoadingOlder := False;
    // dropped from the top while this was asked for
    if LineAt(0).id = Before then
    begin
      Place := Spot(Under);
      More := Answer.more and (Answer.lines.length > 0);
      Lines := Answer.lines.concat(Lines);
      Answer.lines.forEach(procedure(One: JSValue; At: NativeInt; All: TJSArray) begin Known.add(TLine(One).id); end);
      DrawAll;
      if Pinned then ToBottom
      else if Place <> '' then
      begin
        Node := Body.querySelector('[data-id="' + Place + '"]');
        if Node <> nil then
        begin
          Fold := Node.closest('.ircfold');
          if Fold <> nil then Node := Fold;
          SetTop(Box, Box.scrollTop + Node.getBoundingClientRect.top - Box.getBoundingClientRect.top - Under);
        end;
      end;
    end;
    Good := True;
  except
    if Mine <> Generation then Exit;
    LoadingOlder := False;
    DrawTop;
    Failed(JSExceptValue);
  end;
  if not Good then Exit;
  if not Pinned and (Box.scrollTop < 300) then LoadOlder else Fill;
end;

// ------------------------------------------------------------ the reader

function ShowLine(Id: NativeInt): boolean;
var
  Node: TEl;
begin
  Node := TEl(Body.querySelector('.ircline[data-id="' + Txt(Id) + '"]'));
  Result := Node <> nil;
  if not Result then Exit;
  Node.scrollIntoView(new(['block', 'center']));
  Node.classList.remove('flash');
  window.setTimeout(procedure begin Node.classList.add('flash'); end, 20);
end;

procedure GoDown;
begin
  Pinned := True;
  Below := 0;
  ToBottom;
  DrawDown;
end;

procedure Scrolled(E: TJSEvent);
var
  Was: boolean;
begin
  if Cur = nil then Exit;
  Was := Pinned;
  // the page says it for the chat's stream: a list that only got shorter, under
  // a phone's keyboard or a growing message box, has not been left (KeepPinned)
  Pinned := Stream.pinned;
  if Pinned then Below := 0;
  if Was <> Pinned then DrawDown;
  if not Pinned and (Box.scrollTop < 300) then LoadOlder;
end;

procedure Hidden;
begin
  HiddenAfter := LastId;
end;

procedure SendRead(B: TBuffer; Id: NativeInt); async;
begin
  ReadSent.&set(B.id, Id);
  B.read := Id;
  B.unread := 0;
  B.mentions := 0;
  ListSoon;
  try
    await(JSValue, Ask('/api/myirc/read', new(['buffer', B.id, 'line', Id])));
  except
    // the next line says it again
    ReadSent.delete(B.id);
  end;
end;

// The window is shown and the page is looked at: what is in it is read.
procedure MarkRead;
begin
  if (Cur = nil) or not Visible or (ReadTimer <> 0) then Exit;
  ReadTimer := window.setTimeout(procedure
    var
      B: TBuffer;
      Id, Sent: NativeInt;
    begin
      ReadTimer := 0;
      if (Cur = nil) or not Visible or Loading then Exit;
      B := Cur;
      Id := LastId;
      Sent := B.read;
      if ReadSent.has(B.id) then Sent := Trunc(Max(Sent, NativeInt(ReadSent.get(B.id))));
      if Id <= Sent then Exit;
      SendRead(B, Id);
    end, 400);
end;

function Speakers: TJSArray;
var
  Seen: TJSSet;
  I: NativeInt;
begin
  Seen := TJSSet.new;
  for I := Lines.length - 1 downto 0 do
    if IsTalk(LineAt(I)) and not LineAt(I).self then Seen.add(LineAt(I).nick);
  Result := TJSArray.from(Seen);
end;

// ------------------------------------------------------------- the menu

procedure React(L: TLine; const Kind: string); async;
begin
  try
    await(JSValue, Ask('/api/myirc/react', new(['line', L.id, 'kind', Kind])));
  except
    Failed(JSExceptValue);
  end;
end;

procedure CopyLine(L: TLine); async;
begin
  try
    await(JSValue, window.navigator.clipboard.writeText(PlainText(L.text)));
    Toast(T('Copied'));
  except
    Toast(T('The browser did not allow copying.'), 'bad');
  end;
end;

function Face(const Id: string): string;
begin
  case Id of
    'liked': Result := '👍';
    'loved': Result := '❤️';
    'laughed': Result := '😂';
    'cheered': Result := '🎉';
    'notamused': Result := '😒';
  else
    Result := '';
  end;
end;

function Reactions(L: TLine): TEl;
var
  Row: TEl;
  I: NativeInt;

  procedure Add(R: TReaction);
  var
    B: TEl;
  begin
    B := Button('', Face(R.id), procedure
      begin
        ClosePopMenu;
        React(L, R.id);
      end);
    if Face(R.id) = '' then B.textContent := T(R.words);
    B.title := T(R.words);
    B.setAttribute('aria-label', T(R.words));
    Row.appendChild(B);
  end;

begin
  Result := El('div', 'ircreact');
  Row := El('div', 'emojis');
  for I := 0 to Length(Data.reactions) - 1 do Add(Data.reactions[I]);
  Result.append(Row, El('div', 'when', T('Sent as a line everyone here sees')));
end;

procedure LineMenu(R: TRow; Anchor: TJSElement; X: double = 0; Y: double = 0);
var
  Items: TJSArray;
  Head: TEl;
  L: TLine;
  Nick: string;
begin
  L := R.line;
  // who it is now: the old nick may be someone else's
  Nick := L.nick;
  if Truthy(R.now) then Nick := R.now;
  Items := TJSArray.new;
  Items.push(Item(T('Copy'), procedure begin CopyLine(L); end, 'copy'));
  if not L.self and (L.nick <> '') and (CurNet <> nil) then Items := Items.concat(PersonItems(Nick));
  Head := nil;
  if Cur.reactions and (Cur.kind <> 'server') and not L.self and ((L.kind = 'msg') or (L.kind = 'action')) and (Length(Data.reactions) > 0) then
    Head := Reactions(L);
  MessageMenu(Anchor, Items, Head, X, Y);
end;

// ----------------------------------------------------------------- start

procedure PutLines;
begin
  Stream.append(Top, Body);
  Find('#typing').before(Under);
end;

procedure StartLines;
begin
  ReadSent := TJSMap.new;
  Lines := TJSArray.new;
  Known := TJSSet.new;
  Waiting := TJSArray.new;
  OpenFolds := TJSSet.new;
  Box := TEl(Stream);
  Top := El('p', 'notice irctop');
  Body := El('div', 'irclines');
  Down := Button('', '', @GoDown);
  Down.id := 'ircdown';
  Down.hidden := True;
  Under := El('div', 'ircunder');
  Under.appendChild(Down);
  Hear(Box, 'scroll', @Scrolled);
  // a window made taller, or its words smaller
  TSizeWatch.new(procedure begin Fill; end).observe(Box);
  Hear(Box, 'click', procedure(E: TJSEvent)
    var
      Row, Hit: TJSElement;
    begin
      Row := TJSElement(E.target).closest('.ircline');
      if (Row = nil) or (Cur = nil) then Exit;
      Hit := TJSElement(E.target).closest('.more');
      if Hit <> nil then LineMenu(TRow(Row), Hit)
      else
      begin
        Hit := TJSElement(E.target).closest('.nick');
        if Hit <> nil then NameMenu(TRow(Row), Hit);
      end;
    end);
  // right click and a phone's held finger; links and marked text keep the browser's menu
  Hear(Box, 'contextmenu', procedure(E: TJSEvent)
    var
      Row: TJSElement;
    begin
      Row := TJSElement(E.target).closest('.ircline');
      if (Row = nil) or (Cur = nil) or TJSMouseEvent(E).shiftKey or not Truthy(Row.querySelector('.more')) or Truthy(TJSElement(E.target).closest('a')) or
        not window.getSelection.isCollapsed then Exit;
      E.preventDefault;
      LineMenu(TRow(Row), Row, TJSMouseEvent(E).clientX, TJSMouseEvent(E).clientY);
    end);
end;

end.
