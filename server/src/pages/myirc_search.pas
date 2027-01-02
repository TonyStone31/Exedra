unit myirc_search;

{ Words looked for in the window shown, in the page's side panel: what is
  found comes newest first, and a click shows what was said around it. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, chat_shared, myirc_shared;

// The button over the lines that opens it.
function SearchButton: TEl;

implementation

uses myirc_lines, myirc_people;

type
  TFound = class external name 'Object'(TJSObject)
    lines: TJSArray;
    more: boolean;
  end;
  TInput = class external name 'HTMLInputElement'(TEl)
    hint: string; external name 'placeholder';
  end;

const
  AROUND = 6;   // lines shown before and after one that was found

procedure Open;
var
  B: TBuffer;
  Box, Results: TEl;
  Input: TInput;
  Timer, Asked: NativeInt;

  function Hit(L: TLine; Beside: boolean): TEl;
  var
    Who, Words: TEl;
    Cls: string;
  begin
    Cls := 'irchit';
    if Beside then Cls := Cls + ' near';
    Result := El('div', Cls);
    Result.dataset['id'] := Txt(L.id);
    Who := El('div', 'hitwho');
    Who.append(El('bdi', NickClass(L.nick), PlainText(L.nick)), El('time', '', DateTimeText(L.at)));
    Words := El('div', 'words');
    Words.dir := 'auto';
    PutText(Words, L.text);
    Result.append(Who, Words);
  end;

  function Near(const Rest: string): JSValue;
  begin
    Result := Get('/api/myirc/lines?buffer=' + Txt(B.id) + Rest + '&limit=' + Txt(AROUND));
  end;

  // The line in the window when it is there, else what was said around it, here.
  procedure Around(Node: TEl; L: TLine); async;
  var
    Before, After: TFound;
    Part: TEl;

    procedure Add(List: TJSArray; Into: TEl);
    var
      I: NativeInt;
    begin
      for I := 0 to List.length - 1 do
        if (TLine(List[I]).id <> L.id) and IsTalk(TLine(List[I])) then Into.appendChild(Hit(TLine(List[I]), True));
    end;

  begin
    if ShowLine(L.id) or Node.classList.contains('open') then Exit;
    Node.classList.add('open');
    try
      Before := TFound(await(JSValue, Near('&before=' + Txt(L.id))));
      After := TFound(await(JSValue, Near('&after=' + Txt(L.id))));
      if not Node.isConnected then Exit;
      Part := El('div');
      Add(Before.lines, Part);
      Node.before(Part);
      Part := El('div');
      Add(After.lines, Part);
      Node.after(Part);
    except
      Node.classList.remove('open');
      Failed(JSExceptValue);
    end;
  end;

  procedure Show(const Words: string; Before: NativeInt; Turn: NativeInt); async;
  var
    Url: string;
    Found: TFound;
    Older: TEl;
    I: NativeInt;

    procedure Add(L: TLine);
    var
      Node: TEl;
    begin
      Node := Hit(L, False);
      Node.title := T('Show what was said around it');
      Hear(Node, 'click', procedure(E: TJSEvent)
        begin
          if TJSElement(E.target).closest('a') = nil then Around(Node, L);
        end);
      Results.appendChild(Node);
    end;

  begin
    Url := '/api/myirc/search?buffer=' + Txt(B.id) + '&q=' + Enc(Words);
    if Before > 0 then Url := Url + '&before=' + Txt(Before);
    try
      Found := TFound(await(JSValue, Get(Url)));
      if Turn <> Asked then Exit;
      if Before = 0 then Results.replaceChildren;
      if (Before = 0) and (Found.lines.length = 0) then Results.appendChild(El('p', 'notice', T('Nothing found.')));
      for I := 0 to Found.lines.length - 1 do Add(TLine(Found.lines[I]));
      if not Found.more then Exit;
      Older := Button('small-link irchitmore', T('Show older ones'), procedure
        begin
          Older.remove;
          Show(Words, TLine(Found.lines[Found.lines.length - 1]).id, Turn);
        end);
      Results.appendChild(Older);
    except
      if Turn = Asked then Failed(JSExceptValue);
    end;
  end;

  procedure Run;
  var
    Words: string;
  begin
    Words := TJSString(Input.value).trim;
    Inc(Asked);
    if Length(Words) < 2 then Results.replaceChildren else Show(Words, 0, Asked);
  end;

begin
  B := Cur;
  Timer := 0;
  Asked := 0;
  Box := TEl(OpenPanel(T('Search'), 'search'));
  Input := TInput(El('input'));
  Input.kind := 'search';
  Input.hint := T('Search in %s', B.name);
  Input.setAttribute('aria-label', Input.hint);
  // closed, the people come back beside the lines
  Hear(Box.querySelector('header .iconbtn'), 'click', procedure(E: TJSEvent) begin ShowPeople; end);
  Results := El('div', 'threadlist irchits');
  Box.append(Input, Results);
  Hear(Input, 'input', procedure(E: TJSEvent)
    begin
      window.clearTimeout(Timer);
      Timer := window.setTimeout(procedure begin Run; end, 300);
    end);
  Input.focus;
end;

function SearchButton: TEl;
begin
  Result := IconBtn('search', T('Search in %s', Cur.name), 'searchbtn');
  Result.dataset['words'] := T('Search');
  Hear(Result, 'click', procedure(E: TJSEvent) begin Open; end);
end;

end.
