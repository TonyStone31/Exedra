unit myirc_shared;

{ What the units of My IRC share: what the server sends, the state more than
  one of them keeps, and a few helpers.  My IRC is a part of the chat's page:
  asking the server, toasts, menus, the left column and the side panel are the
  page's own, by way of chat_shared. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared;

type
  // An element with the calls and properties Web lacks.
  TEl = class external name 'HTMLElement'(chat_shared.TEl)
    kind: string; external name 'type';
    value: string;
    disabled: boolean;
    open: boolean;
    procedure before(Node: TJSNode); varargs; overload;
    procedure scrollIntoView(Options: TJSObject); overload;
    procedure showModal;
    procedure close;
  end;
  // Web gives these to the input and not to the textarea.
  TArea = class external name 'HTMLTextAreaElement'(TJSHTMLTextAreaElement)
    procedure setSelectionRange(SelectionStart, SelectionEnd: NativeInt);
    procedure setRangeText(const Text: string; SelectionStart, SelectionEnd: NativeInt; const Mode: string);
  end;

  TServer = class external name 'Object'(TJSObject)
    name: string;
    host: string;
    port: NativeInt;
  end;
  TReaction = class external name 'Object'(TJSObject)
    id: string;
    words: string;
  end;
  // A window: a network's own, a channel or a private conversation.
  TBuffer = class external name 'Object'(TJSObject)
    id: NativeInt;
    kind: string;
    name: string;
    joined: boolean;
    topic: string;
    unread: NativeInt;
    mentions: NativeInt;
    muted: boolean;
    reactions: boolean;
    last: NativeInt;
    read: NativeInt;
    problem: string;
  end;
  TBuffers = array of TBuffer;
  TNetwork = class external name 'Object'(TJSObject)
    id: NativeInt;
    name: string;
    host: string;
    port: NativeInt;
    nick: string;
    alt: string;
    realname: string;
    active: boolean;
    state: string;
    status: string;
    me: string;
    account: string;
    certificate: boolean;   // it logs in by itself, without a password
    buffers: TBuffers;
  end;
  TNetworks = array of TNetwork;
  TData = class external name 'Object'(TJSObject)
    nets_max: NativeInt;
    any_server: boolean;
    servers: array of TServer;
    reactions: array of TReaction;
    networks: TNetworks;
  end;
  TLine = class external name 'Object'(TJSObject)
    id: NativeInt;
    at: string;
    kind: string;
    nick: string;
    text: string;
    self: boolean;
    mention: boolean;
  end;
  TPerson = class external name 'Object'(TJSObject)
    name: string;
    rank: string;
    away: boolean;
  end;
  TMenuWork = reference to procedure;

  TSide = class external name 'Object'(TJSObject)
    function hue(Name: JSValue): NativeInt;
  end;

var
  Side: TSide; external name 'window.Side';

  Data: TData;              // what GET /api/myirc answered last
  Cur: TBuffer;             // the window shown, nil for none
  CurNet: TNetwork;         // and its network
  LiveOn: boolean = False;  // the live connection is up

function Txt(Value: JSValue): string; external name 'String';
function ParseJson(Value: JSValue): JSValue; external name 'JSON.parse';
function ToJson(Value: JSValue): string; external name 'JSON.stringify';
function Confirm(const Words: string): boolean; external name 'window.confirm';

function Find(const Selector: string): TEl;
function El(const Tag: string; Cls: JSValue = undefined; Text: JSValue = undefined): TEl;
function Button(const Cls, Words: string; Work: TMenuWork): TEl;
procedure Hear(Node: TJSEventTarget; const Name: string; Work: TJSRawEventHandler);
procedure SetClass(Node: TJSElement; const Name: string; Present: boolean);
procedure SetTop(Node: TJSElement; Value: double);

function IconBtn(const Name, Title: string; const Cls: string = ''): TEl;

// What the server answers a post with, read.
function Ask(const Url: string; Fields: TJSObject): JSValue; async;

function FindBuffer(Id: NativeInt): TBuffer;
function NetOf(B: TBuffer): TNetwork;
function ServerOf(N: TNetwork): TBuffer;
function Visible: boolean;
// My IRC is what the page shows now, and not the chat.
function Shown: boolean;

// The page's menu, looking like a message's own.
procedure MessageMenu(Anchor: TJSElement; Items: TJSArray; Head: TEl = nil; X: double = 0; Y: double = 0);
function Item(const Words: string; Work: TMenuWork; const Icon: string = ''; const Cls: string = ''): TJSArray;

// The text without an IRC client's color and style codes, and with its web
// addresses as links.  Text nodes only: nothing in it is read as HTML.
function PlainText(const Text: string): string;
procedure PutText(Into: TEl; const Text: string);
function NickClass(const Nick: string): string;
// A name in small letters, to look it up by.
function Small(const Name: string): string;
function SameName(const A, B: string): boolean;

function Stored(const Key: string): string;
procedure Store(const Key, Value: string);

implementation

uses Types;

var
  Codes: TJSRegexp;
  Address: TJSRegexp;

function Find(const Selector: string): TEl;
begin
  Result := TEl(chat_shared.Find(Selector));
end;

function El(const Tag: string; Cls: JSValue; Text: JSValue): TEl;
begin
  Result := TEl(chat_shared.El(Tag, Cls, Text));
end;

procedure Hear(Node: TJSEventTarget; const Name: string; Work: TJSRawEventHandler);
begin
  Node.addEventListener(Name, Work);
end;

function Button(const Cls, Words: string; Work: TMenuWork): TEl;
begin
  Result := El('button', Cls, Words);
  Result.kind := 'button';
  Hear(Result, 'click', procedure(E: TJSEvent) begin Work(); end);
end;

// Web declares classList.toggle with one argument only.
procedure SetClass(Node: TJSElement; const Name: string; Present: boolean);
begin
  if Present then Node.classList.add(Name) else Node.classList.remove(Name);
end;

// Web has scrollTop in whole numbers, which the browser does not.
procedure SetTop(Node: TJSElement; Value: double);
begin
  TJSObject(Node)['scrollTop'] := Value;
end;

function IconBtn(const Name, Title: string; const Cls: string): TEl;
begin
  Result := TEl(IconButton(Name, Title, Cls));
end;

function Ask(const Url: string; Fields: TJSObject): JSValue; async;
begin
  Result := ParseJson(await(JSValue, Post(Url, Fields)));
end;

// -------------------------------------------------------------- the list

function FindBuffer(Id: NativeInt): TBuffer;
var
  N: TNetwork;
  B: TBuffer;
begin
  Result := nil;
  if Data = nil then Exit;
  for N in Data.networks do
    for B in N.buffers do
      if B.id = Id then Exit(B);
end;

function NetOf(B: TBuffer): TNetwork;
var
  N: TNetwork;
  Other: TBuffer;
begin
  Result := nil;
  if (Data = nil) or (B = nil) then Exit;
  for N in Data.networks do
    for Other in N.buffers do
      if Other.id = B.id then Exit(N);
end;

function ServerOf(N: TNetwork): TBuffer;
var
  B: TBuffer;
begin
  Result := nil;
  if N = nil then Exit;
  for B in N.buffers do
    if B.kind = 'server' then Exit(B);
end;

function Visible: boolean;
begin
  Result := not document.hidden;
end;

function Shown: boolean;
begin
  Result := S.view = 'irc';
end;

// ------------------------------------------------------------------ menu

function Item(const Words: string; Work: TMenuWork; const Icon: string; const Cls: string): TJSArray;
begin
  Result := TJSArray._of(Words, Work, Icon, Cls);
end;

procedure MessageMenu(Anchor: TJSElement; Items: TJSArray; Head: TEl; X: double; Y: double);
begin
  PopMenu(Anchor, Items, new(['cls', 'msgmenu', 'head', Head, 'x', X, 'y', Y]));
end;

// ------------------------------------------------------------------ text

function PlainText(const Text: string): string;
begin
  Result := TJSString(Text).replace(Codes, '');
end;

procedure PutLink(Into: TEl; const Url: string);
var
  A: TEl;
begin
  A := El('a', '', Url);
  A.setAttribute('href', Url);
  A.setAttribute('target', '_blank');
  A.setAttribute('rel', 'noopener noreferrer nofollow');
  Into.appendChild(A);
end;

// Punctuation after an address belongs to the sentence; a closing bracket
// does too, unless the address has the opening one.
function Many(const Text, What: string): NativeInt;
begin
  Result := TJSArray(JSValue(TJSString(Text).split(What))).length;
end;

function AddressEnd(const Url: string): NativeInt;
var
  C: string;
begin
  Result := Length(Url);
  while Result > 0 do
  begin
    C := Url[Result];
    if Pos(C, '.,;:!?''"*') > 0 then Dec(Result)
    else if (C = ')') and (Many(Copy(Url, 1, Result), '(') < Many(Copy(Url, 1, Result), ')')) then Dec(Result)
    else if (C = ']') and (Many(Copy(Url, 1, Result), '[') < Many(Copy(Url, 1, Result), ']')) then Dec(Result)
    else Break;
  end;
end;

procedure PutText(Into: TEl; const Text: string);
var
  Pieces: TStringDynArray;
  Piece: string;
  I, Stop: NativeInt;
begin
  // every second piece is an address: the pattern's own group
  Pieces := TJSString(PlainText(Text)).split(Address);
  for I := 0 to Length(Pieces) - 1 do
  begin
    Piece := Pieces[I];
    if Piece = '' then Continue;
    Stop := 0;
    if Odd(I) then Stop := AddressEnd(Piece);
    if Stop > Pos('://', Piece) + 2 then
    begin
      PutLink(Into, Copy(Piece, 1, Stop));
      Piece := Copy(Piece, Stop + 1, Length(Piece));
    end;
    if Piece <> '' then Into.appendChild(document.createTextNode(Piece));
  end;
end;

// The same person has the same color everywhere, upper case or not.
function NickClass(const Nick: string): string;
begin
  Result := 'nick nick-' + Txt(Side.hue(TJSString(Nick).toLowerCase) mod 10);
end;

function Small(const Name: string): string;
begin
  Result := TJSString(Name).toLowerCase;
end;

function SameName(const A, B: string): boolean;
begin
  Result := Small(A) = Small(B);
end;

// --------------------------------------------------------------- storage

function Stored(const Key: string): string;
var
  Value: JSValue;
begin
  Result := '';
  try
    Value := window.localStorage.getItem('myirc-' + Key);
    if Truthy(Value) then Result := Txt(Value);
  except
  end;
end;

procedure Store(const Key, Value: string);
begin
  try
    window.localStorage.setItem('myirc-' + Key, Value);
  except
  end;
end;

initialization
  Codes := TJSRegexp.new('\x03(?:\d{1,2}(?:,\d{1,2})?)?|\x04(?:[0-9a-fA-F]{6}(?:,[0-9a-fA-F]{6})?)?|[\x00-\x08\x0a-\x1f\x7f]', 'g');
  Address := TJSRegexp.new('(https?:\/\/[^\s<>"]+)', 'i');
end.
