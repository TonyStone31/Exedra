unit app_menu;

{ The site's page: the small menu that opens under a button, or where the
  pointer is.  Every part of the page uses this one. }

{$mode objfpc}
{$modeswitch externalclass}
{$modeswitch anonymousfunctions}
{$modeswitch functionreferences}

interface

uses JS, Web, app_helpers;

{ Each item is [words, work], with an icon's name and a class after them when
  it has them.  Options may name cls (msgmenu looks like a message's own menu),
  head (an element over the items) and x and y, where to open instead of under
  the button. }
procedure PopMenu(Anchor: TJSElement; Items: TJSArray; Options: JSValue = undefined);
procedure CloseMenu;
procedure StartMenu;

implementation

type
  TOptions = class external name 'Object'(TJSObject)
    cls, head, x, y: JSValue;
  end;

var
  Menu: TEl = nil;
  Button: TJSElement = nil;     // what it was opened from
  Fresh: boolean = False;       // opened by the click still on its way up

procedure CloseMenu;
begin
  if Menu <> nil then Menu.remove;
  Menu := nil;
  Button := nil;
end;

procedure Place(Anchor: TJSElement; Options: TOptions);
var
  R: TJSDOMRect;
  Left, Top, Shown: double;
begin
  // what a phone's keyboard covers is no room
  if Truthy(ShownPart) then Shown := ShownPart.height else Shown := window.innerHeight;
  R := Anchor.getBoundingClientRect;
  Left := R.left;
  Top := R.bottom + 4;
  if Truthy(Options.x) then
  begin
    Left := Number(Options.x);
    Top := Min(Number(Options.y), Shown - 8 - Menu.offsetHeight);
  end
  // no room below, as beside the message box: it opens above the button
  else if Top + Menu.offsetHeight > Shown - 4 then Top := R.top - 4 - Menu.offsetHeight;
  Left := Max(8, Min(Left, window.innerWidth - Menu.offsetWidth - 8));
  Menu.style.setProperty('left', String(JSValue(Left)) + 'px');
  Menu.style.setProperty('top', String(JSValue(Max(4, Top))) + 'px');
end;

procedure KeyPressed(E: TJSEvent);
var
  List: TJSArray;
  At: NativeInt;
  Key: string;
  Back: TJSElement;
begin
  Key := TJSKeyboardEvent(E).key;
  if Key = 'Escape' then
  begin
    E.stopPropagation;
    Back := Button;
    CloseMenu;
    if Back <> nil then TJSHTMLElement(Back).focus;
    Exit;
  end;
  if (Key <> 'ArrowDown') and (Key <> 'ArrowUp') then Exit;
  E.preventDefault;
  List := TJSArray.from(Menu.querySelectorAll('button'));
  At := List.indexOf(document.activeElement);
  if Key = 'ArrowDown' then At := (At + 1) mod List.length
  else if At <= 0 then At := List.length - 1
  else Dec(At);
  TJSHTMLElement(List[At]).focus;
end;

procedure PopMenu(Anchor: TJSElement; Items: TJSArray; Options: JSValue);
var
  Asked: TOptions;
  Box: TEl;
  Cls: string;
  I: NativeInt;

  procedure Add(Item: TJSArray);
  var
    B: TEl;
  begin
    B := El('button', Item[3]);
    B.kind := 'button';
    if Truthy(Item[2]) then B.appendChild(Icon(Item[2]));
    B.appendChild(El('span', '', Item[0]));
    B.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent)
      begin
        CloseMenu;
        TJSFunction(Item[1]).call(TJSObject(Item));
      end));
    Box.appendChild(B);
  end;

begin
  if Truthy(Options) then Asked := TOptions(Options) else Asked := TOptions(TJSObject.new);
  // the button again closes what it opened
  if (Menu <> nil) and (Button = Anchor) and not Truthy(Asked.x) then
  begin
    CloseMenu;
    Exit;
  end;
  CloseMenu;
  Cls := 'popmenu';
  if Truthy(Asked.cls) then Cls := String(Asked.cls);
  Menu := El('nav', Cls);
  Menu.tabIndex := -1;
  if Truthy(Asked.head) then Menu.appendChild(TJSNode(Asked.head));
  Box := Menu;
  if Cls = 'msgmenu' then
  begin
    Box := El('div', 'items');
    Menu.appendChild(Box);
  end;
  for I := 0 to Items.length - 1 do Add(TJSArray(Items[I]));
  Button := Anchor;
  document.body.appendChild(Menu);
  Place(Anchor, Asked);
  Menu.addEventListener('keydown', TJSRawEventHandler(@KeyPressed));
  Fresh := True;
  window.setTimeout(procedure begin Fresh := False; end, 0);
  TJSFunction(TJSObject(Menu)['focus']).call(Menu, new(['preventScroll', True]));
end;

procedure StartMenu;
begin
  document.addEventListener('click', TJSRawEventHandler(procedure(E: TJSEvent)
    begin
      if (Menu <> nil) and not Fresh and not Menu.contains(TJSNode(E.target)) then CloseMenu;
    end));
end;

end.
