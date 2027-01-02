unit myirc_compose;

{ The box the member types in: sending, completing names with Tab, what was
  sent before with the up arrow, and text not sent yet, kept for each window. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// A window was opened: its unsent text comes back.  Without a window the box
// is put away, its text kept.
procedure ShowBox;
// The line over the box: why nothing can be sent now, or that the login there
// ends with the connection.
procedure DrawHint;
// Sends one text to a window; false when it was refused, which is shown.
// Stay: a window the words open, such as ChanServ's, is not gone to.
function SayTo(Id: NativeInt; const Words: string; Stay: boolean = False): boolean; async;
procedure AddName(const Nick: string);
procedure FocusBox;
procedure StartCompose;

implementation

uses chat_composer, myirc_lines, myirc_people, myirc_main, myirc_forms, myirc_list;

const
  PASTE_ASKS = 3;     // more lines than this in a paste are asked about
  Commands: array[0..32] of string = ('/away', '/back', '/ban', '/bans', '/close', '/cs', '/deop', '/devoice', '/ignore', '/invite', '/join',
    '/kick', '/kickban', '/list', '/me', '/mode', '/msg', '/names', '/nick', '/notice', '/ns', '/op', '/part', '/query', '/quiet',
    '/quote', '/topic', '/unban', '/unignore', '/unquiet', '/voice', '/whois', '/help');

var
  Box: TArea;
  Hint, Composer, Send: TEl;
  BoxOf: NativeInt = 0;         // the window the text in the box is for
  Drafts: TJSObject;            // unsent text by window
  Sent: TJSObject;              // what was sent, by window, for the up arrow
  At: NativeInt = -1;           // where in it the arrows are, -1 for the member's own text
  Typed: string = '';           // that text, while older ones are shown
  Private_: boolean = False;    // the box is for a service, which may be told a password
  Busy: boolean = False;
  Once: NativeInt = 0;          // the window Enter was pressed in while busy
  // Tab: what fits, which one is in the box, and where
  Fits: TJSArray = nil;
  FitAt, FitStart, FitEnd: NativeInt;
  FitText: string;

// Words for the network's services may hold a password, as may a raw line:
// these are never kept, neither as sent nor as unsent.  Nor is a channel's key.
function Secret(const Words: string): boolean;
begin
  Result := Private_ or TJSRegexp.new('^[^\S\n]*\/(?:(?:ns|cs|os|nickserv|chanserv|identify|quote|raw|pass|oper)(?:\s|$)|(?:msg|query|notice|m|q)\s+(?:[a-z]+serv|q|x)(?:@\S*)?(?:\s|$)|(?:join|j)\s+\S+\s+\S)', 'im').test(Words);
end;

// --------------------------------------------------------------- drafts

procedure KeepDrafts;
begin
  try
    window.sessionStorage.setItem('myirc-drafts', ToJson(Drafts));
  except
  end;
end;

procedure KeepDraft;
var
  Key, Words: string;
begin
  if BoxOf = 0 then Exit;
  Key := Txt(BoxOf);
  Words := Box.value;
  // an older text on show is not the member's own yet
  if (At >= 0) and (Words = Txt(TJSArray(Sent[Key])[At])) then Words := Typed;
  if (Words = '') or Secret(Words) then JSDelete(Drafts, Key) else Drafts[Key] := Words;
  KeepDrafts;
end;

// The chat's own: it leaves room for the lines above the box.
procedure Fit;
begin
  if Composer.isConnected then chat_composer.Fit(TJSHTMLTextAreaElement(TJSObject(Box)));
end;

procedure PutWords(const Words: string);
begin
  Box.value := Words;
  Box.setSelectionRange(Length(Words), Length(Words));
  Fit;
end;

procedure FocusBox;
begin
  // on a phone this would open the keyboard over the lines
  if not window.matchMedia('(pointer: coarse)').matches then TEl(TJSObject(Box)).focus(new(['preventScroll', True]));
end;

procedure ShowBox;
var
  Words: JSValue;
begin
  KeepDraft;
  At := -1;
  Typed := '';
  Fits := nil;
  if Cur = nil then
  begin
    Hint.remove;
    Composer.remove;
    BoxOf := 0;
    Exit;
  end;
  Find('#composer-area').append(Hint, Composer);
  BoxOf := Cur.id;
  Private_ := (Cur.kind = 'query') and TJSRegexp.new('^([a-z]+serv|q|x)$', 'i').test(Cur.name);
  Words := Drafts[Txt(BoxOf)];
  if not Truthy(Words) then Words := '';
  PutWords(Txt(Words));
  if Cur.kind = 'server' then Box.placeholder := T('Type a command, such as /join #channel')
  else Box.placeholder := T('Message %s', Cur.name);
  Box.setAttribute('aria-label', Box.placeholder);
  DrawHint;
  FocusBox;
end;

procedure DrawHint;
var
  Words, Later: string;
  Do_, Not_: TEl;
begin
  Hint.replaceChildren;
  Hint.hidden := True;
  if (Cur = nil) or (CurNet = nil) then Exit;
  Words := '';
  Do_ := nil;
  Not_ := nil;
  if CurNet.state = 'off' then
  begin
    Words := T('You are not connected to %s.', CurNet.name);
    Do_ := Button('', T('Connect'), procedure begin SetActive(CurNet, True); end);
  end
  else if CurNet.state <> 'on' then
  begin
    Words := CurNet.status;
    if Words = '' then Words := StateWords(CurNet);
  end
  else if (Cur.kind = 'channel') and not Cur.joined then
  begin
    Words := Cur.problem;
    if Words = '' then Words := T('You are not in this channel.');
    Do_ := Button('', T('Join'), procedure begin SayTo(Cur.id, '/join ' + Cur.name); end);
  end
  else if (CurNet.account <> '') and not CurNet.certificate then
  begin
    // for each account: another one there is asked about again
    Later := 'later-' + Txt(CurNet.id);
    if Stored(Later) = CurNet.account then Exit;
    Words := T('Your %s login ends when the connection drops.', CurNet.name);
    Do_ := Button('primary', T('Stay logged in'), procedure begin KeepLogin(CurNet); end);
    Not_ := Button('small-link', T('Not now'), procedure
      begin
        Store(Later, CurNet.account);
        DrawHint;
      end);
  end;
  if Words = '' then Exit;
  Hint.hidden := False;
  Hint.appendChild(El('span', '', Words));
  if Do_ <> nil then Hint.appendChild(Do_);
  if Not_ <> nil then Hint.appendChild(Not_);
end;

// --------------------------------------------------------------- sending

function SayTo(Id: NativeInt; const Words: string; Stay: boolean): boolean; async;
var
  Got: TJSObject;
begin
  Result := False;
  try
    Got := TJSObject(await(JSValue, Ask('/api/myirc/say', new(['buffer', Id, 'text', Words]))));
    Result := True;
    if Truthy(Got['open']) and not Stay then OpenWhenListed(NativeInt(Got['open']));
    // without the live connection nothing else brings the line
    if not LiveOn then CatchUp;
  except
    Failed(JSExceptValue);
  end;
end;

// What was said is taken out of the box it was typed in, and only that:
// the member may have typed on, or opened another window.
procedure TakeOut(Id: NativeInt; const Words: string);
var
  Key: string;
  Kept: JSValue;
begin
  Key := Txt(Id);
  if BoxOf = Id then
  begin
    if TJSString(Box.value).startsWith(Words) then
      PutWords(TJSString(TJSString(Box.value).slice(Length(Words))).replace(TJSRegexp.new('^\n'), ''));
    KeepDraft;
    Exit;
  end;
  Kept := Drafts[Key];
  if not Truthy(Kept) or not TJSString(Kept).startsWith(Words) then Exit;
  Kept := TJSString(Kept).slice(Length(Words));
  if Truthy(Kept) then Drafts[Key] := Kept else JSDelete(Drafts, Key);
  KeepDrafts;
end;

procedure Remember(Id: NativeInt; const Words: string);
var
  Key: string;
  List: TJSArray;
begin
  Key := Txt(Id);
  if not Truthy(Sent[Key]) then Sent[Key] := TJSArray.new;
  List := TJSArray(Sent[Key]);
  if (List.length = 0) or (Txt(List[List.length - 1]) <> Words) then List.push(Words);
  if List.length > 50 then List.shift;
end;

procedure Submit; async;
var
  Words, Clean: string;
  Id: NativeInt;
  Good, Hide, Again: boolean;
begin
  if Cur = nil then Exit;
  Words := Box.value;
  Clean := TJSString(Words).replace(TJSRegexp.new('\s+$'), '');
  if Clean = '' then Exit;
  if Busy then
  begin
    Once := BoxOf;
    Exit;
  end;
  if TJSRegexp.new('^\s*\/help\s*$', 'i').test(Clean) then
  begin
    TakeOut(BoxOf, Words);
    ShowCommands;
    Exit;
  end;
  Id := BoxOf;
  Hide := Secret(Clean);
  Busy := True;
  Send.disabled := True;
  Good := await(boolean, SayTo(Id, Clean));
  Busy := False;
  Send.disabled := False;
  if Good then
  begin
    if not Hide then Remember(Id, Clean);
    if BoxOf = Id then
    begin
      At := -1;
      Typed := '';
    end;
    TakeOut(Id, Words);
    if BoxOf = Id then GoDown;
  end;
  // the rest of this window after what was sent, or another one's own text
  Again := (Once <> 0) and (Once = BoxOf) and (Good or (Once <> Id));
  Once := 0;
  if Again then Submit;
end;

// -------------------------------------------------------- the up arrow

function Recall(Step: NativeInt): boolean;
var
  List: TJSArray;
  Next: NativeInt;
begin
  Result := False;
  if not Truthy(Sent[Txt(BoxOf)]) then Exit;
  List := TJSArray(Sent[Txt(BoxOf)]);
  if At < 0 then
  begin
    if Step > 0 then Exit;
    Next := List.length - 1;
    Typed := Box.value;
  end
  else Next := At + Step;
  if Next < 0 then Exit(True);
  if Next >= List.length then
  begin
    At := -1;
    PutWords(Typed);
    Exit(True);
  end;
  At := Next;
  PutWords(Txt(List[At]));
  Result := True;
end;

// ------------------------------------------------------------------ Tab

function Found(const Start: string; First: boolean): TJSArray;
var
  Lower: string;
  All, Names: TJSArray;
  Seen: TJSSet;
  N: TBuffer;
  C: string;
begin
  Lower := TJSString(Start).toLowerCase;
  Result := TJSArray.new;
  if First and (Start[1] = '/') then
  begin
    for C in Commands do
      if TJSString(C).startsWith(Lower) then Result.push(C + ' ');
    Exit;
  end;
  if Pos(Start[1], '#&+!') > 0 then
  begin
    for N in CurNet.buffers do
      if (N.kind = 'channel') and TJSString(TJSString(N.name).toLowerCase).startsWith(Lower) then Result.push(N.name + ' ');
    Exit;
  end;
  // who spoke last is meant more often than who comes first in the alphabet
  Names := PeopleNames;
  All := Speakers.concat(Names);
  if Cur.kind = 'query' then All.push(Cur.name);
  Seen := TJSSet.new;
  All.forEach(procedure(One: JSValue; Index: NativeInt; List: TJSArray)
    var
      Key: string;
    begin
      Key := TJSString(One).toLowerCase;
      if Seen.has(Key) or not TJSString(Key).startsWith(Lower) or SameName(Txt(One), CurNet.me) then Exit;
      Seen.add(Key);
      if First then Result.push(Txt(One) + ': ') else Result.push(Txt(One) + ' ');
    end);
end;

function Complete(Step: NativeInt): boolean;
var
  Before, Word, Line: string;
begin
  Result := False;
  if (Cur = nil) or (CurNet = nil) then Exit;
  // the same Tab again: the next that fits
  if (Fits <> nil) and (Box.value = FitText) and (NativeInt(Box.selectionStart) = FitEnd) then
    FitAt := (FitAt + Step + Fits.length) mod Fits.length
  else
  begin
    Fits := nil;
    if Box.selectionStart <> Box.selectionEnd then Exit;
    Before := TJSString(Box.value).slice(0, Box.selectionStart);
    Line := TJSString(Before).slice(TJSString(Before).lastIndexOf(#10) + 1);
    Word := TJSString(Line).slice(TJSString(Line).lastIndexOf(' ') + 1);
    if Word = '' then Exit;
    Result := True;
    Fits := Found(Word, Word = Line);
    if Fits.length = 0 then
    begin
      Fits := nil;
      Exit;
    end;
    FitAt := 0;
    if Step < 0 then FitAt := Fits.length - 1;
    FitStart := Length(Before) - Length(Word);
    FitEnd := Length(Before);
  end;
  Result := True;
  Box.setRangeText(Txt(Fits[FitAt]), FitStart, FitEnd, 'end');
  FitEnd := FitStart + Length(Txt(Fits[FitAt]));
  FitText := Box.value;
  KeepDraft;
end;

procedure AddName(const Nick: string);
var
  Words: string;
begin
  Words := Nick + ' ';
  if Box.value = '' then Words := Nick + ': ';
  Box.setRangeText(Words, Box.selectionStart, Box.selectionEnd, 'end');
  Fit;
  KeepDraft;
  Box.focus;
end;

// ----------------------------------------------------------------- start

procedure KeyDown(E: TJSEvent);
var
  K: TJSKeyboardEvent;
  Plain: boolean;
begin
  K := TJSKeyboardEvent(E);
  // a key that ends a word being composed (Japanese, Chinese) is not for us
  if Truthy(TJSObject(E)['isComposing']) then Exit;
  Plain := not K.ctrlKey and not K.altKey and not K.metaKey;
  if (K.key = 'Enter') and not K.shiftKey and Plain then
  begin
    E.preventDefault;
    Submit;
  end
  else if (K.key = 'Tab') and Plain then
  begin
    if K.shiftKey and (Fits = nil) then Exit;
    if K.shiftKey then
    begin
      if Complete(-1) then E.preventDefault;
    end
    else if Complete(1) then E.preventDefault;
  end
  else if (K.key = 'ArrowUp') and Plain and not K.shiftKey then
  begin
    if (TJSString(Box.value).lastIndexOf(#10, NativeInt(Box.selectionStart) - 1) < 0) or (Box.selectionStart = 0) then
      if Recall(-1) then E.preventDefault;
  end
  else if (K.key = 'ArrowDown') and Plain and not K.shiftKey and (At >= 0) then
  begin
    if TJSString(Box.value).indexOf(#10, Box.selectionEnd) < 0 then
      if Recall(1) then E.preventDefault;
  end;
end;

procedure Pasted(E: TJSEvent);
var
  Words: string;
  N: NativeInt;
begin
  Words := Txt(TJSFunction(TJSObject(TJSObject(E)['clipboardData'])['getData']).call(TJSObject(TJSObject(E)['clipboardData']), 'text/plain'));
  Words := TJSString(Words).replace(TJSRegexp.new('\r\n?', 'g'), #10);
  N := Length(TJSString(TJSString(Words).trim).split(#10));
  if N <= PASTE_ASKS then Exit;
  E.preventDefault;
  if not Confirm(T('Paste %d lines? Each line is sent as a message of its own, 10 at most at a time.', N)) then Exit;
  Box.setRangeText(TJSString(Words).replace(TJSRegexp.new('\n+$'), ''), Box.selectionStart, Box.selectionEnd, 'end');
  Fit;
  KeepDraft;
end;

procedure StartCompose;
var
  Frame: TEl;
begin
  Drafts := TJSObject.new;
  Sent := TJSObject.new;
  try
    Drafts := TJSObject(ParseJson(window.sessionStorage.getItem('myirc-drafts')));
  except
  end;
  if not Truthy(Drafts) then Drafts := TJSObject.new;
  Hint := El('div', 'irchint');
  Hint.setAttribute('role', 'status');
  Composer := El('div', 'composer');
  Frame := El('div', 'box');
  Box := TArea(TJSObject(El('textarea')));
  Box.rows := 1;
  Box.setAttribute('autocomplete', 'off');
  Send := Button('send', T('Send'), procedure
    begin
      Submit;
      FocusBox;
    end);
  Frame.append(Box, Send);
  Composer.appendChild(Frame);
  Hear(Box, 'keydown', @KeyDown);
  Hear(Box, 'paste', @Pasted);
  Hear(Box, 'input', procedure(E: TJSEvent)
    begin
      Fits := nil;
      Fit;
      KeepDraft;
    end);
end;

end.
